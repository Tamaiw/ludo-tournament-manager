# 24: Anonymous and token-based access is unreachable behind the RequireUser group

**What to build:** Restructure the route table so that authentication is applied per route rather than to the entire application. As shipped, `RequireUser` is applied to a group that encloses every route except `/`, `/healthz`, `/sign-in` and `/sign-out`, so a signed-out visitor can never reach a tournament page — not even a public one, and not even with a valid spectator token.

**Blocked by:** none. This is a defect in shipped routing, not new work.

**Status:** needs-triage

---

## Root cause

`backend/internal/adapters/inbound/http/router.go` lines 231–303:

```go
// Authenticated routes.
r.Group(func(r chi.Router) {
    r.Use(s.RequireUser)
    r.Use(csrfMiddleware)

    r.Get("/dashboard", ...)
    ...
    r.Route("/tournaments/{id}", func(r chi.Router) {
        r.Get("/", s.tourHandler.ShowTournament)
        ...
    })
    ...
    r.Route("/invites/{token}", func(r chi.Router) { ... })          // line 290
    r.Route("/password-resets/{token}", func(r chi.Router) { ... })  // line 294
    r.Post("/users/{id}/password-reset", ...)                       // line 299
    r.Get("/ws/tournaments/{id}", s.WSSubscribe)                    // line 302
})
```

The group closes at line 303, so **everything** except the four routes registered above it requires a session.

## What this breaks

| Feature | Expected | Actual | Reference |
|---|---|---|---|
| View a `public` tournament | 200 | **401** | `spec.md` line 267; `docs/permissions.md` line 64 (Anonymous column is ✓); `docs/adr/0003-tournament-visibility-tiers.md` |
| View a `private` tournament with a valid spectator token | 200 | **401** | ticket 09; ticket 06 |
| Accept an invitation (invitee has no account yet) | 200 | **401** | ticket 07 |
| Redeem a password reset (user cannot sign in) | 200 | **401** | ticket 19 |
| Subscribe to the WebSocket as a spectator | upgrade | **401** | ticket 16 |

It also makes the three-tier visibility model inert: `public` and `unlisted` differ only in listing behaviour, `private` is unreachable for everyone who is not already signed in, and a spectator token — the feature whose entire purpose is granting read access to a signed-out visitor — cannot be used at all.

## Reproduction

All verified against a running server on 2026-11-04, commit `f5cc62f`.

```bash
# 1. Seed a manager and sign in.
make.ps1 seed -Email dev@example.com -Password devpassword123
make.ps1 server
```

```bash
# 2. Create a tournament and make it public (as the manager).
#    -> POST /tournaments, then POST /tournaments/{id}/visibility with visibility=public
```

```bash
# 3. As an anonymous client:
curl -i http://localhost:8080/tournaments/{id}
#   -> 401 Unauthorized   (expected 200 — the tournament is public)

# 4. Issue a spectator token, set the tournament private, then anonymously:
curl -i "http://localhost:8080/tournaments/{id}?spectator_token=<raw>"
#   -> 401 Unauthorized   (expected 200 — the token is valid)

# 5. Request a password reset, then follow the link in the email while signed out:
curl -i http://localhost:8080/password-resets/{token}
#   -> 401 Unauthorized   (expected 200)

# 6. An invite link:
curl -i http://localhost:8080/invites/{token}
#   -> 401 Unauthorized   (expected 404 for an unknown token — the token is the auth)
```

The public index at `/` does return 200 anonymously, so the failure is specifically that every link it renders leads to a 401.

## Notes

- The `spectator_token` handling in `router.go` lines 338–341 is *inside* the `RequireUser` group, so it is unreachable code — the check can never run for the audience it was written for.
- `RequireTournamentRole` (ticket 06) was never implemented either, so there is no per-tournament role middleware to restructure. Fixing this ticket will most likely involve writing it — see the acceptance criteria.

## Acceptance criteria

- [ ] A signed-out visitor can open a `public` tournament and an `unlisted` one (by URL) and gets 403 for a `private` one.
- [ ] A signed-out visitor with a valid spectator token can open a `private` tournament; a revoked or unknown token gets 403.
- [ ] An invitee with no account can open the invite link, set a password, and land on the dashboard signed in.
- [ ] A locked-out user can open the password-reset link from their email and set a new password.
- [ ] A spectator can open the WebSocket for a tournament they are allowed to see.
- [ ] Role gating is centralised: `RequireTournamentRole.For(RoleManager)` / `For(RolePlayer)` exist as middleware, as ticket 06 specifies, and the ad hoc per-handler role checks are replaced by them.
- [ ] The visibility matrix in `docs/permissions.md` is honoured end to end, and the anonymous column of the permissions matrix is true.
- [ ] Tests at the HTTP handler layer cover the four access paths above: anonymous-on-public, anonymous-on-private, spectator-token-on-private, and invite/password-reset links accessed while signed out.
- [ ] `docs/adr/0003-tournament-visibility-tiers.md` is re-checked against the new behaviour to confirm the three tiers are now distinguishable.
