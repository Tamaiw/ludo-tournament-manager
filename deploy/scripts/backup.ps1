<#
.SYNOPSIS
    Host-side backup of the SQLite database (Windows counterpart of backup.sh).

.DESCRIPTION
    Takes a consistent snapshot of the live SQLite file, verifies its
    integrity, and prunes snapshots older than 30 days.

    Mirrors deploy/scripts/backup.sh exactly so the same operational runbook
    works on a Windows dev machine and a Linux server.

.PARAMETER DbPath
    Path to the live SQLite file. Defaults to <repo>\data\ludo.db.

.PARAMETER BackupDir
    Directory where snapshots land. Defaults to <repo>\backups.

.PARAMETER RetentionDays
    Snapshots older than this many days are deleted. Defaults to 30.

.EXAMPLE
    ./deploy/scripts/backup.ps1

.EXAMPLE
    # Scheduled Task, daily at 03:00:
    pwsh -NoProfile -File C:\src\ludo-tournament-manager\deploy\scripts\backup.ps1
#>
[CmdletBinding()]
param(
    [string]$DbPath,
    [string]$BackupDir,
    [int]$RetentionDays = 30
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

if (-not $DbPath) { $DbPath = Join-Path $RepoRoot 'data\ludo.db' }
if (-not $BackupDir) { $BackupDir = Join-Path $RepoRoot 'backups' }

# UTC date, matching the bash script's `date -u +%F`.
$stamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd')
$dest = Join-Path $BackupDir "ludo-$stamp.db"

# SQLite's CLI handles forward slashes more reliably than Windows backslashes
# inside the `.backup` dot-command.
$dbForSqlite = $DbPath -replace '\\', '/'
$destForSqlite = $dest -replace '\\', '/'

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $ts = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    Write-Host "$ts $Level $Message"
}

# --- Preflight -------------------------------------------------------------

if (-not (Get-Command sqlite3 -ErrorAction SilentlyContinue)) {
    Write-Log 'sqlite3 CLI not found in PATH' 'ERROR'
    exit 1
}

if (-not (Test-Path $DbPath)) {
    Write-Log "DB file $DbPath not found" 'ERROR'
    exit 1
}

New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null

# --- Backup ----------------------------------------------------------------

# `sqlite3 .backup` is safe under concurrent writes.
& sqlite3 $dbForSqlite ".backup '$destForSqlite'"
if ($LASTEXITCODE -ne 0) {
    Write-Log "sqlite3 .backup failed for $dest" 'ERROR'
    exit 1
}

# --- Integrity check -------------------------------------------------------

$result = (& sqlite3 $destForSqlite 'PRAGMA integrity_check;') | Out-String
$result = $result.Trim()

if ($result -ne 'ok') {
    Write-Log "integrity_check failed for ${dest}: $result" 'ERROR'

    # Optional alert. Mirrors the bash script's `mail` pipe.
    $alertTo = $env:EMAIL_ALERT_TO
    if ($alertTo) {
        $smtpHost = if ($env:SMTP_HOST) { $env:SMTP_HOST } else { 'localhost' }
        $smtpPort = if ($env:SMTP_PORT) { [int]$env:SMTP_PORT } else { 25 }

        try {
            $client = New-Object System.Net.Mail.SmtpClient($smtpHost, $smtpPort)
            if ($env:SMTP_USERNAME) {
                $credential = New-Object System.Net.NetworkCredential(
                    $env:SMTP_USERNAME,
                    $(if ($env:SMTP_PASSWORD) { $env:SMTP_PASSWORD } else { '' })
                )
                $client.Credentials = $credential
            }
            $message = New-Object System.Net.Mail.MailMessage(
                'ludo-backup@localhost',
                $alertTo,
                '[ludo] backup integrity FAILED',
                "DB: $DbPath`nBackup: $dest`nResult: $result"
            )
            $client.Send($message)
            Write-Log "alert email sent to $alertTo"
        }
        catch {
            Write-Log "warning: mail delivery failed: $($_.Exception.Message)" 'WARN'
        }
    }
    exit 1
}

# --- Retention -------------------------------------------------------------

$cutoff = (Get-Date).ToUniversalTime().AddDays(-$RetentionDays)
Get-ChildItem -Path $BackupDir -Filter 'ludo-*.db' -File -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTimeUtc -lt $cutoff } |
    Remove-Item -Force

Write-Log "backup OK: $dest"
