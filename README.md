# Windows Dotfiles

Personal Windows 11 setup based on [Corey Schafer's dotfiles](https://github.com/CoreyMSchafer/dotfiles).

Clone the Windows branch into a location you control. Run the scripts from your own Windows account. For installation and restore, open Terminal as administrator using that same account.

```powershell
winget install --id Git.Git --exact --source winget
git clone --branch myWindowsDotfile https://github.com/cbromano/dotfiles.git "$HOME\dotfiles"
Set-Location "$HOME\dotfiles"
```

## Review, install, and rerun

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\review.ps1 -Pass 1
.\install.ps1 -Pass 1
.\install.ps1 -Pass 2
```

- Pass 1 gets its apps from [apps/pass-1.json](apps/pass-1.json). Sync and hardware apps are offered separately. It also reviews PowerShell, Windows Terminal, VS Code, and Windows settings with you.
- Pass 1 also installs JetBrains Mono for the current user from the [official release](https://github.com/JetBrains/JetBrainsMono/releases/tag/v2.304). Accept the prompt in an interactive run or use `-NoInput`.
- Passes 2 through 4 offer work tools, gaming tools, and occasional utilities independently. Review package IDs and sources before enabling additional candidates in [apps](apps).
- Prompts default to no. Use `-NoInput` for the existing baseline packages, missing baseline configuration files, and baseline Windows preferences. Optional changes and overwrites of existing config files require an interactive run. App removal is opt-in and may require a Store reinstall to undo.
- Open Terminal once so it creates its settings file before trying to apply the CMS scheme. Install Office manually before pinning Excel and Word. Use Windows Settings to choose Chrome as your default browser and sign in to apps and configure FancyZones as needed.

### App manifest fields

| Field | Effect |
| --- | --- |
| `Id` | Exact package ID WinGet uses to check for and install the app. |
| `Name` | Readable label for people editing the manifest. The installer ignores it. |
| `Source` | WinGet catalog to use, usually `winget` or `msstore`. The installer passes `--silent` for sources other than `msstore`. |
| `Enabled` | `true` includes the app in the baseline. If absent, the installer prompts in interactive runs and installs it automatically with `-NoInput`. `false` offers it only in interactive runs. |

## Review and adopt changes

The review prints a path to `Compare files.txt` under `%LOCALAPPDATA%\PersonalDotfiles\comparisons`. Open it for the live and repo paths, file status, and the names of any generated `.diff` files. Read each diff from live to repo. These reports can contain private settings and are saved locally.

The review reports WinGet-exportable apps added or removed since the last completed pass, CMS palette fields, Terminal defaults, file differences, and managed Windows registry values. A first review compares the current machine with the repo. Snapshots are per pass in `%LOCALAPPDATA%\PersonalDotfiles`. A WinGet export only includes apps it can identify. Files are tracked by hash so snapshots do not contain live VS Code settings or PowerShell script contents.

Compare the live and repo files in VS Code before adopting a local edit. Use the [pass manifests](apps) for approved apps, [settings](settings) for app configuration, and [settings.ps1](settings.ps1) for Windows preferences. The review also prints desired pins and apps to check for unpinning. Start pin inspection uses Windows' layout export when available. Check taskbar pins manually. After installing Office or work apps, run `.\review.ps1 -OfferPinChanges` to revisit the preferred layout. During interactive pass 1, the script asks before guiding you through each Unpin action. The preferred pin order and unwanted apps are recorded in [settings/pins.json](settings/pins.json). This avoids applying an ongoing layout policy to an existing account.

## Restore

Before changing a managed file, Windows registry value, or the Git long-path preference, the installer records the original under `$HOME\.dotfiles_backup`. To review and restore individual entries from a run:

```powershell
.\restore.ps1 -BackupDirectory "$HOME\.dotfiles_backup\<run-folder>"
```

The restore command handles file contents and recorded settings. It leaves any restored files as ordinary files. App installs and removals are outside this restore command. Sign out and back in if Windows settings need to refresh.

## Pending setup choices

The generated unattended XMLs are reference material. Review taskbar and Start layout, Windows accent, screenshots folder, Store matches, hardware tools, and device-specific preferences individually. Test pass 1, a rerun, and restore in a clean Windows 11 VM before promoting the Windows branch to master.
