param([ValidateSet('1','2','3','4')][string]$Pass = '1', [switch]$OfferPinChanges)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\helpers.ps1"
. "$PSScriptRoot\state.ps1"
. "$PSScriptRoot\settings.ps1"

$current = Get-DotfilesState
$previousFile = Join-Path $localState "pass-$Pass.json"
if (Test-Path -LiteralPath $previousFile) {
    $previous = Get-Content -LiteralPath $previousFile -Raw | ConvertFrom-Json
    Write-Host "Changes since pass $Pass on $($previous.Date) (commit $($previous.Commit))"
    Compare-DotfilesState $previous.State $current
} else {
    Write-Host "No previous snapshot for pass $Pass."
}

$desired = Get-DotfilesDesiredState
if ($previous.Desired) {
    Write-Host 'Repo settings changed since this pass'
    Compare-DotfilesState $previous.Desired $desired -DesiredOnly
    $expected = @(Get-DotfilesPackages $Pass | ForEach-Object { "$($_.Source)/$($_.Id)" })
    foreach ($id in $expected) { if ($previous.Packages -notcontains $id) { Write-Host "  Manifest added: $id" } }
    foreach ($id in $previous.Packages) { if ($expected -notcontains $id) { Write-Host "  Manifest removed: $id" } }
}
Write-Host 'Current machine compared with repo settings'
Compare-DotfilesState $current $desired -DesiredOnly
Write-Host "App candidates for pass $Pass"
foreach ($package in (@(Get-DotfilesPackages $Pass) + @(Get-DotfilesPackageCandidates $Pass))) {
    $status = if ($null -eq $current.Apps) { 'unknown' } elseif ($current.Apps -contains "$($package.Source)/$($package.Id)") { 'installed' } else { 'not detected' }
    Write-Host "  $($package.Id) [$($package.Source)]: $status"
}
. "$PSScriptRoot\pins.ps1"
Show-DotfilesPins -OfferUnpin:$OfferPinChanges
