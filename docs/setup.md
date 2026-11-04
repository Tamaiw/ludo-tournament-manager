# Developer Setup

Setup guide for installing all developer software required before working on the Ludo tournament manager. Cross-platform (Linux + Windows).

## Requirements

| Tool | Why | Verify |
|------|-----|--------|
| Go 1.26+ | Backend language (`go.mod` requires 1.26.0) | `go version` |
| Docker + Compose | Local dev (app + Mailpit) | `docker --version` and `docker compose version` |
| Git | Version control | `git --version` |
| VS Code + Go extension | Editor + gopls (Go language server) | `code --version` and `gopls --version` |
| SQLite CLI | Inspect / back up the DB | `sqlite3 --version` |
| GNU Make *or* PowerShell | Run helper scripts (optional) | `make --version` or `pwsh -v` |

> **Task runner.** On Linux/macOS use `make <target>`. On Windows use
> `./make.ps1 <target>` — a PowerShell mirror of the Makefile with identical
> targets, semantics and paths. It needs nothing beyond the Windows PowerShell
> 5.1 that ships with the OS: no WSL and no GNU Make required. Keep the two in
> sync when adding a target.

## Linux

### Go

```bash
# Arch / Manjaro
sudo pacman -S go

# Debian / Ubuntu / derivatives
sudo apt install golang-go

# Or install the latest stable from go.dev (recommended):
curl -LO https://go.dev/dl/go1.26.X.linux-amd64.tar.gz
sudo rm -rf /usr/local/go
sudo tar -C /usr/local -xzf go1.26.X.linux-amd64.tar.gz
echo 'export PATH=$PATH:/usr/local/go/bin' | sudo tee -a /etc/profile.d/go.sh
# log out and back in, or:
source /etc/profile.d/go.sh
```

Verify: `go version`

### Docker + Compose

```bash
# Arch / Manjaro
sudo pacman -S docker docker-compose

# Debian / Ubuntu / derivatives
sudo apt install docker.io docker-compose-plugin
sudo usermod -aG docker "$USER"
# log out and back in for the docker group to take effect
```

Verify: `docker --version` and `docker compose version`

### Git

```bash
sudo apt install git      # or distro equivalent
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
```

Verify: `git --version`

### VS Code + Go extension

Download the `.deb`, `.rpm`, or AppImage from <https://code.visualstudio.com/Download> and install. Then:

```bash
code --install-extension golang.go
```

This installs the official Go extension, which automatically downloads `gopls` (the Go language server) and the Delve debugger.

Verify: `code --version` and `gopls --version`

If `gopls` is on `$GOPATH/bin` but not on `PATH`, add it:

```bash
echo 'export PATH="$PATH:$(go env GOPATH)/bin"' >> ~/.bashrc
source ~/.bashrc
```

### SQLite CLI

```bash
sudo apt install sqlite3      # or distro equivalent
```

Verify: `sqlite3 --version`

### Make / PowerShell (optional)

On Linux and macOS, `make` is usually pre-installed:

```bash
sudo apt install make   # or distro equivalent
```

Verify: `make --version`

On Windows, skip GNU Make entirely and use the bundled PowerShell runner —
`./make.ps1 <target>` mirrors every `make` target, so the workflow is identical
on both platforms:

```powershell
.\make.ps1 help
.\make.ps1 build
.\make.ps1 server
```

Verify: `pwsh -v` (PowerShell 7) or `powershell -v` (Windows PowerShell 5.1).
Both are supported; the script targets 5.1 as the baseline.

## Windows

### Go

Download the MSI from <https://go.dev/dl/>. Run the installer, accept defaults (PATH updated automatically). Open a fresh PowerShell / Git Bash.

Verify: `go version`

### Docker

Download Docker Desktop from <https://www.docker.com/products/docker-desktop/>. The setup wizard enables WSL2 — accept that.

Verify (in PowerShell): `docker --version` and `docker compose version`

### Git

Download from <https://git-scm.com/download/win>. Accept defaults.

```powershell
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
```

Verify: `git --version`

### VS Code + Go extension

Download installer from <https://code.visualstudio.com/Download>. Open VS Code, install the **Go** extension (`golang.go`) from the Extensions marketplace. It bundles `gopls` automatically.

