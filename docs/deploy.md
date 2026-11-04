# Deployment

The Ludo Tournament Manager ships as a single Go binary plus an SQLite file,
deployed via Docker Compose. One `git clone` plus a one-shot seed command
brings up a working tournament server on a fresh VPS.

## Layout

```
deploy/
├── Dockerfile               multi-stage build (Go 1.26 → alpine:3.20)
├── docker-compose.yml       app + caddy + seed services
├── docker-compose.dev.yml    Mailpit (+ optional containerised app)
├── Caddyfile                HTTPS termination + ACME
└── scripts/
    ├── backup.sh            host-side nightly SQLite backup (Linux/macOS)
    └── backup.ps1           host-side nightly SQLite backup (Windows)
```

The SQLite database lives at `./data/ludo.db` on the host and bind-mounts into
the `app` container at `/data/ludo.db`. Backups land at `./backups/` and are
created by the host-side `backup.sh` / `backup.ps1` scripts.

## First-run flow (production)

```bash
git clone git@github.com:Tamaiw/ludo-tournament-manager.git
cd ludo-tournament-manager

cp .env.example .env
$EDITOR .env                  # at minimum: SESSION_KEY, SMTP_*, PUBLIC_URL

# Generate SESSION_KEY:
head -c 32 /dev/urandom | base64

# Initialise the first manager (creates a users row; idempotent — fails
# cleanly if it already exists):
docker compose -f deploy/docker-compose.yml run --rm --build seed \
  --email manager@example.com --password 'correct horse battery staple'

# Bring the app + Caddy up:
docker compose -f deploy/docker-compose.yml up -d --build
```

Caddy auto-requests a cert via ACME on first request to `PUBLIC_URL`. The app
serves on port 8080 internally; Caddy listens on 80/443.

## Update flow

```bash
git pull
docker compose -f deploy/docker-compose.yml up -d --build
```

The `app` container is recreated; Caddy stays up. SQLite on disk is preserved.

## Dev loop

Two shapes, both cross-platform. The task runner differs by OS — `make` on
Linux/macOS, `./make.ps1` on Windows — but the targets, paths and results are
identical.

### Split runtime (default, ADR 0004)

Mailpit in Docker, Go server on the host.

```bash
docker compose -f deploy/docker-compose.dev.yml up -d
# Mailpit SMTP at 127.0.0.1:1025, UI at http://localhost:8025

make server
```

```powershell
docker compose -f deploy/docker-compose.dev.yml up -d
.\make.ps1 server
```

`make server` sets `DB_PATH`, `SESSION_KEY`, `SMTP_*` and `PUBLIC_URL` for you.
It honours a pre-set `SESSION_KEY` if you want sessions to survive restarts.

### Fully containerised

The app runs in Docker alongside Mailpit — the same command on Windows and
Linux, no Go toolchain needed.

```bash
make docker-up
```

```powershell
.\make.ps1 docker-up
```

App at <http://localhost:8080>, Mailpit at <http://localhost:8025>. The
database is still the host file `./data/ludo.db`, bind-mounted into the
container, so `sqlite3 data/ludo.db ...` and the host-side backup script work
against the live database.

### First manager

```bash
make seed EMAIL=dev@example.com PW='correct horse battery staple' NAME='Dev Manager'
```

```powershell
.\make.ps1 seed -Email dev@example.com -Password 'correct horse battery staple' -Name 'Dev Manager'
```

Or, against the containerised stack:

```bash
make docker-seed EMAIL=dev@example.com PW='correct horse battery staple' NAME='Dev Manager'
```

```powershell
.\make.ps1 docker-seed -Email dev@example.com -Password 'correct horse battery staple' -Name 'Dev Manager'
```

> The server, the seed CLI and the containerised services all read and write
> **one** database: `./data/ludo.db` on the host (`/data/ludo.db` inside the
> container). If you ever seed into a different file, the server will not see
> the user.

