$localState = Join-Path $env:LOCALAPPDATA 'PersonalDotfiles'
$documentsDir = [Environment]::GetFolderPath([Environment+SpecialFolder]::MyDocuments)
if (-not $documentsDir) { $documentsDir = Join-Path $HOME 'Documents' }
$terminalSettings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
$codeUser = Join-Path $env:APPDATA 'Code\User'

function Get-DotfilesPackages([string]$Pass) {
    $file = Join-Path $PSScriptRoot "apps\pass-$Pass.json"
    if (Test-Path -LiteralPath $file) {
        (Get-Content -LiteralPath $file -Raw | ConvertFrom-Json) | Where-Object Enabled
    }
}

function Get-DotfilesPackageCandidates([string]$Pass) {
    $file = Join-Path $PSScriptRoot "apps\pass-$Pass.json"
    if (Test-Path -LiteralPath $file) {
        (Get-Content -LiteralPath $file -Raw | ConvertFrom-Json) | Where-Object { -not $_.Enabled }
    }
}

function Get-DotfilesFiles {
    [ordered]@{
        'PowerShell 7 profile' = @('Microsoft.PowerShell_profile.ps1', (Join-Path $documentsDir 'PowerShell\Microsoft.PowerShell_profile.ps1'))
        'Windows PowerShell profile' = @('Microsoft.PowerShell_profile.ps1', (Join-Path $documentsDir 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'))
        'VS Code settings' = @('VSCode-Settings.json', (Join-Path $codeUser 'settings.json'))
        'VS Code keybindings' = @('VSCode-Keybindings.json', (Join-Path $codeUser 'keybindings.json'))
        'Global Ruff' = @('ruff.toml', (Join-Path $env:APPDATA 'ruff\ruff.toml'))
        'Global Prettier' = @('prettierrc.json', (Join-Path $HOME '.prettierrc'))
    }
}

function Get-DotfilesDesiredState {
    $defaults = Get-Content "$PSScriptRoot\settings\terminal-defaults.json" -Raw | ConvertFrom-Json
    [pscustomobject]@{
        TerminalScheme = Get-Content "$PSScriptRoot\settings\cms-scheme.json" -Raw | ConvertFrom-Json
        TerminalDefaults = $defaults
        Files = [pscustomobject]$(
            $files = [ordered]@{}
            foreach ($entry in (Get-DotfilesFiles).GetEnumerator()) {
                $files[$entry.Key] = (Get-FileHash -LiteralPath (Join-Path "$PSScriptRoot\settings" $entry.Value[0])).Hash
            }
            $files
        )
        Windows = [pscustomobject]$(
            $values = [ordered]@{}
            foreach ($item in (Get-DotfilesWindowsSettings)) { $values[$item.Label] = $item.Value }
            $values
        )
    }
}

function Get-DotfilesState {
    $desired = Get-DotfilesDesiredState
    $terminal = $null
    if (Test-Path -LiteralPath $terminalSettings) {
        try { $terminal = Get-Content -LiteralPath $terminalSettings -Raw | ConvertFrom-Json }
        catch { Write-Warn "Could not parse Terminal settings: $($_.Exception.Message)" }
    }
    $apps = $null
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        $path = Join-Path ([IO.Path]::GetTempPath()) ("dotfiles-" + [guid]::NewGuid() + '.json')
        try {
            $null = Get-CommandOutput { winget export --output $path --disable-interactivity }
            if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $path)) {
                $export = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
                $apps = @(foreach ($source in $export.Sources) {
                    foreach ($package in $source.Packages) { "$($source.SourceDetails.Name)/$($package.PackageIdentifier)" }
                })
            }
        } catch { Write-Warn "App inventory unavailable: $($_.Exception.Message)" }
        finally { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path } }
    }
    $defaults = [ordered]@{}
    foreach ($property in $desired.TerminalDefaults.PSObject.Properties) {
        $defaults[$property.Name] = $terminal.profiles.defaults.($property.Name)
    }
    $files = [ordered]@{}
    foreach ($entry in (Get-DotfilesFiles).GetEnumerator()) {
        $files[$entry.Key] = if (Test-Path -LiteralPath $entry.Value[1] -PathType Leaf) {
            (Get-FileHash -LiteralPath $entry.Value[1]).Hash
        }
    }
    $windows = [ordered]@{}
    foreach ($item in (Get-DotfilesWindowsSettings)) {
        $windows[$item.Label] = (Get-ItemProperty -LiteralPath $item.Path -Name $item.Name -ErrorAction SilentlyContinue).($item.Name)
    }
    [pscustomobject]@{
        Apps = $apps
        TerminalScheme = $terminal.schemes | Where-Object name -eq $desired.TerminalScheme.name | Select-Object -First 1
        TerminalDefaults = [pscustomobject]$defaults
        TerminalProfile = $terminal.defaultProfile
        Files = [pscustomobject]$files
        Windows = [pscustomobject]$windows
    }
}