Verify: `code --version` in PowerShell.

### gopls standalone (only if not using VS Code)

```powershell
go install golang.org/x/tools/gopls@latest
# Add %USERPROFILE%\go\bin to PATH via System Properties → Environment Variables
```

Verify: `gopls --version`

### SQLite CLI

Download the `sqlite-tools-win-x64` zip from <https://www.sqlite.org/download.html>. Extract somewhere stable (e.g. `C:\Tools\sqlite`) and add that folder to PATH.

Verify: `sqlite3 --version` in PowerShell.

### Task runner

No GNU Make needed on Windows. The repo ships `make.ps1`, a PowerShell mirror of
the Makefile with identical targets and semantics:

```powershell
.\make.ps1 help
```

Verify: `.\make.ps1 help` prints the target list.

If PowerShell refuses to run the script, either unblock the file (Git marks
cloned scripts as downloaded) or relax the policy for your user:

```powershell
Get-ChildItem -Recurse -Include *.ps1 | Unblock-File
# or, per-process:
powershell -ExecutionPolicy Bypass -File .\make.ps1 help
```

If you prefer GNU Make, `choco install make` also works — the Makefile is
unchanged and stays the reference implementation.

## Verification (both OSes)

After installing, all of these should succeed:

```bash
go version              # go1.26+ (any OS/arch)
docker --version        # 20+
docker compose version  # v2+
git --version           # 2+
code --version          # 1.7X+
gopls --version         # v0.40+ (auto-installed by Go extension)
sqlite3 --version       # 3.4X+
make --version          # 4+ (optional — Linux/macOS)
```

On Windows, substitute `.\make.ps1 help` for `make --version`.

## After setup — repo smoke test

Clone the repo and verify the toolchain end-to-end:

```bash
git clone <repo>
cd ludo-tournament-manager

# Builds and runs the whole test suite.
make test               # or: .\make.ps1 test  (Windows)

# Toolchain compiles and links both binaries.
make build              # or: .\make.ps1 build

# SQLite CLI responds.
sqlite3 :memory: ".version"

# Docker stack comes up (Mailpit only).
docker compose -f deploy/docker-compose.dev.yml up -d
```

On Windows the equivalent is:

```powershell
git clone <repo>
cd ludo-tournament-manager
.\make.ps1 test
.\make.ps1 build
sqlite3 :memory: ".version"
docker compose -f deploy/docker-compose.dev.yml up -d
```

If all of the above work, the developer environment is ready. The next step depends on the state of the wayfinder map: when the remaining frontier tickets close, real implementation can begin.

## Running the app

Three ways to start it, in increasing order of "everything is in a container".
All three work identically on Windows and Linux.

### 1. Host binary + Docker Mailpit (default)

The Go server runs on the host; Mailpit captures outgoing email.

```bash
docker compose -f deploy/docker-compose.dev.yml up -d
make server
```

```powershell
docker compose -f deploy/docker-compose.dev.yml up -d
.\make.ps1 server
```

### 2. Everything in Docker

The same command on every OS. The app is served at
<http://localhost:8080>, Mailpit at <http://localhost:8025>.

```bash
make docker-up
```

```powershell
.\make.ps1 docker-up
```

### 3. Fully local, no Docker

No email capture — invites and password resets will fail with a connection
error, everything else works.

```bash
make server
```

```powershell
.\make.ps1 server
```

### Creating the first manager

Required before you can sign in. Both the server and the seed CLI read and
write the same database at `./data/ludo.db`:

```bash
make seed EMAIL=dev@example.com PW='correct horse battery staple' NAME='Dev Manager'
```

```powershell
.\make.ps1 seed -Email dev@example.com -Password 'correct horse battery staple' -Name 'Dev Manager'
```

Then open <http://localhost:8080/sign-in>.

## Notes for AI agents

The opencode configuration at `~/.config/opencode/` already provides the two MCP servers this codebase needs:

- **`codebase-memory-mcp`** — structural code discovery (`search_graph`, `trace_path`, `get_code_snippet`, `check_index_coverage`).
- **`context7`** — current library / framework / SDK documentation lookup.

No additional MCP servers are required for this Go project.