## Backups

A nightly snapshot of `./data/ludo.db` is taken by `deploy/scripts/backup.sh`,
configured as a host-side cron entry:

```
0 3 * * * /opt/ludo-tournament-manager/deploy/scripts/backup.sh >> /var/log/ludo-backup.log 2>&1
```

On Windows, `deploy/scripts/backup.ps1` is the equivalent — same snapshot
format, same integrity check, same retention. Schedule it with a Task Scheduler
job running:

```
pwsh -NoProfile -File C:\src\ludo-tournament-manager\deploy\scripts\backup.ps1
```

Each run:

1. Calls `sqlite3 .backup` (safe under concurrent writes).
2. Runs `PRAGMA integrity_check` on the snapshot.
3. Emits an email when the integrity check fails (set `EMAIL_ALERT_TO`).
4. Deletes snapshots older than 30 days.

### Restore

```bash
cp ./backups/ludo-2026-10-07.db ./data/ludo.db
docker compose -f deploy/docker-compose.yml restart app
```

```powershell
Copy-Item .\backups\ludo-2026-10-07.db .\data\ludo.db -Force
docker compose -f deploy/docker-compose.yml restart app
```

Stop the app before restoring if it is running on the host — the restore
replaces the database file underneath a live connection.

### Disaster recovery

On a fresh box:

```bash
git clone … && cd ludo-tournament-manager
cp .env.example .env && $EDITOR .env

# Create a *new* first manager (or skip if you're restoring the old DB
# which has the real user):
docker compose -f deploy/docker-compose.yml run --rm --build seed \
  --email newadmin@example.com --password '…'

# Restore the snapshot ABOVE creating any new users:
cp ./backups/ludo-YYYY-MM-DD.db ./data/ludo.db
docker compose -f deploy/docker-compose.yml up -d --build
```

```powershell
git clone … && cd ludo-tournament-manager
Copy-Item .env.example .env

# Create a *new* first manager (or skip if you're restoring the old DB
# which has the real user):
docker compose -f deploy/docker-compose.yml run --rm --build seed `
  --email newadmin@example.com --password '…'

# Restore the snapshot ABOVE creating any new users:
Copy-Item .\backups\ludo-YYYY-MM-DD.db .\data\ludo.db -Force
docker compose -f deploy/docker-compose.yml up -d --build
```

The seed command errors out if the email already exists — the desired
behaviour during recovery (seed a new admin first, then restore the snapshot
that contains the real players).

## Troubleshooting

| Symptom                                    | Cause / fix                                                                 |
|--------------------------------------------|-----------------------------------------------------------------------------|
| Sign-in submits succeed but cookie ignored | `COOKIE_SECURE=true` while serving over HTTP — flip to `false` for dev.    |
| Email never arrives                       | Check Mailpit UI at :8025 in dev. In prod, verify `SMTP_*` + `SMTP_FROM`.   |
| ACME cert never issued                     | Make sure `PUBLIC_URL` matches the hostname clients use. Caddy can't issue for localhost. |
| 500 on every request                       | `SESSION_KEY` is too short — must be ≥ 32 bytes.                             |
| Audit log page is empty                    | Audit rows are written best-effort. Check stderr logs for `db.Insert(...): …`. |
| `sqlite3: not found` from backup.sh        | `apt install sqlite3` (or distro equivalent).                                 |
| Bracket doesn't refresh                    | WebSocket events may be dropped — check Caddy config doesn't strip `Upgrade`.|
| `go.mod requires go >= 1.26.0` in Docker   | `ARG GO_VERSION` in `deploy/Dockerfile` is older than the `go` directive in `backend/go.mod`. The official golang images pin `GOTOOLCHAIN=local`, so the builder will not upgrade itself. Bump `GO_VERSION`. |
| Seeded user cannot sign in                  | The seed CLI wrote to a different `DB_PATH` than the server reads. Both must point at `./data/ludo.db`. |
