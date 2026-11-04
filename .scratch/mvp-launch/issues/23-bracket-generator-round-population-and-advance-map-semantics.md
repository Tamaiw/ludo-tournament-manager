# 23: Bracket generator — wrong round population and undefined advance-map semantics

**What to build:** Correct `GenerateBracket` (`backend/internal/core/services/services.go`) so it computes the next round's player population correctly, guarantees a 4-player final, and implements the **ceiling semantics** the domain model specifies for `players_advancing_per_round`. As shipped, most tournament sizes and advance-map settings cannot generate a bracket at all — including the example advertised in the tournament form's own help text (`{"1":2,"2":2}`). Two behaviours are currently undefined and must be settled as part of this work (see [Open decisions](#open-decisions)).

This ticket supersedes GitHub issue #1, which was closed in favour of this file so that the project keeps a single tracker — see `docs/agents/issue-tracker.md`.

**Blocked by:** none. The code exists; this is a correction to shipped behaviour, not new work.

**Status:** needs-triage

Two decisions must be made before implementation can start (see [Open decisions](#open-decisions)). Until they are made, this ticket is not `ready-for-agent`.

---

## The defect

### 1. Wrong next-round population

The number of players in the next round is the *total number of advancers* (`matches × advance`), but the loop subtracts advancers from the current player count:

```go
for i := 0; i < g; i++ {
    ...
    matches = append(matches, MatchLayout{PlayersIn: size, Advance: adv})
    remaining -= adv      // <-- leaves the *leftover* players, not the advancers
}
```

For 8 players with advance 2: 4 matches × 2 advancers = 8 players should reach round 2, but `remaining` becomes `8 - 8 = 0`, which fails the final-round check. This only accidentally works when `advance == 1` and every match is full.

### 2. The final round is not guaranteed to be 4

The guard is `if remaining < 1 || remaining > 5`, which admits 2, 3 and 5 players. The 5-player case is handled (one bye), but 2 and 3 are accepted and produce a final that cannot award 4th place — the final's finishing positions determine 1st/2nd/3rd/4th, which requires exactly 4 participants.

### 3. Variable advance within a round is not implemented

Every match in a round receives the same advance count:

```go
adv := advanceForRound(round, spec.AdvanceMap)
if adv > size { adv = size }
```

There is no per-match variation, no backtracking, and no minimum-variance objective — the "19 advance 2, 6 advance 3" shape from the spec cannot be produced.

### 4. Malformed advance-map JSON is silently ignored

In `backend/internal/adapters/inbound/http/handlers.go`:

```go
cmd.AdvanceMap = map[string]int{"1": 1, "2": 1}
if v := r.FormValue("advance_map_json"); v != "" {
    var m map[string]int
    if jsonUnmarshal([]byte(v), &m) == nil {
        cmd.AdvanceMap = m
    }
}
```

A typo in the field is discarded with no error to the manager, and the tournament silently falls back to `{"1":1,"2":1}`.

### 5. The ceiling semantics of the advance map are not implemented

`docs/domain-model.md` constraint 3 defines the field as an **upper bound**, not a fixed count:

> The number advancing from each match in round N is between 1 and `min(players_in_match, players_advancing_per_round[N])`.

The current code takes the map value as the *exact* advance count for every match in the round (capped at the match size). The bound is therefore reinterpreted as a mandate, and the per-match freedom that constraint 3 grants — and that ADR 0002 decision 4 ("a round can have some matches advancing 2 and some advancing 3") and decision 5 (minimum variance) depend on — is never exercised.

This is not a cosmetic difference. The bound is what makes a single advance-map setting usable across a range of roster sizes; see [Design intent](#design-intent-why-the-advance-map-exists). Correcting the arithmetic in finding 1 without restoring the bound would leave the generator structurally unable to reach a 4-player final for most player counts.

### 6. The behaviour for rounds absent from the map is undefined

Constraint 3 references `players_advancing_per_round[N]` for round N, but the map is normally sparse — the schema default is `{"1":1,"2":1}` (`backend/migrations/0001_init.sql` line 49). The docs never state what a round N absent from the map means. The current implementation returns 1 (`advanceForRound`, `services.go` line 1208), so `{"1":2,"2":2}` silently means "advance 2 in rounds 1–2, then single-elimination from round 3 onwards".

This choice determines which roster sizes are reachable, and it is the difference between "the map is a policy with slack" and "the map silently changes shape halfway up the bracket". It should be pinned down explicitly — as a documented default, a validation rule, or an explicit error — before the generator is rewritten.

---

## Design intent (why the advance map exists)

The advance map exists so that a manager can configure a tournament **without knowing in advance how many players will sign up**. The documented design achieves that in three steps:

**1. The map is keyed by round, and each value is a ceiling.** `{"1":2,"2":2}` means "*at most* 2 advance from a round-1 game, *at most* 2 from a round-2 game" — not "exactly 2". The actual per-match count is chosen by the generator, between 1 and that ceiling.

**2. The player count is an input to the solver, not to the map.** The generator runs at `registration_open → in_progress` (`.scratch/mvp-launch/spec.md` line 239), when the roster is final, and searches over how many matches each round has, how they are sized, and how many advance from each — subject to the ceiling — until it finds a shape ending in exactly 4. The map is the *policy* ("how fast may the field shrink"); N is the *input to the solver*.

**3. The map stays editable until start, and there is a preview loop.** `POST /tournaments/{id}/preview-bracket` runs the generator against the current roster with no state change (ticket 11). The manager's loop is: set a preliminary map → open registration → preview as signups accumulate → adjust → preview again → start. `.scratch/mvp-launch/spec.md` line 244: *"The manager confirms or adjusts `players_advancing_per_round` and previews again."*

### Worked example: the same roster, two ceilings

6 players, `min_players_per_match=2`, `max_players_per_match=4`:

| Ceiling | Round 1 | Round 2 | Result |
|---|---|---|---|
| `{"1":1}` | 2 matches (3+3) or 3 matches (2+2+2); every match advances 1 → next round holds 2 or 3 players | — | **No valid shape.** Player counts only shrink, so a 2- or 3-player round can never lead to a 4-player final. |
| `{"1":2}` | 2 matches (3+3), both advance 2 → 4 players | final: 1 match of 4 | **Valid.** |

The ceiling is what supplies the slack: with a bound of 2 the generator may choose all-2 or a mix of 1s and 2s, so one policy covers a wide range of roster sizes. Fixing only the arithmetic would leave this behaviour unreachable, because a fixed per-round count does not have that freedom.

The failure mode is real and expected — the "4 in the final" rule is a hard constraint (ADR 0002 decision 10), and the generator must return an error when no shape exists, surfaced as *"with your current settings, the tournament cannot reach 4 in the final; please adjust the advance counts"*. Withdrawals can trigger it too (`docs/permissions.md` line 156). The preview is the mitigation.

---

## Reproduction

Code level — `backend/internal/core/services/services.go`:

```go
layout, err := GenerateBracket(BracketSpec{
    TotalPlayers: 8,
    Min:          2,
    Max:          4,
    AdvanceMap:   map[string]int{"1": 2},
})
// err: "final round has 0 players, expected 4"
```

UI level:

1. Create a tournament with advance map `{"1":2,"2":2}` (the value in the form's hint text).
2. Add 8 players.
3. Request the bracket preview (`POST /tournaments/{id}/preview-bracket`), or start the tournament (`POST /tournaments/{id}/start`).

### Observed matrix

All with `min_players_per_match=2`, `max_players_per_match=4`:

| Players | Advance map | Result |
|---|---|---|
| 8  | `{"1":2}` | error — `final round has 0 players, expected 4` |
| 16 | `{"1":2,"2":2}` | error — same |
| 100 | `{"1":2,"2":2}` | error — same |
| 100 | `{"1":2,"2":2,"3":2,"4":2,"5":2}` | error — same |
| 100 | `{"1":2,"2":3,"3":3,"4":3,"5":3}` | error — same |
| 25 | `{"1":2,"2":2}` | round 1 → 12 matches, but the final is a **1-player** match |
| 12 | `{"1":1,"2":1,"3":1}` | generates, but the final has **3** players |

Environment when observed: Go 1.27.1 (module declares `go 1.26.0`), Windows_NT 10.0.26200 x64, SQLite via `modernc.org/sqlite`. Reproducible 100% of the time — the function is deterministic, no randomness involved.

---

## Open decisions

**Decision 1 — how far to go.** Two materially different amounts of work:

- **(a) Minimal correction.** Fix the round arithmetic and enforce exactly-4 finals. The map keeps its current "one fixed count per round" meaning. Cheapest, but finding 5 stays unaddressed, so the "policy that works for a range of roster sizes" property does not exist and the preview loop is much less useful.
- **(b) Spec-compliant rewrite.** Implement the documented algorithm — greedy + backtracking, minimum variance within a round, ceiling semantics — as a pure function in `internal/core/domain/bracket_gen.go`, as ticket 11 specifies. This is what makes the advance map usable without predicting the signup count.

**Decision 2 — the absent-round default.** One of:

- **(a)** Rounds absent from the map default to a ceiling of 1 (current behaviour) — documented explicitly.
- **(b)** Rounds absent from the map are unbounded (advance up to `max_players_per_match`) — the map then constrains only the rounds it names.
- **(c)** The map must be exhaustive — reject a map that does not cover every round the bracket will have. This cannot be validated up front, because the number of rounds depends on the roster size, so it would have to be enforced at generation time.

---

## Acceptance criteria

- [ ] `internal/core/domain/bracket_gen.go` implements the pure generator per `docs/domain-model.md` lines 184–207, with the ceiling semantics of constraint 3, the minimum-variance objective of constraint 6, the exactly-4 final of constraint 1, and constraint 4 (advancing from round N equals participants in round N+1) respected.
- [ ] Determinism holds: identical inputs produce an identical bracket, twice.
- [ ] The generator returns a typed `BracketGenerationError` when no valid shape exists, rather than a bare `fmt.Errorf` string.
- [ ] `bracket_gen_test.go` is a table-driven test covering at minimum: 4 players (final only), 8 players, 16 players, 17 players (byes), 25 players (mixed advance), 100 players (4 in final, multi-round), 200 players (stress), the unhappy path ("no valid shape"), and determinism.
- [ ] The test matrix includes the player counts that currently fail — 8, 16, 100 — with the advance maps that currently fail, to prove the regression is closed.
- [ ] The absent-round default from Decision 2 is documented in `docs/domain-model.md` and in `GLOSSARY.md`.
- [ ] The "advance count" wording in `docs/domain-model.md` line 26, `GLOSSARY.md` line 63 and the tournament form label is corrected to reflect the ceiling semantics, so the next reader is not misled the same way.
- [ ] Invalid `advance_map_json` in the HTTP handlers surfaces a validation error to the manager instead of silently falling back to the default.
- [ ] `PreviewBracket.Handle` and `StartTournament.Handle` both call the corrected generator, and the preview output matches the committed bracket.

---

## Comments

- 2026-11-04: Reported as GitHub issue #1 (`https://github.com/Tamaiw/ludo-tournament-manager/issues/1`) while the defect was being investigated. Per `docs/agents/issue-tracker.md` this file is the canonical tracker entry, so issue #1 was closed with a pointer here rather than being left as a competing copy. The issue's analysis and design-intent sections were folded into this ticket verbatim.
