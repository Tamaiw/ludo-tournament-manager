<#
.SYNOPSIS
    Windows-native task runner for the Ludo Tournament Manager.

.DESCRIPTION
    PowerShell counterpart to the Makefile. Same targets, same semantics, same
    paths — so a developer on Windows and a developer on Linux run the same
    commands and get the same result. Requires no WSL and no GNU Make.

    The Makefile remains the reference implementation for Linux/macOS; keep the
    two in sync when adding a target.

.PARAMETER Target
    Task to run. Defaults to 'help'.

.PARAMETER Email
    Email address for the 'seed' / 'docker-seed' targets.

.PARAMETER Password
    Password for the 'seed' / 'docker-seed' targets.

.PARAMETER Name
    Display name for the 'seed' / 'docker-seed' targets. Optional.

.PARAMETER Date
    Backup date (YYYY-MM-DD) for the 'restore' target.

.EXAMPLE
    ./make.ps1 help
    ./make.ps1 build
    ./make.ps1 server
    ./make.ps1 seed -Email dev@example.com -Password 'correct horse battery staple'
    ./make.ps1 test
    ./make.ps1 docker-up
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('help', 'build', 'server', 'seed', 'test', 'fmt', 'vet', 'backup', 'restore', 'clean', 'docker-up', 'docker-down', 'docker-seed')]
    [string]$Target = 'help',

    [string]$Email,
    [string]$Password,
    [string]$Name,
    [string]$Date
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# --- Paths -----------------------------------------------------------------
# All absolute, so the script behaves the same no matter where it is invoked
# from and no longer depends on the current working directory.
$RepoRoot      = $PSScriptRoot
$ServerDir     = Join-Path $RepoRoot 'backend'
$BinDir        = Join-Path $RepoRoot 'bin'
$DataDir       = Join-Path $RepoRoot 'data'
$BackupDir     = Join-Path $RepoRoot 'backups'
$DbPath        = Join-Path $DataDir 'ludo.db'
$ComposeDevFile = Join-Path $RepoRoot 'deploy\docker-compose.dev.yml'

# --- Helpers ---------------------------------------------------------------

function Invoke-Native {
    <#
      Runs a native executable and turns a non-zero exit code into a
      terminating error, so a failed build never looks like a success.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = $RepoRoot
    )

    Push-Location $WorkingDirectory
    $previousErrorAction = $ErrorActionPreference
    $exitCode = 1
    try {
        # Native commands report progress on stderr (docker does this
        # constantly). With $ErrorActionPreference='Stop' that stderr would
        # abort the script before the exit code was ever checked, and it
        # happens as soon as the caller captures the output. Relax the
        # preference for the call and judge success by exit code alone.
        $ErrorActionPreference = 'Continue'
        & $FilePath @Arguments 2>&1 | ForEach-Object { Write-Output "$_" }
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorAction
        Pop-Location
    }

    if ($exitCode -ne 0) {
        throw "'$FilePath' exited with code $exitCode"
    }
}

function New-SessionKey {
    <#
      32 random bytes, base64-encoded — the same shape the Makefile and
      .env.example expect. Uses the instance API so it also works on
      Windows PowerShell 5.1, which lacks the static RandomNumberGenerator.Fill.
    #>
    $bytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    }
    finally {
        $rng.Dispose()
    }
    return [Convert]::ToBase64String($bytes)
}

function Get-SessionKey {
    <#
      Honours SESSION_KEY from the environment so a developer can pin one and
      keep sessions alive across restarts; otherwise generates a fresh key.
      Matches the Makefile's ${SESSION_KEY:-...} behaviour.
    #>
    if ($env:SESSION_KEY) { return $env:SESSION_KEY }
    return (New-SessionKey)
}

