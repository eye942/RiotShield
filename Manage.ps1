# Windows PowerShell 5.1; per-user installation and restoration.
param([ValidateSet('Install','Restore')][string]$Mode = 'Install', [string]$ShortcutPath)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$root = Join-Path $env:LOCALAPPDATA 'IntentionalLauncher'
$recordsDir = Join-Path $root 'records'
$binDir = Join-Path $root 'bin'
$launcher = Join-Path $binDir 'Launch.ps1'
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$ws = New-Object -ComObject WScript.Shell
function Notify([string]$message, [string]$kind = 'Information') {
    [void][System.Windows.Forms.MessageBox]::Show($message,'Intentional Launcher','OK',$kind)
}
function Read-Record([string]$path) { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json }
function Test-Guard($record) {
    if (-not (Test-Path -LiteralPath $record.GuardedPath -PathType Leaf)) { return $false }
    $link = $ws.CreateShortcut([string]$record.GuardedPath)
    return ($link.TargetPath -ieq $psExe -and $link.Arguments -ceq $record.WrapperArguments)
}
function Select-Shortcut {
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = 'Choose the game or application shortcut to guard'
    $dialog.InitialDirectory = [Environment]::GetFolderPath('DesktopDirectory')
    $dialog.Filter = 'Windows and internet shortcuts (*.lnk;*.url)|*.lnk;*.url'
    $dialog.DereferenceLinks = $false
    $dialog.CheckFileExists = $true
    try { if ($dialog.ShowDialog() -eq 'OK') { return $dialog.FileName } } finally { $dialog.Dispose() }
}
function Select-Record {
    $items = @(Get-ChildItem -LiteralPath $recordsDir -Filter record.json -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { try { Read-Record $_.FullName } catch {} })
    if ($items.Count -eq 0) { Notify 'No guarded shortcuts found.'; return }
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Restore original shortcut'; $form.Width = 650; $form.Height = 320; $form.StartPosition = 'CenterScreen'; $form.MinimizeBox = $false; $form.MaximizeBox = $false
    $list = New-Object System.Windows.Forms.ListBox
    $list.Dock = 'Fill'; $list.HorizontalScrollbar = $true
    foreach ($item in $items) { [void]$list.Items.Add([string]$item.OriginalPath) }
    $list.SelectedIndex = 0
    $button = New-Object System.Windows.Forms.Button
    $button.Text = 'Restore selected shortcut'; $button.Dock = 'Bottom'; $button.Height = 42; $button.DialogResult = 'OK'
    $form.Controls.Add($list); $form.Controls.Add($button); $form.AcceptButton = $button
    try { if ($form.ShowDialog() -eq 'OK' -and $list.SelectedIndex -ge 0) { return $items[$list.SelectedIndex] } } finally { $form.Dispose() }
}
$setupMutex = [System.Threading.Mutex]::new($false,'Local\IntentionalLauncher-Setup')
$setupOwned = $false
try {
    try { $setupOwned = $setupMutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $setupOwned = $true }
    if (-not $setupOwned) { throw 'Another setup or restore window is already open.' }
    if ($Mode -eq 'Install') {
        if (-not $ShortcutPath) { $ShortcutPath = Select-Shortcut; if (-not $ShortcutPath) { return } }
        $source = (Get-Item -LiteralPath $ShortcutPath -Force).FullName
        $extension = [IO.Path]::GetExtension($source).ToLowerInvariant()
        if ($extension -notin @('.lnk','.url')) { throw 'Select a .lnk or .url shortcut, not an executable.' }
        $guarded = [IO.Path]::ChangeExtension($source,'.lnk')
        if ($source -ine $guarded -and (Test-Path -LiteralPath $guarded)) { throw "A .lnk already exists at $guarded. Rename or move that shortcut first." }
        $icon = ''; $name = [IO.Path]::GetFileNameWithoutExtension($source)
        if ($extension -eq '.lnk') {
            $existing = $ws.CreateShortcut($source)
            if ($existing.Arguments -like '*IntentionalLauncher*Launch.ps1*') { throw 'This shortcut is already guarded.' }
            $icon = $existing.IconLocation
            if (-not $icon -or $icon -match '^\s*,\s*0$') { $icon = $existing.TargetPath + ',0' }
        } else {
            $urlContents = Get-Content -LiteralPath $source
            $iconFile = @($urlContents | Where-Object { $_ -match '^IconFile=' } | Select-Object -First 1)
            $iconIndex = @($urlContents | Where-Object { $_ -match '^IconIndex=' } | Select-Object -First 1)
            if ($iconFile.Count -gt 0) { $icon = ($iconFile[0] -replace '^IconFile=','') + ',' + $(if ($iconIndex.Count -gt 0) { $iconIndex[0] -replace '^IconIndex=','' } else { '0' }) }
        }
        $answer = [System.Windows.Forms.MessageBox]::Show("Replace this shortcut with a guarded version?`n`n$source`n`nThe original will be backed up locally. You can restore it at any time.",'Intentional Launcher','YesNo','Question')
        if ($answer -ne 'Yes') { return }
        [void](New-Item -ItemType Directory -Path $binDir,$recordsDir -Force)
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Launch.ps1') -Destination $launcher -Force
        $settingsPath = Join-Path $root 'settings.json'
        if (-not (Test-Path -LiteralPath $settingsPath)) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'settings.json') -Destination $settingsPath }
        $id = [guid]::NewGuid().ToString('N')
        $recordDir = Join-Path $recordsDir $id
        [void](New-Item -ItemType Directory -Path $recordDir)
        $backup = Join-Path $recordDir ([IO.Path]::GetFileName($source))
        $recordPath = Join-Path $recordDir 'record.json'
        $wrapperArgs = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -STA -ExecutionPolicy Bypass -File "' + $launcher + '" -RecordPath "' + $recordPath + '"'
        $record = [ordered]@{ Id=$id; DisplayName=$name; OriginalPath=$source; GuardedPath=$guarded; BackupPath=$backup; WrapperArguments=$wrapperArgs }
        Copy-Item -LiteralPath $source -Destination $backup
        $record | ConvertTo-Json | Set-Content -LiteralPath $recordPath -Encoding UTF8
        $tmp = Join-Path (Split-Path -Parent $source) ('.intentional-' + $id + '.lnk')
        try {
            $link = $ws.CreateShortcut($tmp)
            $link.TargetPath = $psExe
            $link.Arguments = $wrapperArgs
            $link.WorkingDirectory = $binDir
            $link.WindowStyle = 1
            $link.Description = 'Intentional launch: ' + $name
            if ($icon) { try { $link.IconLocation = $icon } catch {} }
            $link.Save()
            if ($source -ieq $guarded) {
                [IO.File]::Replace($tmp,$source,[System.Management.Automation.Language.NullString]::Value)
            } else {
                [IO.File]::Move($tmp,$guarded)
                try { Remove-Item -LiteralPath $source -ErrorAction Stop } catch { if (Test-Guard $record) { Remove-Item -LiteralPath $guarded }; throw }
            }
        } catch {
            throw "Could not replace the shortcut. The original backup is retained at:`n$backup`n`n$($_.Exception.Message)"
        } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue } }
        Notify "Guard installed for $name.`n`nUse the replacement shortcut normally.`n`nSettings: $settingsPath`n`nRestore using Restore.cmd."
    } else {
        if (-not (Test-Path -LiteralPath $recordsDir)) { Notify 'No guarded shortcuts found.'; return }
        $record = Select-Record; if (-not $record) { return }
        if (-not (Test-Path -LiteralPath $record.BackupPath -PathType Leaf)) { throw 'Original shortcut backup is missing.' }
        $exists = Test-Path -LiteralPath $record.GuardedPath
        if ($exists -and -not (Test-Guard $record)) { throw "The shortcut at $($record.GuardedPath) no longer matches our guard. Nothing was overwritten. Your backup is at $($record.BackupPath)." }
        if ($record.OriginalPath -ine $record.GuardedPath -and (Test-Path -LiteralPath $record.OriginalPath)) { throw "The original location is occupied. Nothing was overwritten. Backup: $($record.BackupPath)" }
        if ($record.OriginalPath -ieq $record.GuardedPath -and $exists) {
            $tempRestore = Join-Path (Split-Path -Parent $record.OriginalPath) ('.restore-' + [guid]::NewGuid().ToString('N') + '.lnk')
            try { Copy-Item -LiteralPath $record.BackupPath -Destination $tempRestore; [IO.File]::Replace($tempRestore,[string]$record.OriginalPath,[System.Management.Automation.Language.NullString]::Value) }
            finally { if (Test-Path -LiteralPath $tempRestore) { Remove-Item -LiteralPath $tempRestore -ErrorAction SilentlyContinue } }
        } else {
            [IO.File]::Copy([string]$record.BackupPath,[string]$record.OriginalPath,$false)
            if ($exists) { try { Remove-Item -LiteralPath $record.GuardedPath -ErrorAction Stop } catch { throw "Original restored but the guard could not be removed. Remove the guarded shortcut manually. Backup retained. $($_.Exception.Message)" } }
        }
        # Keep the actual backup in case the launcher was already open or the user needs recovery.
        $activeRecord = Join-Path (Split-Path -Parent $record.BackupPath) 'record.json'
        Move-Item -LiteralPath $activeRecord -Destination (Join-Path (Split-Path -Parent $record.BackupPath) 'restored.json')
        Notify "Original restored:`n$($record.OriginalPath)`n`nA recovery copy remains in $($record.BackupPath)."
    }
} catch { Notify $_.Exception.Message 'Error' } finally { if ($setupOwned) { $setupMutex.ReleaseMutex() }; $setupMutex.Dispose() }
