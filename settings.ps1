function Get-DotfilesWindowsSettings {
    $explorer = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    $edge = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    $personalize = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    $content = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    @(
        @{ Label = 'Show hidden files'; Path = $explorer; Name = 'Hidden'; Value = 1 }
        @{ Label = 'Show file extensions'; Path = $explorer; Name = 'HideFileExt'; Value = 0 }
        @{ Label = 'Turn off Snap Assist'; Path = $explorer; Name = 'SnapAssist'; Value = 0 }
        @{ Label = 'Turn off Edge floating search'; Path = $edge; Name = 'WebWidgetAllowed'; Value = 0 }
        @{ Label = 'Turn off Edge floating search at startup'; Path = $edge; Name = 'WebWidgetIsEnabledOnStartup'; Value = 0 }
        @{ Label = 'Turn off Edge startup boost'; Path = $edge; Name = 'StartupBoostEnabled'; Value = 0 }
        @{ Label = 'Turn off Edge background mode'; Path = $edge; Name = 'BackgroundModeEnabled'; Value = 0 }
        @{ Label = 'Turn off Game Bar app capture'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'AppCaptureEnabled'; Value = 0 }
        @{ Label = 'Turn off Game DVR'; Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Value = 0; States = @{ '0' = 'Game DVR off'; '1' = 'Game DVR on' } }
        @{ Label = 'Enable long paths'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'; Name = 'LongPathsEnabled'; Value = 1 }
        @{ Label = 'Dark Windows mode'; Path = $personalize; Name = 'SystemUsesLightTheme'; Value = 0; Optional = $true }
        @{ Label = 'Dark app mode'; Path = $personalize; Name = 'AppsUseLightTheme'; Value = 0; Optional = $true }
        @{ Label = 'Hide taskbar search'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; Name = 'SearchboxTaskbarMode'; Value = 0; Optional = $true }
        @{ Label = 'Show taskbar End task'; Path = "$explorer\TaskbarDeveloperSettings"; Name = 'TaskbarEndTask'; Value = 1; Optional = $true; States = @{ '0' = 'End task hidden'; '1' = 'End task shown' } }
        @{ Label = 'Reduce setup reminders'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement'; Name = 'ScoobeSystemSettingEnabled'; Value = 0; Optional = $true }
        @{ Label = 'Hide Windows Welcome tips'; Path = $content; Name = 'SubscribedContent-310093Enabled'; Value = 0; Optional = $true }
        @{ Label = 'Hide app suggestions'; Path = $content; Name = 'SilentInstalledAppsEnabled'; Value = 0; Optional = $true; States = @{ '0' = 'App suggestions off'; '1' = 'App suggestions on' } }
        @{ Label = 'Hide Explorer sync promotions'; Path = $explorer; Name = 'ShowSyncProviderNotifications'; Value = 0; Optional = $true }
        @{ Label = 'Black desktop background'; Path = 'HKCU:\Control Panel\Colors'; Name = 'Background'; Value = '0 0 0'; Type = 'String' }
        @{ Label = 'Clear wallpaper image'; Path = 'HKCU:\Control Panel\Desktop'; Name = 'Wallpaper'; Value = ''; Type = 'String' }
    )
}

function Format-DotfilesWindowsValue($Setting, $Value) {
    if ($null -eq $Value) { return 'No explicit value (Windows or policy default)' }
    if ($Setting.States -and $Setting.States.ContainsKey([string]$Value)) { return $Setting.States[[string]$Value] }
    if ($Value -eq $Setting.Value) { return 'Preference applied' }
    return 'Different setting is configured'
}

function Set-DotfilesWindowsSettings {
    $wallpaperChanged = $false
    foreach ($item in (Get-DotfilesWindowsSettings)) {
        $key = Get-Item -LiteralPath $item.Path -ErrorAction SilentlyContinue
        $current = if ($key) { $key.GetValue($item.Name) }
        if ($null -ne $current -and $current -eq $item.Value) { continue }
        $currentStatus = Format-DotfilesWindowsValue $item $current
        if (-not (Confirm-DotfilesChange "$($item.Label) (current: $currentStatus)" -Baseline:(-not $item.Optional))) { continue }
        $backup = [ordered]@{ Path = $item.Path; Name = $item.Name; Exists = ($null -ne $current); Value = $current; Kind = $(if ($null -ne $current) { $key.GetValueKind($item.Name).ToString() }) }
        Add-DotfilesBackupRecord $backup 'registry.jsonl'
        if (-not $key) { New-Item -Path $item.Path -Force | Out-Null }
        $type = if ($item.Type) { $item.Type } else { 'DWord' }
        New-ItemProperty -LiteralPath $item.Path -Name $item.Name -PropertyType $type -Value $item.Value -Force | Out-Null
        Write-Info $item.Label
        if ($item.Path -like 'HKCU:\Control Panel\*') { $wallpaperChanged = $true }
    }
    if ($wallpaperChanged) {
        if (-not ('Dotfiles.Wallpaper' -as [type])) {
            Add-Type -Namespace Dotfiles -Name Wallpaper -MemberDefinition '[DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(int action, int parameter, string value, int flags);'
        }
        [Dotfiles.Wallpaper]::SystemParametersInfo(0x0014, 0, '', 3) | Out-Null
    }
    if (Get-Command git -ErrorAction SilentlyContinue) {
        $value = Get-CommandOutput { git config --global --get core.longpaths }
        if ($value.Trim() -ne 'true' -and (Confirm-DotfilesChange 'Enable Git long paths for this user' -Baseline)) {
            Add-DotfilesBackupRecord @{ Name = 'core.longpaths'; Values = @(git config --global --get-all core.longpaths) } 'git.jsonl'
            git config --global --replace-all core.longpaths true
            if ($LASTEXITCODE -ne 0) { throw 'Could not update Git long-path preference.' }
        }
    }
    if (Confirm-DotfilesChange 'Remove selected preinstalled Weather, Bing Search, Feedback Hub, Get Help and Xbox apps') {
        foreach ($name in 'Microsoft.BingWeather','Microsoft.BingSearch','Microsoft.WindowsFeedbackHub','Microsoft.GetHelp','Microsoft.GamingApp','Microsoft.XboxGamingOverlay','Microsoft.XboxGameOverlay','Microsoft.XboxSpeechToTextOverlay') {
            $package = Get-AppxPackage -Name $name
            if ($package) { $package | Remove-AppxPackage }
        }
    }
}
