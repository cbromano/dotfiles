function Show-DotfilesPins([switch]$OfferUnpin) {
    $path = Join-Path $PSScriptRoot 'settings\pins.json'
    if (-not (Test-Path -LiteralPath $path)) { return }
    $preferences = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    $observed = @{ Start = $null; Taskbar = $null }
    if (Get-Command Export-StartLayout -ErrorAction SilentlyContinue) {
        $temp = Join-Path ([IO.Path]::GetTempPath()) ("start-" + [guid]::NewGuid() + '.json')
        try {
            Export-StartLayout -Path $temp -ErrorAction Stop
            $observed.Start = @( (Get-Content -LiteralPath $temp -Raw | ConvertFrom-Json).pinnedList |
                ForEach-Object { $_.PSObject.Properties.Value } )
        } catch { Write-Warn 'Could not read Start pins on this Windows session.' }
        finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp } }
    }

    foreach ($surface in 'Taskbar','Start') {
        $layout = $preferences.$surface
        if ($layout.Pin) {
            Write-Host "$surface preferred pins (in order): $($layout.Pin -join ', ')"
            if ($OfferUnpin -and (Confirm-DotfilesChange "Review preferred $surface pins")) {
                Pause-For "Use the Windows context menu to pin installed apps to ${surface}: $($layout.Pin -join ', '). Leave missing apps for later."
            }
        }
        foreach ($name in $layout.Unpin) {
            $match = switch ($name) {
                'Microsoft Edge' { 'Microsoft Edge|MSEdge|Microsoft\.MicrosoftEdge' }
                'Microsoft Store' { 'Microsoft Store|Microsoft\.WindowsStore' }
                'Copilot' { 'Copilot' }
                default { [regex]::Escape($name) }
            }
            if ($null -eq $observed[$surface]) {
                Write-Host "$surface / ${name}: check whether it is pinned."
            } elseif ($observed[$surface] -match $match) {
                Write-Host "$surface / ${name}: matching pin found."
            } else { continue }
            if ($OfferUnpin -and (Confirm-DotfilesChange "Review and unpin $name from $surface if present")) {
                Pause-For "On $surface, right-click the $name pin and choose Unpin, then return here."
            }
        }
    }
}