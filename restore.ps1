#Requires -RunAsAdministrator
param([Parameter(Mandatory)][string]$BackupDirectory)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\helpers.ps1"
$backup = (Resolve-Path -LiteralPath $BackupDirectory).Path
$root = Join-Path $HOME '.dotfiles_backup'
if ((Split-Path -Parent $backup) -ne $root) { throw "Choose a run directory directly under $root." }

foreach ($name in 'files.jsonl','registry.jsonl','git.jsonl') {
    $log = Join-Path $backup $name
    if (-not (Test-Path -LiteralPath $log)) { continue }
    $entries = @(Get-Content -LiteralPath $log | ForEach-Object { $_ | ConvertFrom-Json })
    [array]::Reverse($entries)
    foreach ($entry in $entries) {
        switch ($name) {
            'files.jsonl' {
                if (-not (Confirm-DotfilesChange "Restore $($entry.Path)? This replaces or removes the current file.")) { continue }
                if ($entry.Backup) {
                    $source = Join-Path $backup $entry.Backup
                    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing backup: $source" }
                    Copy-DotfilesConfig $source $entry.Path
                    if ($entry.Link) {
                        Write-Warn "Restored file contents. Previous symlink target: $($entry.Link)"
                    }
                } elseif (Get-Item -LiteralPath $entry.Path -Force -ErrorAction SilentlyContinue) {
                    Backup-DotfilesFile $entry.Path
                    Remove-Item -LiteralPath $entry.Path -Force
                }
            }
            'registry.jsonl' {
                if (-not (Confirm-DotfilesChange "Restore $($entry.Path) / $($entry.Name)")) { continue }
                if ($entry.Exists) {
                    if (-not (Test-Path -LiteralPath $entry.Path)) { New-Item -Path $entry.Path -Force | Out-Null }
                    New-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -Value $entry.Value -PropertyType $entry.Kind -Force | Out-Null
                } else {
                    Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction SilentlyContinue
                }
            }
            'git.jsonl' {
                if (-not (Confirm-DotfilesChange "Restore Git $($entry.Name)")) { continue }
                git config --global --unset-all $entry.Name
                if ($LASTEXITCODE -notin 0,5) { throw "Could not clear $($entry.Name)." }
                foreach ($value in $entry.Values) {
                    git config --global --add $entry.Name $value
                    if ($LASTEXITCODE -ne 0) { throw "Could not restore $($entry.Name)." }
                }
            }
        }
    }
}
Write-Info 'Sign out and back in if Windows settings need to refresh.'