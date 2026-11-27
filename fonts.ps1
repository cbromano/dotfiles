function Install-JetBrainsMono {
    $fontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
    $fontKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    $styles = 'Thin', 'ExtraLight', 'Light', 'Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold'
    $faces = foreach ($style in $styles) {
        if ($style -eq 'Regular') { 'Regular'; 'Italic' }
        else { $style; "${style}Italic" }
    }
    $pending = foreach ($face in $faces) {
        $file = "JetBrainsMono-$face.ttf"
        $path = Join-Path $fontDir $file
        $name = "JetBrains Mono $face (TrueType)"
        $registered = (Get-ItemProperty -LiteralPath $fontKey -Name $name -ErrorAction SilentlyContinue).$name
        if ($registered -ne $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
            [pscustomobject]@{ File = $file; Path = $path; Name = $name }
        }
    }
    if (-not $pending) { return }
    if (-not (Confirm-DotfilesChange 'Install JetBrains Mono fonts for this user' -Baseline)) { return }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archivePath = Join-Path ([IO.Path]::GetTempPath()) ("jetbrains-mono-$([guid]::NewGuid()).zip")
    try {
        Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/JetBrains/JetBrainsMono/releases/download/v2.304/JetBrainsMono-2.304.zip' -OutFile $archivePath
        $archive = [IO.Compression.ZipFile]::OpenRead($archivePath)
        try {
            New-Item -ItemType Directory -Path $fontDir -Force | Out-Null
            if (-not (Test-Path -LiteralPath $fontKey)) { New-Item -Path $fontKey | Out-Null }
            foreach ($font in $pending) {
                if (-not (Test-Path -LiteralPath $font.Path -PathType Leaf)) {
                    $entry = $archive.GetEntry("fonts/ttf/$($font.File)")
                    if (-not $entry) { throw "Font archive is missing $($font.File)." }
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $font.Path)
                }
                New-ItemProperty -LiteralPath $fontKey -Name $font.Name -Value $font.Path -PropertyType String -Force | Out-Null
            }
        } finally { $archive.Dispose() }
    } finally {
        if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath }
    }
    Write-Info 'JetBrains Mono installed. Restart apps or sign out and back in if the font is not listed yet.'
}