function Get-PowerShellExecutable {
    <#
      The PowerShell host running this script. Used to re-invoke backup.ps1 in
      a child process (so its `exit 1` doesn't kill the caller) without
      assuming PowerShell 7 is installed — Windows PowerShell 5.1 is the
      baseline.
    #>
    foreach ($name in @('pwsh.exe', 'powershell.exe')) {
        $candidate = Join-Path $PSHOME $name
        if (Test-Path $candidate) { return $candidate }
    }
    return 'powershell.exe'
}

function Write-Usage {
    Write-Host "Targets:"
    Write-Host "  build          - build the server and seed binaries"
    Write-Host "  server         - run the Go server on the host (dev)"
    Write-Host "  seed -Email <email> -Password <pw> [-Name <name>] - run the seed CLI to create the first manager"
    Write-Host "  test           - go test ./..."
    Write-Host "  fmt            - go fmt ./..."
    Write-Host "  vet            - go vet ./..."
    Write-Host "  backup         - run the host-side backup script (dev)"
    Write-Host "  restore DATE=YYYY-MM-DD - restore a backup to ./data/ludo.db"
    Write-Host "  clean          - remove ./data/*.db"
    Write-Host "  docker-up      - start the dev stack in Docker (Mailpit + containerised app)"
    Write-Host "  docker-down    - stop the dev stack"
    Write-Host "  docker-seed -Email <email> -Password <pw> [-Name <name>] - seed via the containerised seed image"
    Write-Host ""
    Write-Host "On Linux/macOS use 'make <target>' instead."
}

# --- Targets ---------------------------------------------------------------

switch ($Target) {

    'help' {
        Write-Usage
    }

    'build' {
        New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
        Invoke-Native -FilePath 'go' `
            -Arguments @('build', '-o', (Join-Path $BinDir 'server.exe'), './cmd/server') `
            -WorkingDirectory $ServerDir
        Invoke-Native -FilePath 'go' `
            -Arguments @('build', '-o', (Join-Path $BinDir 'seed.exe'), './cmd/seed') `
            -WorkingDirectory $ServerDir
        Write-Host "built bin\server.exe and bin\seed.exe"
    }

    'server' {
        # DB_PATH points at the repo-root data directory — the same file the
        # seed CLI writes to and the same file the container bind-mounts.
        $vars = @{
            'DB_PATH'       = $DbPath
            'PORT'          = '8080'
            'COOKIE_SECURE' = 'false'
            'SESSION_KEY'   = (Get-SessionKey)
            'SMTP_HOST'     = 'localhost'
            'SMTP_PORT'     = '1025'
            'SMTP_FROM'     = 'dev@example.com'
            'PUBLIC_URL'    = 'http://localhost:8080'
        }
        $previous = @{}
        try {
            foreach ($key in $vars.Keys) {
                $previous[$key] = [Environment]::GetEnvironmentVariable($key)
                [Environment]::SetEnvironmentVariable($key, $vars[$key])
            }
            Invoke-Native -FilePath 'go' -Arguments @('run', './cmd/server') -WorkingDirectory $ServerDir
        }
        finally {
            foreach ($key in $previous.Keys) {
                [Environment]::SetEnvironmentVariable($key, $previous[$key])
            }
        }
    }

    'seed' {
        if (-not $Email -or -not $Password) {
            throw "seed requires -Email and -Password"
        }
        $previousDbPath = [Environment]::GetEnvironmentVariable('DB_PATH')
        try {
            [Environment]::SetEnvironmentVariable('DB_PATH', $DbPath)
            $args = @('run', './cmd/seed', '--email', $Email, '--password', $Password)
            if ($Name) { $args += @('--name', $Name) }
            Invoke-Native -FilePath 'go' -Arguments $args -WorkingDirectory $ServerDir
        }
        finally {
            [Environment]::SetEnvironmentVariable('DB_PATH', $previousDbPath)
        }
    }

    'test' {
        Invoke-Native -FilePath 'go' -Arguments @('test', './...') -WorkingDirectory $ServerDir
    }

    'fmt' {
        Invoke-Native -FilePath 'go' -Arguments @('fmt', './...') -WorkingDirectory $ServerDir
    }

    'vet' {
        Invoke-Native -FilePath 'go' -Arguments @('vet', './...') -WorkingDirectory $ServerDir
    }

    'backup' {
        Invoke-Native -FilePath (Get-PowerShellExecutable) `
            -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $RepoRoot 'deploy\scripts\backup.ps1'))
    }

    'restore' {
        if (-not $Date) { throw "restore requires -Date YYYY-MM-DD" }
        $source = Join-Path $BackupDir "ludo-$Date.db"
        if (-not (Test-Path $source)) {
            throw "backup not found: $source"
        }
        New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
        Copy-Item -Path $source -Destination $DbPath -Force
        Write-Host "restored data/ludo.db from backups/ludo-$Date.db"
    }

    'clean' {
        Get-ChildItem -Path $DataDir -Filter '*.db*' -File -ErrorAction SilentlyContinue |
            Remove-Item -Force
        Write-Host "removed database files from data\"
    }

    'docker-up' {
        Invoke-Native -FilePath 'docker' `
            -Arguments @('compose', '-f', $ComposeDevFile, '--profile', 'app', 'up', '-d', '--build')
        Write-Host "app    -> http://localhost:8080"
        Write-Host "mail   -> http://localhost:8025"
    }

    'docker-down' {
        Invoke-Native -FilePath 'docker' `
            -Arguments @('compose', '-f', $ComposeDevFile, '--profile', 'app', 'down')
    }

    'docker-seed' {
        if (-not $Email -or -not $Password) {
            throw "docker-seed requires -Email and -Password"
        }
        $args = @('compose', '-f', $ComposeDevFile, '--profile', 'seed', 'run', '--rm', 'seed',
            '--email', $Email, '--password', $Password)
        if ($Name) { $args += @('--name', $Name) }
        Invoke-Native -FilePath 'docker' -Arguments $args
    }

    default {
        Write-Usage
        exit 1
    }
}
