# Shared helpers, dot-sourced by install.ps1 (not run directly).
# A fresh machine runs these under Windows PowerShell 5.1, which reads BOM-less files as
# Windows-1252: keep them plain ASCII.

# One timestamped backup folder per run, created only if needed
$script:BackupDir = Join-Path $HOME ".dotfiles_backup\$(Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff')"

# One Write-Host per line (a colored tag via -NoNewline splits the line in logged runs)
$e = [char]27
function Write-Info([string]$msg)  { Write-Host "$e[34m[info]$e[0m $msg" }
function Write-Warn([string]$msg)  { Write-Host "$e[33m[warn]$e[0m $msg" }
function Write-Err([string]$msg)   { Write-Host "$e[31m[error]$e[0m $msg" }

# Prompt for a manual step, then wait for Enter
function Pause-For([string]$msg) {
    Write-Host ''
    Write-Host $msg
    Read-Host 'Press enter to continue...' | Out-Null
}

# Read a manifest file's entries, skipping comments and blank lines
function Read-Manifest([string]$path) {
    Get-Content $path | Where-Object { $_ -notmatch '^\s*#' -and $_ -notmatch '^\s*$' } | ForEach-Object { $_.Trim() }
}

# Link-WithBackup <source> <target>: symlink, backing up any real file already
# at <target>. Skips links that already point at <source>.
function Link-WithBackup([string]$src, [string]$dst) {
    if (-not (Test-Path $src)) { Write-Warn "Skipping link for ${dst}: source ${src} does not exist."; return }
    $existing = Get-Item -LiteralPath $dst -ErrorAction SilentlyContinue
    # .Target works in 5.1 and 7 (.LinkTarget is 7-only); 5.1 returns an array
    $target = if ($existing) { @($existing.Target)[0] -replace '^\\\\\?\\', '' }
    if ($existing -and $existing.LinkType -eq 'SymbolicLink' -and $target -and
        [IO.Path]::GetFullPath($target) -eq [IO.Path]::GetFullPath($src)) {
        Write-Info "$dst is already linked. Skipping."; return
    }
    if ($existing -and $existing.LinkType -ne 'SymbolicLink') {
        New-Item -ItemType Directory -Force $script:BackupDir | Out-Null
        Move-Item $dst (Join-Path $script:BackupDir $existing.Name)
        Write-Info "Backed up existing $($existing.Name) to $script:BackupDir\"
    } elseif ($existing) {
        Remove-Item $dst -Force   # a stale link pointing elsewhere
    }
    New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
    New-Item -ItemType SymbolicLink -Path $dst -Target $src | Out-Null
    Write-Info "Linked $dst -> $src"
}

# Run a native command and return its stdout + stderr as one string ($LASTEXITCODE stays
# set). Under 5.1 with $ErrorActionPreference = 'Stop', a native command's stderr becomes a
# terminating error, which would kill probes like `gh auth status`.
function Get-CommandOutput([scriptblock]$command) {
    $ErrorActionPreference = 'Continue'
    # stderr arrives as error records; keep just the message (the full rendering includes the calling line)
    (& $command 2>&1 | ForEach-Object { if ($_ -is [Management.Automation.ErrorRecord]) { $_.Exception.Message } else { $_ } } | Out-String)
}

# Run a native command, streaming its output; stderr lines print as plain text instead of
# becoming terminating errors (which they do under 5.1 when output is redirected to a log)
function Invoke-Native([scriptblock]$command) {
    $ErrorActionPreference = 'Continue'
    & $command 2>&1 | ForEach-Object { if ($_ -is [Management.Automation.ErrorRecord]) { $_.Exception.Message } else { $_ } }
}

# Re-read PATH from the registry so tools winget just installed are callable in this session
function Update-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Confirm-DotfilesChange([string]$Message, [switch]$Baseline) {
    if ($NoInput) { return [bool]$Baseline }
    return (Read-Host "$Message [y/N]") -match '^(y|yes)$'
}

function Add-DotfilesBackupRecord($Record, [string]$File) {
    New-Item -ItemType Directory -Path $script:BackupDir -Force | Out-Null
    $Record | ConvertTo-Json -Depth 8 -Compress | Add-Content -LiteralPath (Join-Path $script:BackupDir $File) -Encoding UTF8
}

function Backup-DotfilesFile([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    $copy = $null
    $link = $null
    if ($item) {
        if ($item.PSIsContainer) { throw "Expected a file at $Path." }
        if ($item.LinkType -eq 'SymbolicLink') { $link = @($item.Target)[0] }
        $copy = [guid]::NewGuid().ToString() + '-' + $item.Name
        New-Item -ItemType Directory -Path $script:BackupDir -Force | Out-Null
        [IO.File]::Copy($Path, (Join-Path $script:BackupDir $copy))
    }
    Add-DotfilesBackupRecord @{ Path = $Path; Backup = $copy; Link = $link } 'files.jsonl'
}

function Write-DotfilesText([string]$Path, [string]$Text) {
    $temp = Join-Path (Split-Path -Parent $Path) ([guid]::NewGuid().ToString() + '.tmp')
    try {
        [IO.File]::WriteAllText($temp, $Text + [Environment]::NewLine)
        [IO.File]::Replace($temp, $Path, [System.Management.Automation.Language.NullString]::Value)
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp }
    }
}

function Copy-DotfilesConfig([string]$Source, [string]$Destination) {
    Backup-DotfilesFile $Destination
    $parent = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $temp = Join-Path $parent ([guid]::NewGuid().ToString() + '.tmp')
    try {
        [IO.File]::Copy($Source, $temp)
        $existing = Get-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        if ($existing -and $existing.LinkType -eq 'SymbolicLink') {
            Remove-Item -LiteralPath $Destination -Force
            try { [IO.File]::Move($temp, $Destination) }
            catch {
                if (-not (Get-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue)) {
                    New-Item -ItemType SymbolicLink -Path $Destination -Target @($existing.Target)[0] | Out-Null
                }
                throw
            }
        } elseif ($existing) { [IO.File]::Replace($temp, $Destination, [System.Management.Automation.Language.NullString]::Value) }
        else { [IO.File]::Move($temp, $Destination) }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp }
    }
}