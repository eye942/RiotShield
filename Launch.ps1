# Windows PowerShell 5.1 / WPF. No administrator privileges needed.
param([Parameter(Mandatory=$true)][string]$RecordPath)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

try {
    $record = Get-Content -LiteralPath $RecordPath -Raw | ConvertFrom-Json
    $original = [string]$record.BackupPath
    if (-not (Test-Path -LiteralPath $original -PathType Leaf)) { throw 'The original shortcut backup is missing. Restore or reinstall the guard.' }
    $settingsPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'settings.json'
    $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    $delaySeconds = [int]$settings.delaySeconds
    $codeLength = [int]$settings.codeLength
    $holdSeconds = [double]$settings.holdSeconds
    if ($delaySeconds -lt 1 -or $delaySeconds -gt 3600 -or $codeLength -lt 4 -or $codeLength -gt 64 -or $holdSeconds -lt 0.5 -or $holdSeconds -gt 30) { throw 'Invalid settings. See README.md for supported ranges.' }
    $mutex = [System.Threading.Mutex]::new($false, ('Local\IntentionalLauncher-' + [string]$record.Id))
    try { $ownsMutex = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $ownsMutex = $true }
    if (-not $ownsMutex) { return }

    # Random code without visually ambiguous characters. Not an authentication secret.
    $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
    $code = -join (1..$codeLength | ForEach-Object { $alphabet[(Get-Random -Maximum $alphabet.Length)] })
    $displayCode = $code -replace '(.{4})(?=.)','$1 '
    [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Intentional Launcher" Width="490" SizeToContent="Height" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen" Background="#F5F6F8" FontFamily="Segoe UI"
        FontSize="14" ShowInTaskbar="True" UseLayoutRounding="True">
  <Window.Resources>
    <Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Foreground" Value="#202630"/></Style>
    <Style TargetType="Button"><Setter Property="Padding" Value="12,10"/><Setter Property="FontSize" Value="14"/><Setter Property="MinHeight" Value="42"/><Setter Property="Cursor" Value="Hand"/></Style>
  </Window.Resources>
  <StackPanel Margin="28">
    <TextBlock Text="INTENTIONAL LAUNCHER" Foreground="#525D6B" FontSize="11" FontWeight="SemiBold"/>
    <TextBlock x:Name="AppName" FontSize="25" FontWeight="SemiBold" Margin="0,8,0,2"/>
    <TextBlock Text="You can return to your desktop at any point." Foreground="#525D6B" Margin="0,0,0,22"/>
    <Border Background="White" CornerRadius="8" Padding="18" BorderBrush="#D9DEE5" BorderThickness="1">
      <StackPanel>
        <TextBlock x:Name="StepLabel" Text="STEP 1 OF 3" FontSize="11" Foreground="#525D6B" FontWeight="SemiBold"/>
        <TextBlock x:Name="StepTitle" FontSize="19" FontWeight="SemiBold" Margin="0,6,0,6"/>
        <TextBlock x:Name="StepHint" Foreground="#525D6B" Margin="0,0,0,12"/>
        <StackPanel x:Name="WaitPanel">
          <TextBlock x:Name="Countdown" FontSize="38" FontWeight="Light" HorizontalAlignment="Center" Margin="0,2,0,8"/>
          <ProgressBar x:Name="WaitProgress" Height="7" Minimum="0" Maximum="100" Foreground="#475569"/>
        </StackPanel>
        <StackPanel x:Name="CodePanel" Visibility="Collapsed">
          <TextBlock x:Name="ChallengeCode" FontFamily="Consolas" FontSize="22" FontWeight="SemiBold" HorizontalAlignment="Center" TextAlignment="Center" Margin="0,4,0,12" AutomationProperties.Name="Challenge code"/>
          <TextBox x:Name="CodeInput" FontFamily="Consolas" FontSize="19" Padding="7" Height="40" AutomationProperties.Name="Type the challenge code" AllowDrop="False"/>
          <TextBlock x:Name="CodeStatus" Foreground="#525D6B" Margin="0,8,0,0"/>
          <Button x:Name="NextButton" Content="Continue to final step" IsEnabled="False" Margin="0,12,0,0"/>
        </StackPanel>
        <StackPanel x:Name="HoldPanel" Visibility="Collapsed">
          <Button x:Name="HoldButton" Content="Hold to authorize" AutomationProperties.Name="Hold to authorize launch" Margin="0,4,0,10"/>
          <ProgressBar x:Name="HoldProgress" Height="8" Minimum="0" Maximum="100" Foreground="#475569"/>
          <TextBlock x:Name="HoldStatus" Foreground="#525D6B" Margin="0,8,0,0" TextAlignment="Center"/>
        </StackPanel>
      </StackPanel>
    </Border>
    <Button x:Name="CancelButton" Content="Return to desktop" Margin="0,18,0,0" Background="#334155" Foreground="White" BorderBrush="#334155" IsDefault="False"/>
    <TextBlock Text="Esc cancels. Closing this window cancels. Nothing starts automatically." FontSize="11" Foreground="#525D6B" TextAlignment="Center" Margin="0,10,0,0"/>
  </StackPanel>
</Window>
'@
    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $window = [System.Windows.Markup.XamlReader]::Load($reader)
    $reader.Close()
    foreach ($name in @('AppName','StepLabel','StepTitle','StepHint','WaitPanel','Countdown','WaitProgress','CodePanel','ChallengeCode','CodeInput','CodeStatus','NextButton','HoldPanel','HoldButton','HoldProgress','HoldStatus','CancelButton')) {
        Set-Variable -Name $name -Value $window.FindName($name)
    }
    $AppName.Text = [string]$record.DisplayName
    $StepTitle.Text = 'Wait before deciding'
    $StepHint.Text = 'When the countdown ends, decide whether you still want to continue.'
    $Countdown.Text = ('{0:00}:{1:00}' -f [math]::Floor($delaySeconds / 60), ($delaySeconds % 60))
    $ChallengeCode.Text = $displayCode
    [System.Windows.Automation.AutomationProperties]::SetName($ChallengeCode, ('Challenge code: ' + ($code.ToCharArray() -join ' ')))
    $CodeInput.MaxLength = $codeLength * 2
    $CodeStatus.Text = "0 / $codeLength characters"
    $state = @{ Stage = 'Wait'; Authorized = $false; HoldMode = ''; HoldReady = $false }
    $waitWatch = New-Object System.Diagnostics.Stopwatch
    $holdWatch = New-Object System.Diagnostics.Stopwatch
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(50)

    function Reset-Hold {
        $state.HoldMode = ''
        $state.HoldReady = $false
        $holdWatch.Reset()
        $HoldProgress.Value = 0
        $HoldButton.Content = 'Hold to authorize'
        $HoldStatus.Text = ('Hold for {0:g} seconds, then release.' -f $holdSeconds)
        if ($HoldButton.IsMouseCaptured) { $HoldButton.ReleaseMouseCapture() }
    }
    function Start-Hold([string]$mode) {
        if ($state.Stage -ne 'Hold' -or $state.HoldMode -ne '' -or -not $window.IsActive) { return }
        $state.HoldMode = $mode
        $state.HoldReady = $false
        $holdWatch.Restart()
        $HoldStatus.Text = 'Keep holding...'
    }
    function Finish-Hold([string]$mode) {
        if ($state.HoldMode -ne $mode) { return }
        $completed = $holdWatch.Elapsed.TotalSeconds -ge $holdSeconds -and $window.IsActive
        Reset-Hold
        if ($completed) { $state.Authorized = $true; $window.Close() }
    }
    $timer.Add_Tick({
        if ($state.Stage -eq 'Wait') {
            $elapsed = $waitWatch.Elapsed.TotalSeconds
            $remaining = [math]::Max(0,[math]::Ceiling($delaySeconds - $elapsed))
            $Countdown.Text = ('{0:00}:{1:00}' -f [math]::Floor($remaining / 60), ($remaining % 60))
            $WaitProgress.Value = [math]::Min(100,100 * $elapsed / $delaySeconds)
            if ($elapsed -ge $delaySeconds) {
                $state.Stage = 'Code'; $waitWatch.Stop()
                $WaitPanel.Visibility = 'Collapsed'; $CodePanel.Visibility = 'Visible'
                $StepLabel.Text = 'STEP 2 OF 3'; $StepTitle.Text = 'Type the code'
                $StepHint.Text = 'Type the characters shown below. Spaces and letter case do not matter.'
                if ($window.IsActive) { [void]$CodeInput.Focus() }
            }
        } elseif ($state.Stage -eq 'Hold' -and $state.HoldMode -ne '') {
            if (-not $window.IsActive -or ($state.HoldMode -eq 'Mouse' -and (-not $HoldButton.IsMouseCaptured -or [System.Windows.Input.Mouse]::LeftButton -ne 'Pressed')) -or ($state.HoldMode -eq 'Keyboard' -and (-not $HoldButton.IsKeyboardFocused -or -not [System.Windows.Input.Keyboard]::IsKeyDown([System.Windows.Input.Key]::Space)))) { Reset-Hold; return }
            $fraction = [math]::Min(1,$holdWatch.Elapsed.TotalSeconds / $holdSeconds)
            $HoldProgress.Value = 100 * $fraction
            if ($fraction -ge 1 -and -not $state.HoldReady) {
                $state.HoldReady = $true; $HoldButton.Content = 'Release to launch'; $HoldStatus.Text = 'Release now to confirm.'
            }
        }
    })
    $CodeInput.Add_TextChanged({
        $entered = $CodeInput.Text -replace '\s',''
        $NextButton.IsEnabled = $entered -ieq $code
        $CodeStatus.Text = if ($NextButton.IsEnabled) { 'Code matched. Continue if you still want to play.' } elseif ($entered.Length -ge $codeLength) { 'Code does not match. You can correct it.' } else { "$($entered.Length) / $codeLength characters" }
    })
    # Prevent ordinary paste/drop shortcuts, not automation or OS-level bypasses.
    [System.Windows.DataObject]::AddPastingHandler($CodeInput, [System.Windows.DataObjectPastingEventHandler]{ param($sender,$eventArgs) $eventArgs.CancelCommand() })
    $NextButton.Add_Click({
        if ($state.Stage -ne 'Code' -or ($CodeInput.Text -replace '\s','') -ine $code) { return }
        $state.Stage = 'Hold'; $CodePanel.Visibility = 'Collapsed'; $HoldPanel.Visibility = 'Visible'
        $StepLabel.Text = 'STEP 3 OF 3'; $StepTitle.Text = 'Confirm your choice'
        $StepHint.Text = 'Use the mouse, or focus the button and hold Space. Enter does not launch.'
        Reset-Hold
        # Focus the safe action, not the hold control.
        [void]$CancelButton.Focus()
    })
    $HoldButton.Add_PreviewMouseLeftButtonDown({ param($sender,$eventArgs)
        $eventArgs.Handled = $true
        if ($state.HoldMode -ne '') { return }
        [void]$HoldButton.Focus()
        if ($HoldButton.CaptureMouse()) { Start-Hold 'Mouse'; if ($state.HoldMode -eq '') { $HoldButton.ReleaseMouseCapture() } }
    })
    $HoldButton.Add_PreviewMouseMove({ param($sender,$eventArgs)
        if ($state.HoldMode -ne 'Mouse') { return }
        $p = $eventArgs.GetPosition($HoldButton)
        if ($p.X -lt 0 -or $p.Y -lt 0 -or $p.X -gt $HoldButton.ActualWidth -or $p.Y -gt $HoldButton.ActualHeight) { Reset-Hold }
    })
    $HoldButton.Add_PreviewMouseLeftButtonUp({ param($sender,$eventArgs)
        $eventArgs.Handled = $true
        $p = $eventArgs.GetPosition($HoldButton)
        if ($p.X -ge 0 -and $p.Y -ge 0 -and $p.X -le $HoldButton.ActualWidth -and $p.Y -le $HoldButton.ActualHeight) { Finish-Hold 'Mouse' } else { Reset-Hold }
    })
    $HoldButton.Add_LostMouseCapture({ if ($state.HoldMode -eq 'Mouse') { Reset-Hold } })
    $HoldButton.Add_PreviewKeyDown({ param($sender,$eventArgs)
        if ($eventArgs.Key -eq 'Space') { $eventArgs.Handled = $true; if (-not $eventArgs.IsRepeat) { Start-Hold 'Keyboard' } }
        elseif ($eventArgs.Key -eq 'Enter' -or $eventArgs.Key -eq 'Return') { $eventArgs.Handled = $true }
    })
    $HoldButton.Add_PreviewKeyUp({ param($sender,$eventArgs)
        if ($eventArgs.Key -eq 'Space') { $eventArgs.Handled = $true; Finish-Hold 'Keyboard' }
    })
    $HoldButton.Add_LostKeyboardFocus({ if ($state.HoldMode -eq 'Keyboard') { Reset-Hold } })
    $window.Add_Deactivated({ if ($state.HoldMode -ne '') { Reset-Hold } })
    $window.Add_PreviewKeyDown({ param($sender,$eventArgs)
        if ($eventArgs.Key -eq 'Escape') { $eventArgs.Handled = $true; $window.Close() }
    })
    $CancelButton.Add_Click({ $window.Close() })
    $window.Add_ContentRendered({ if (-not $waitWatch.IsRunning -and $state.Stage -eq 'Wait') { [void]$CancelButton.Focus(); $waitWatch.Start(); $timer.Start() } })
    $window.Add_Closed({ $timer.Stop(); $waitWatch.Stop(); $holdWatch.Stop() })
    [void]$window.ShowDialog()
    if ($state.Authorized) { Start-Process -FilePath $original }
} catch {
    [void][System.Windows.MessageBox]::Show($_.Exception.Message,'Intentional Launcher','OK','Error')
} finally {
    if ($ownsMutex -and $null -ne $mutex) { $mutex.ReleaseMutex() }
    if ($null -ne $mutex) { $mutex.Dispose() }
}
