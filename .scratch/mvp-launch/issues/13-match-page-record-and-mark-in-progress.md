# 13: Match page, mark in-progress, record result (player + manager paths)

**What to build:** A match page at `GET /matches/{id}` shows the match's participants (with names, slots, current advancing positions if any), the parent match(es), the next match, the match status, and the available actions. A player who is a participant in the match (or the manager) can mark it `in_progress` via `POST /matches/{id}/start`. The same actor can record the result via `POST /matches/{id}/record` (form: per-slot `advancing_position` select boxes; 1-indexed; validation: positions within a match are unique, positions 1..N are required where N is the match's advance count, the rest are optional). Recording a result transitions the match to `completed`, advances the winners to the next match (creating the `match_participant` row in the downstream match with the correct slot), and if this was the final match, transitions the tournament to `completed` (T15 covers force-close separately). The `ready` transition happens automatically (computed from upstream matches) — no separate endpoint. The audit log gets one `match_result_recorded` row with `before` and `after` snapshots. The bracket fragment re-fetches on WS message in T16; for now, the show page renders the bracket on every load.

**Blocked by:** 12 (Start tournament)

**Status:** partially-done

- [ ] `internal/core/domain/match.go` has the `Match`, `MatchParticipant`, `MatchStatus`, `Slot` enum value types, and pure logic: `AdvanceParticipants(participants, advanceCount int) (advancers, eliminated)`, `ValidateAdvancingPositions(positions []int, advanceCount int) error`
- [x] `internal/core/services/mark_match_in_progress.go` with `Handle(ctx, MarkMatchInProgressCmd)`: status check (`ready` only), authorization (manager OR participant), update, audit log
- [x] `internal/core/services/record_match_result.go` with `Handle(ctx, RecordMatchResultCmd) (Match, error)`: status check (`in_progress` only), authorization (manager OR participant), validate positions, transition to `completed`, advance winners to the next match (insert or update `match_participant` rows with the correct `slot`), if final match, transition tournament to `completed` (calls a helper or a `tournament_service` method), audit log
- [ ] `internal/core/services/compute_match_readiness.go` (or a method on the domain): given a match, returns whether all upstream matches are `completed` — used by the read path to compute the `ready` status (the column is `pending / in_progress / completed`; `ready` is derived)
- [x] `internal/core/ports/repository.go` adds `MatchRepository.FindWithParticipants`, `Update`, `GetByTournament` (the full bracket)
- [x] `internal/adapters/outbound/sqlite/match_repo.go` and `match_participant_repo.go` implement the above (the "advance" step is two writes: update the source match + insert/update the downstream participant, in a transaction)
- [x] `internal/adapters/inbound/http/handlers/match.go` has `MatchPage`, `MarkInProgressSubmit`, `RecordResultSubmit`
- [ ] `internal/adapters/inbound/http/templates/pages/match_show.html` and `match_record.html` render the form with one `advancing_position` select per slot
- [x] `internal/adapters/inbound/http/templates/fragments/bracket.html` renders the full bracket (CSS-Grid; rounds as columns; matches as cards with slots and status)
- [x] `internal/adapters/inbound/http/server.go` registers the routes; the show page at `/tournaments/{id}` now embeds the bracket fragment
- [ ] Tests at the service layer: each service test covers happy path + each rejection (wrong status, wrong actor, invalid positions, advancing beyond the configured count). The advance-to-next-match logic is tested with a small bracket (8 players, 3 rounds) — round 1 result advances 4 players to round 2; round 2 result advances 2 players to round 3 (final); round 3 result transitions the tournament to `completed`.
- [ ] Tests at the HTTP handler layer: `GET /matches/{id}` renders the match page; `POST /matches/{id}/start` transitions to `in_progress`; `POST /matches/{id}/record` with valid positions transitions to `completed`; with invalid positions re-renders the form with errors; as a non-participant non-manager returns 403
- [ ] Manual smoke test: with an 8-player tournament in progress, view a round-1 match, mark it in-progress, record the result (1, 2, 3, 4), see the match flip to `completed` and the next match's participants appear; continue through to the final

## Verification

*Swept 2026-11-04 against `f5cc62f` on `feat/mvp-launch`.*

The match page, the in-progress transition, result recording with position validation, the downstream participant write, the bracket fragment and the routes are all in place. `GetDownstreamChain` is implemented with a `WITH RECURSIVE` CTE. Two items are not met: the pure `AdvanceParticipants` and `ValidateAdvancingPositions` helpers do not exist at the domain level — the logic is inlined in the service — and there is no `match_record.html`, the recording form being rendered from `match_show.html`. Neither test item exists.
