# Oz's PowerShell Profile

A modular PowerShell 7 profile that keeps everything in one folder.

## Install

You need PowerShell 7 (`winget install --id Microsoft.PowerShell --source winget`) and an internet connection. Put this folder where you want to keep it, then run the installer from `pwsh`:

```powershell
git clone https://github.com/ozzium/powershell-profile.git
cd powershell-profile
./installer.ps1
```

If you downloaded the ZIP instead, Windows may block the script. Run this instead of the last line:

```powershell
pwsh -ExecutionPolicy Bypass -File ./installer.ps1
```

The installer:

- points `$PROFILE` at this folder, and saves a copy of an existing profile in `userdata`
- downloads the listed modules and scripts from PSGallery into this folder

Then open a new terminal. If an editor or tool is missing, it asks whether to install it, remove it from the profile, or stop asking on that computer.

If you move the folder, run `./installer.ps1` again.

## Everyday commands

| Command | What it does |
| --- | --- |
| `profile-menu` | Opens the Raven menu |
| `raven-apps` | Asks about missing editors and tools (`-All` includes hidden ones) |
| `Update-RavenModules` | Updates all modules, or one with `-Name` |
| `Set-RavenAutoUpdate On` | Installs module updates automatically every week |
| `Install-RavenModules` | Downloads listed modules that are missing |
| `npa name command` | Saves a new shortcut in `profile/my-aliases.ps1` |

Use `Update-RavenModules` rather than `Update-Module`, which can't see modules in this folder.

## What's where

| Path | Contents |
| --- | --- |
| `bootstrap/loader.ps1` | Starts everything; `$PROFILE` runs this |
| `profile/` | The profile's code and settings |
| `profile/apps.json` | Editors and tools, with their shortcuts |
| `profile/modules.json` | Modules; `InstallIfMissing` ones are downloaded |
| `profile/scripts.json` | PSGallery scripts to download |
| `themes/`, `modules/Themes/` | Oh My Posh themes |
| `psmodules/` | Modules. Only the ones that aren't from PSGallery are in Git |
| `psscripts/` | Downloaded scripts (not in Git) |
| `userdata/` | Notes, tasks, bookmarks and backups for this computer (not in Git) |
