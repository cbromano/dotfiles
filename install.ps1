#Requires -RunAsAdministrator
param(
    [ValidateSet('1','2','3','4')][string]$Pass = '1',
    [switch]$NoInput,
    [switch]$Preview
)
$ErrorActionPreference = 'Stop'
if ($Preview) {
    & "$PSScriptRoot\review.ps1" -Pass $Pass
    return
}
. "$PSScriptRoot\helpers.ps1"
. "$PSScriptRoot\state.ps1"
. "$PSScriptRoot\settings.ps1"
. "$PSScriptRoot\pins.ps1"

$packages = @(Get-DotfilesPackages $Pass)
$offeredPackages = @()
if (-not $NoInput) { $offeredPackages = @(Get-DotfilesPackageCandidates $Pass) }
if (($packages.Count -or $offeredPackages.Count) -and -not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw 'WinGet is unavailable. Open or update App Installer and retry.'
}

$failed = @()
foreach ($package in ($packages + $offeredPackages)) {
    $probe = Get-CommandOutput { winget list --id $package.Id --exact --source $package.Source --accept-source-agreements --disable-interactivity }
    if ($LASTEXITCODE -eq 0 -and $probe -match [regex]::Escape($package.Id)) {
        Write-Info "$($package.Id) is already installed."
        continue
    }
    if (-not (Confirm-DotfilesChange "Install $($package.Id) [$($package.Source)]" -Baseline:($packages -contains $package))) { continue }
    $silent = @()
    if ($package.Source -ne 'msstore') { $silent = @('--silent') }
    Invoke-Native { winget install --id $package.Id --exact --source $package.Source @silent --no-upgrade --accept-source-agreements --accept-package-agreements --disable-interactivity }
    if ($LASTEXITCODE -ne 0) { $failed += $package.Id }
}
Update-Path

if ($Pass -eq '1') {
    . "$PSScriptRoot\fonts.ps1"
    try { Install-JetBrainsMono }
    catch {
        Write-Warn "Could not install JetBrains Mono: $($_.Exception.Message)"
        $failed += 'JetBrains Mono'
    }

    foreach ($entry in (Get-DotfilesFiles).GetEnumerator()) {
        $source = Join-Path "$PSScriptRoot\settings" $entry.Value[0]
        $destination = $entry.Value[1]
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            if ((Get-FileHash -LiteralPath $source).Hash -eq (Get-FileHash -LiteralPath $destination).Hash) { continue }
        }
        $optional = $entry.Key -in 'VS Code keybindings','Global Ruff','Global Prettier'
        $exists = Test-Path -LiteralPath $destination
        if (Confirm-DotfilesChange "Apply $($entry.Key) at $destination" -Baseline:(-not $optional -and -not $exists)) {
            Copy-DotfilesConfig $source $destination
        }
    }

    $terminal = $null
    if (Test-Path -LiteralPath $terminalSettings) {
        try {
            $terminal = Get-Content -LiteralPath $terminalSettings -Raw | ConvertFrom-Json
        } catch {
            Write-Warn "Skipping Windows Terminal settings at ${terminalSettings}: $($_.Exception.Message)"
        }
    } else { Write-Warn 'Open Windows Terminal once and rerun pass 1 to configure its palette.' }

    if ($terminal) {
        $before = ConvertTo-Json -InputObject $terminal -Depth 100
        $desired = Get-DotfilesDesiredState
        $scheme = $desired.TerminalScheme
        $schemes = @($terminal.schemes | Where-Object { $_ })
        $matches = @($schemes | Where-Object name -eq $scheme.name)
        if ($matches.Count -ne 1 -or (ConvertTo-Json -InputObject $matches[0] -Compress) -ne (ConvertTo-Json -InputObject $scheme -Compress)) {
            $schemes = @($schemes | Where-Object name -ne $scheme.name) + $scheme
            $terminal | Add-Member -NotePropertyName schemes -NotePropertyValue $schemes -Force
        }
        if ($terminal.profiles -and -not $terminal.profiles.defaults) {
            $terminal.profiles | Add-Member -NotePropertyName defaults -NotePropertyValue ([pscustomobject]@{}) -Force
        }
        if ($terminal.profiles.defaults) {
            foreach ($property in $desired.TerminalDefaults.PSObject.Properties) {
                $terminal.profiles.defaults | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value -Force
            }
        }
        $profile = $terminal.profiles.list | Where-Object source -eq 'Windows.Terminal.PowershellCore' | Select-Object -First 1
        if ($profile -and $terminal.defaultProfile -ne $profile.guid -and (Confirm-DotfilesChange 'Set PowerShell 7 as the Terminal default profile')) {
            $terminal | Add-Member -NotePropertyName defaultProfile -NotePropertyValue $profile.guid -Force
        }
        $after = ConvertTo-Json -InputObject $terminal -Depth 100
        if ($before -ne $after -and (Confirm-DotfilesChange 'Write the proposed Terminal changes')) {
            Backup-DotfilesFile $terminalSettings
            Write-DotfilesText $terminalSettings $after
        }
    }

    $shell = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($shell) {
        $null = Get-CommandOutput { & $shell.Source -NoProfile -Command 'if (-not (Get-Module -ListAvailable PSFzf)) { exit 1 }' }
        if ($LASTEXITCODE -ne 0 -and (Confirm-DotfilesChange 'Install the PSFzf PowerShell module')) {
            Invoke-Native { & $shell.Source -NoProfile -Command '$ErrorActionPreference = "Stop"; Install-PSResource PSFzf -Scope CurrentUser -TrustRepository -Quiet' }
            if ($LASTEXITCODE -ne 0) { $failed += 'PSFzf' }
        }
    }

    $code = Get-Command code -ErrorAction SilentlyContinue
    if ($code) {
        $extensions = (Get-CommandOutput { & $code.Source --list-extensions }) -split '\r?\n'
        foreach ($extension in 'esbenp.prettier-vscode','charliermarsh.ruff') {
            if ($extensions -notcontains $extension -and (Confirm-DotfilesChange "Install VS Code extension $extension")) {
                Invoke-Native { & $code.Source --install-extension $extension }
                if ($LASTEXITCODE -ne 0) { $failed += $extension }
            }
        }
    }
    Set-DotfilesWindowsSettings
    Show-DotfilesPins -OfferUnpin:(-not $NoInput)
}

if (Test-Path -LiteralPath $script:BackupDir) { Write-Info "Backups: $script:BackupDir" }
if ($failed.Count) { throw "Pass $Pass was incomplete. Rerun to retry: $($failed -join ', ')" }
Save-DotfilesState $Pass
Write-Info "Pass $Pass complete. If Windows settings do not refresh, sign out and back in."