function Compare-DotfilesState($Before, $After, [switch]$DesiredOnly) {
    foreach ($section in 'TerminalScheme','TerminalDefaults','Windows','Files') {
        $keys = @($After.$section.PSObject.Properties.Name)
        if (-not $DesiredOnly) { $keys += @($Before.$section.PSObject.Properties.Name) }
        foreach ($key in ($keys | Where-Object { $_ } | Sort-Object -Unique)) {
            $old = ConvertTo-Json -InputObject $Before.$section.$key -Compress -Depth 10
            $new = ConvertTo-Json -InputObject $After.$section.$key -Compress -Depth 10
            if ($old -eq $new) { continue }
            if ($section -eq 'Files') { Write-Host "  ${section}: $key differs" }
            elseif ($section -eq 'Windows') {
                $setting = Get-DotfilesWindowsSettings | Where-Object Label -eq $key
                if ($setting) {
                    $oldStatus = Format-DotfilesWindowsValue $setting $Before.$section.$key
                    $newStatus = Format-DotfilesWindowsValue $setting $After.$section.$key
                    Write-Host "  Windows / ${key}: $oldStatus -> $newStatus"
                }
            }
            else { Write-Host "  $section / ${key}: $old -> $new" }
        }
    }
    if (-not $DesiredOnly -and $Before.TerminalProfile -ne $After.TerminalProfile) {
        Write-Host "  Terminal default profile: $($Before.TerminalProfile) -> $($After.TerminalProfile)"
    }
    if (-not $DesiredOnly -and $null -ne $Before.Apps -and $null -ne $After.Apps) {
        foreach ($app in $After.Apps) { if ($Before.Apps -notcontains $app) { Write-Host "  App added: $app" } }
        foreach ($app in $Before.Apps) { if ($After.Apps -notcontains $app) { Write-Host "  App removed: $app" } }
    } elseif (-not $DesiredOnly) { Write-Warn 'App inventory unavailable for one or both snapshots.' }
}

function Save-DotfilesState([string]$Pass) {
    $commit = if (Get-Command git -ErrorAction SilentlyContinue) { git -C $PSScriptRoot rev-parse HEAD 2>$null }
    $snapshot = [ordered]@{ Date = (Get-Date).ToString('o'); Commit = $commit; State = Get-DotfilesState; Desired = Get-DotfilesDesiredState; Packages = @(Get-DotfilesPackages $Pass | ForEach-Object { "$($_.Source)/$($_.Id)" }) }
    New-Item -ItemType Directory -Path $localState -Force | Out-Null
    $target = Join-Path $localState "pass-$Pass.json"
    $temp = Join-Path $localState ("snapshot-" + [guid]::NewGuid() + '.json')
    try {
        $snapshot | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $temp -Encoding UTF8
        if (Test-Path -LiteralPath $target) { [IO.File]::Replace($temp, $target, [System.Management.Automation.Language.NullString]::Value) }
        else { [IO.File]::Move($temp, $target) }
    } finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp } }
}
