# Intentional Launcher 0.2

A local, cooperative Windows shortcut guard to reduce impulsive app launches. No account, network, administrator access, background service, or extra runtime installation is required on a normal Windows 10/11 desktop with Windows PowerShell 5.1. This is a source-based MVP, not a compiled or signed executable.

## Install and try

1. Extract the entire ZIP to a folder you can keep, such as Documents\IntentionalLauncher.
2. Double-click `Install.cmd`. Select a desktop or other existing `.lnk` or `.url` shortcut. Start with a disposable shortcut (e.g. Notepad) to verify behavior on your PC.
3. Confirm replacement. The original is copied unchanged into `%LOCALAPPDATA%\IntentionalLauncher\records\<id>\`. For a `.lnk`, the original path is replaced; for a `.url`, a `.lnk` with the same base name is created and the `.url` removed. The installer refuses a conflicting `.lnk`. It tries to retain the original icon.
4. Open the replacement shortcut normally. The three stages are sequential:
   - Wait 20 seconds. The timer continues in the background. It does not start the target automatically.
   - Type a fresh 16-character random code. Spaces and case are ignored. Ordinary paste is disabled, typos can be corrected, and a separate Continue action is required.
   - Press and hold the confirmation button for 3 seconds, then release. Alternatively Tab to the hold button and hold Space, then release. Early release, loss of mouse capture, or loss of window focus resets the hold. Pointer drift does not reset it; release anywhere after the threshold. Enter cannot launch the target.
5. Escape, Return to desktop, or closing the window cancels at any stage. On successful authorization, the original shortcut is opened through Windows shell handling, rather than modifying the target executable.

Repeat the installation for additional shortcuts. Each has its own record; duplicate pending launch windows for a record are suppressed.

## Updating an existing installation

Close all open launcher windows. Run `Update.cmd` from this extracted package to replace only the installed launcher script. It keeps settings, shortcut records and backups intact and saves the previous launcher as `Launch.ps1.previous`. No shortcut reinstallation is needed.

## Configuration

Open `%LOCALAPPDATA%\IntentionalLauncher\settings.json` with Notepad after installing the first shortcut. This file applies to all guards on their next launch. Default:

```json
{
  "delaySeconds": 20,
  "codeLength": 16,
  "holdSeconds": 3
}
```

Supported values: delaySeconds 1–3600 (integer), codeLength 4–64 (integer), holdSeconds 0.5–30 (number). The default is intentionally moderate; no policy escalation, time limits, tracking, or delayed configuration changes are included. A guard with invalid settings displays an error rather than launching the target. Repair the JSON or restore the shortcut.

## Restore / uninstall

1. Close any open guard windows.
2. Run `Restore.cmd` from the extracted folder. Pick a shortcut from the list. The manager restores the original bytes and leaves a recovery backup. It refuses to overwrite a shortcut that no longer matches its recorded guard or a conflicting original path. If you move or rename a guard, restoration targets the original recorded location; remove any relocated guard manually after restoring.
3. Repeat for each guarded shortcut. Once all have been restored and no guard windows remain open, you can delete `%LOCALAPPDATA%\IntentionalLauncher` and the extracted source folder. Keep backups elsewhere if desired.

If installation/restoration fails, the error dialog may show the original backup path. The `record.json` or `restored.json` file also records the original path. You can manually copy the backup back to that path after checking that no unrelated file will be overwritten. For a `.url`, remove the matching guarded `.lnk` only after checking it is the generated shortcut. Never delete the original backup until you have verified recovery.

## Scope and security

- Only the selected shortcut is guarded. Direct EXE launches, Steam library launches, taskbar pins, Start-menu entries, and other shortcuts can bypass it. It is not intended to be a security boundary or prevent deliberate circumvention.
- The original shortcut is launched from its backup directory; unusual shortcuts with relative paths or shell-specific behavior might behave differently. Test the actual target. Steam `.url` handling depends on Steam's registered protocol handler.
- Windows PowerShell runs in STA mode for the GUI. The CMD wrappers and generated shortcut use `-ExecutionPolicy Bypass` for their own process, not a machine-wide change. Scripts are unsigned and enterprise policies such as AppLocker or WDAC can still block them. Review the source before running; don't bypass organizational controls. Use a personal PC.
- No network calls, global input hooks, process monitoring, injection, telemetry, or background agents. The only persistent files are scripts, settings, original shortcut backups, and local records. All UI friction is confined to the launcher.
- No intentional inaccessible target sizes or pointer tricks. Keyboard holding is an alternative to mouse holding; the typing step still requires accessible keyboard/text input. Paste suppression is not intended to resist sophisticated automation.
- Tested here only for package integrity, configuration defaults, and XML well-formedness of the WPF markup. Windows PowerShell, WPF and actual Windows shortcut launch/restore behavior were not executable in the build environment. Use a disposable shortcut first.

## Files

- `Install.cmd` / `Restore.cmd` / `Update.cmd`: setup and update entry points
- `Manage.ps1`: shortcut installation and restoration
- `Launch.ps1`: sequential WPF friction UI and launch handling
- `settings.json`: initial settings

Optional direct setup from Windows PowerShell (in the extracted folder):

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\Manage.ps1 -Mode Install -ShortcutPath "$env:USERPROFILE\Desktop\Example.lnk"
```

The GUI picker is preferable if your Desktop is redirected into OneDrive.
