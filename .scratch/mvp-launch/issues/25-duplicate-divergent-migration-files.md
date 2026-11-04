# 25: Two divergent copies of 0001_init.sql, and the one the tickets name is not the one that runs

**What to build:** Collapse the duplicate schema files to a single canonical migration. As shipped, the repository contains two copies of `0001_init.sql` with different content, and the copy that the ticket specs name — `backend/migrations/0001_init.sql` — is **not** the copy the server executes.

**Blocked by:** none.

**Status:** ready-for-agent

---

## The defect

Two files exist:

| Path | Runs? | Lines |
|---|---|---|
| `backend/migrations/0001_init.sql` | **no** | 139 |
| `backend/internal/adapters/outbound/migrations/0001_init.sql` | **yes** | 132 |

The server embeds and applies the second one:

```go
// backend/internal/adapters/outbound/migrations/embed.go
//go:embed *.sql
var fs embed.FS
```

The two have already drifted. The difference:

- `backend/migrations/0001_init.sql` **creates** the `schema_migrations` table and ends with `INSERT INTO schema_migrations(version) VALUES (1);`
- the embedded copy **omits** both, with the comment *"The migration runner owns the schema_migrations table; do not CREATE it here."*

The embedded copy is the correct one — `backend/internal/adapters/outbound/sqlite/open.go` creates `schema_migrations` itself (lines 54–67) and records applied versions in it (lines 87–121). A migration that also created and populated the table would collide with the runner.

## Why it matters

Ticket 01 specifies `backend/migrations/0001_init.sql` as the file that "creates all 11 tables with the columns, FKs, and indexes from the spec". That is the path every future ticket and every future developer will look at and edit. Editing it has **no effect on the schema** — the embedded copy is what runs.

The failure mode is silent: a developer adds a column to `backend/migrations/0001_init.sql`, runs the server, and sees no error and no column. Worse, because the two files drift further over time, a future migration numbered `0002` applied through the runner would be written against a schema that the file the developer was reading does not describe.

A second copy also means two different answers to "what is the schema?", which is exactly the question `docs/domain-model.md` claims to be the source of truth for.

## Reproduction

```bash
$ ls backend/migrations/0001_init.sql backend/internal/adapters/outbound/migrations/0001_init.sql
backend/migrations/0001_init.sql
backend/internal/adapters/outbound/migrations/0001_init.sql

$ diff backend/migrations/0001_init.sql \
       backend/internal/adapters/outbound/migrations/0001_init.sql
# differs by the schema_migrations DDL and the trailing INSERT

$ sqlite3 data/ludo.db ".schema schema_migrations"
# created by the runner (open.go), not by the migration
```

## Acceptance criteria

- [ ] Exactly one `0001_init.sql` exists in the repository.
- [ ] The surviving copy is the one the migration runner reads, and it does not create or populate `schema_migrations` — the runner owns that table.
- [ ] The location is the one the tickets name, or the tickets are updated to name the new location — `backend/migrations/0001_init.sql` is the natural choice, embedded from there via `//go:embed`.
- [ ] `docs/domain-model.md` says which file is the schema source of truth.
- [ ] A fresh database created from the surviving file has the same schema as the current `data/ludo.db` — verified by comparing `sqlite3 .schema` output before and after.
- [ ] The migration runner still creates `schema_migrations` and records applied versions.
- [ ] Ticket 01's checklist item naming the migration file is re-ticked once the location is settled.
