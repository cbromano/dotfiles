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
if (Get-Command git -ErrorAction SilentlyContinue) {
    $report = Join-Path $localState ('comparisons\pass-' + $Pass + '-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $report -Force | Out-Null
    $index = foreach ($entry in (Get-DotfilesFiles).GetEnumerator()) {
        $source = Join-Path "$PSScriptRoot\settings" $entry.Value[0]
        $live = $entry.Value[1]
        $label = $entry.Key
        $status = if (-not (Test-Path -LiteralPath $live -PathType Leaf)) { 'Live file is missing; the repo file would be copied if approved.' }
        elseif ($current.Files.$label -eq $desired.Files.$label) { 'Matches the repo.' }
        else {
            $diffName = "$label.diff"
            $diff = Get-CommandOutput { git --no-pager diff --no-index --no-ext-diff --no-textconv --text -- $live $source }
            if ($LASTEXITCODE -in 0,1) {
                Set-Content -LiteralPath (Join-Path $report $diffName) -Value $diff -Encoding UTF8
                "See $diffName"
            } else { "Git could not compare the files: $($diff.Trim())" }
        }
        "$label`r`n  Live: $live`r`n  Repo: $source`r`n  $status`r`n"
    }
    $indexPath = Join-Path $report 'Compare files.txt'
    @('Live to repo comparisons. Lines beginning with - are live; + are from the repo.', 'These local reports can include private settings.', '') + $index |
        Set-Content -LiteralPath $indexPath -Encoding UTF8
    Write-Host "File comparisons: $indexPath"
} else { Write-Warn 'Git is unavailable; file comparisons could not be generated.' }

Write-Host "App candidates for pass $Pass"
$startApps = if (Get-Command Get-StartApps -ErrorAction SilentlyContinue) { Get-StartApps -ErrorAction SilentlyContinue }
foreach ($package in (@(Get-DotfilesPackages $Pass) + @(Get-DotfilesPackageCandidates $Pass))) {
    $status = if ($current.Apps -contains "$($package.Source)/$($package.Id)") { 'Installed (WinGet export)' }
    elseif ($startApps.Name -contains $package.Name -or $startApps.Name -contains $package.Id.Replace('.', ' ')) { 'Start menu entry found; WinGet did not confirm it' }
    elseif ($null -eq $current.Apps) { 'Unknown (WinGet export unavailable)' }
    else { 'Missing from WinGet export; installation status unconfirmed' }
    Write-Host "  $($package.Name) [$($package.Source)/$($package.Id)]: $status"
}
. "$PSScriptRoot\pins.ps1"
Show-DotfilesPins -OfferUnpin:$OfferPinChanges
