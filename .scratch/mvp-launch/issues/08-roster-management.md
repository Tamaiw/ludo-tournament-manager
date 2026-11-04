# 08: Roster management (manager add-by-user, self-register, withdraw)

**What to build:** A tournament's roster is the list of registered players. Three ways to fill it: (1) **manager adds an existing user by id** via `POST /tournaments/{id}/roster/add` (works in `invite_only` mode, requires `draft` or `registration_open` status, below `max_players`); (2) **authenticated user self-registers** via `GET /tournaments/{id}/register` + `POST /tournaments/{id}/register` (works only in `self_register` mode, `registration_open` status, below `max_players`); (3) **platform invite auto-adds** when the invitee accepts (T07 wires the email; this ticket wires the auto-add: `accept_invite` checks if there's a pending invite with the same email for any tournament in `invite_only` mode that has the accepting user in `tournament_player`... actually re-reading: the spec says "send a platform invite that auto-adds the new user to the roster when accepted" — so `invite_user` should also take a tournament ID and add a pending-roster marker; on accept, the user is added to the roster). **Withdrawal** via `POST /tournaments/{id}/roster/{playerID}/withdraw` — a player can withdraw themselves; a manager can withdraw any player. **Manager remove** via `POST /tournaments/{id}/roster/remove` — same as withdrawal but only by the manager. The roster page at `GET /tournaments/{id}/roster` shows the current list, with manager-only actions. All state changes write audit log rows. The downstream-lock rule does not apply pre-bracket (the bracket doesn't exist yet).

**Blocked by:** 06 (Tournament settings, visibility, registration mode, show page), 07 (Platform invite, invite-accept, password set)

**Status:** partially-done

- [x] `internal/core/services/register_player.go` with `Handle(ctx, RegisterPlayerCmd)`: validates the tournament's `registration_mode=self_register` and `status=registration_open` and below cap; inserts into `tournament_player`; writes audit log (`player_added` or `player_registered` — pick one and add to the audit enum).
- [x] `internal/core/services/add_player_by_user.go` with `Handle(ctx, AddPlayerByUserCmd)`: manager-only; validates the tournament's `registration_mode=invite_only`; inserts into `tournament_player`; writes audit log.
- [x] `internal/core/services/invite_user.go` (extended from T07): also takes an optional `tournamentID`; if provided, marks the invite as a roster-pending invite for that tournament; on `accept_invite`, the new user is auto-added to the roster.
- [x] `internal/core/services/withdraw_player.go` with `Handle(ctx, WithdrawPlayerCmd)`: validates the actor is the player themselves or a manager; validates `status IN (draft, registration_open)`; deletes from `tournament_player`; writes audit log (`player_withdrew` or `player_removed`).
- [x] `internal/core/ports/repository.go` adds `TournamentPlayerRepository` methods (`Add`, `Remove`, `ListByTournament`, `IsRegistered`, `IsManager`)
- [x] `internal/adapters/outbound/sqlite/tournament_player_repo.go` implements the above
- [x] `internal/adapters/inbound/http/handlers/player.go` has `RosterPage`, `AddPlayerSubmit`, `SelfRegisterPage`, `SelfRegisterSubmit`, `WithdrawSubmit`
- [x] `internal/adapters/inbound/http/templates/pages/{tournament_roster,tournament_register}.html` render the forms and list
- [ ] `internal/adapters/inbound/http/server.go` registers the new routes with appropriate middleware (`RequireTournamentRole.For(RoleManager)` for manager add/remove; `RequireUser` + visibility check for self-register; `RequireTournamentRole.For(RoleManager OR RolePlayer)` for withdraw — the middleware is extended to support OR-of-roles)
- [ ] Tests at the service layer: each service test covers happy path + each rejection condition (wrong mode, wrong status, at-cap, double-registration, not-allowed-to-withdraw). Audit log assertions on every state change.
- [ ] Tests at the HTTP handler layer: `GET /tournaments/{id}/roster` shows the list; `POST /roster/add` as manager adds; `POST /roster/remove` as non-manager returns 403; `POST /register` in `invite_only` mode returns 403; `POST /register` in `self_register` mode below cap succeeds
- [ ] Manual smoke test: as manager, add a known user; as that user, sign in, self-register in a different `self_register` tournament; as the first manager, withdraw a player pre-bracket; verify audit log entries

## Verification

*Swept 2026-11-04 against `f5cc62f` on `feat/mvp-launch`.*

Registration, manager-added players, withdrawal, the repository, the handlers and both templates are in place. `InviteUserCmd` carries an optional `TournamentID`, so the roster-pending invite path is wired. The route-registration item is not met as written: the ticket asks for `RequireTournamentRole.For(RoleManager OR RolePlayer)`, and that middleware does not exist — the same gap as ticket 06. Neither test item exists.
