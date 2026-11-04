# 02: Seed CLI and first-manager bootstrap

**What to build:** A `cmd/seed/main.go` CLI that takes `--email` and `--password` (with `.env` fallback), Argon2id-hashes the password, and creates a `users` row plus a `tournament_manager` row placeholder (none yet — first user has no tournaments). The binary is re-runnable: if the email already exists, it returns a clear error and exits non-zero. Running `docker compose -f deploy/docker-compose.yml run --rm --build seed --email manager@example.com --password ...` against an empty database creates the first user and exits 0. The user can then sign in via the (not-yet-built) sign-in form to verify the row was written correctly.

**Blocked by:** 01 (Project skeleton, Go module, composition root, migrations runner, first migration)

**Status:** partially-done

- [x] `cmd/seed/main.go` accepts `--email` and `--password` flags, with `.env` fallback for the SMTP/DB path settings
- [x] Calls into a `core/services/create_user.go` (or similar) service that hashes via the `PasswordHasher` port (Argon2id adapter from T01) and writes a `users` row
- [x] Rejects duplicate emails with a clear error message and non-zero exit code
- [ ] Opens the DB through the same composition root as `cmd/server` (no duplicated wiring)
- [x] `deploy/docker-compose.yml` declares a `seed` service that uses the same image and bind-mount as `app`, sharing the `data/` volume
- [x] `docs/deploy.md` documents the first-run flow: clone → env → seed → up
- [x] A test in `internal/core/services/create_user_test.go` asserts: happy path creates a user with a valid PHC hash; duplicate email returns `ErrUserExists`; empty email / weak password returns a validation error
- [x] Manual smoke test: `docker compose run --rm seed --email test@example.com --password 'correct horse battery staple'` creates a user; signing in (via the not-yet-built form, or via a test SQL query) confirms the row exists

## Verification

*Swept 2026-11-04 against `f5cc62f` on `feat/mvp-launch`.*

The seed CLI works end to end: it accepts the flags, hashes through the Argon2id adapter, rejects duplicate emails with a clear message and a non-zero exit, and the compose `seed` service shares the image and the bind-mount with `app`. Verified by running it against a live database. The three `create_user` assertions exist in `internal/core/services/services_test.go` rather than a dedicated `create_user_test.go`. The one unmet item is the shared composition root: `cmd/seed/main.go` opens the database and loads migrations itself rather than reusing `cmd/server`'s wiring.
