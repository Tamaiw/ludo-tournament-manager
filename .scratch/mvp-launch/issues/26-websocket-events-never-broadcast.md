# 26: WebSocket events are never broadcast, so the bracket never updates live

**What to build:** Publish an event when a match result is recorded, a match changes status, the bracket is rebuilt, or a tournament's lifecycle changes. As shipped, the realtime infrastructure is fully built and correctly wired — and completely inert: `Broadcaster.Broadcast` is never called from anywhere in the codebase.

**Blocked by:** none. This is a defect in shipped wiring, not new work.

**Status:** ready-for-agent

---

## Root cause

The `Broadcaster` port exists and is satisfied:

```go
// backend/internal/core/ports/realtime.go
type Broadcaster interface {
    Broadcast(ctx context.Context, event Event) error
    Register(tournamentID string, sub Subscription)
}
```

The hub implements it, the event types are defined with `schema_version`, the server upgrades the connection and registers the subscriber, and the tournament show page carries the htmx attributes:

```html
<!-- templates/pages/tournament_show.html -->
<section hx-ext="ws" ws-connect="/ws/tournaments/{{ .Tournament.ID }}" hx-trigger="ws:message from:body">
```

But nothing ever publishes. A grep for every `Broadcast` reference in `backend/`:

```
main.go:49      broadcaster := ws.NewHub()
main.go:71      Broadcaster:     broadcaster,
main.go:85      Broadcaster:        broadcaster,
router.go:30   Broadcaster        ports.Broadcaster
router.go:373  hub, ok := s.cfg.Broadcaster.(interface { ... })
router.go:384  s.cfg.Broadcaster.Register(t.ID.String(), sub)
hub.go:59       func (h *Hub) Broadcast(ctx context.Context, event ports.Event) error {
realtime.go:30  Broadcast(ctx context.Context, event Event) error
services.go:1237 Broadcaster ports.Broadcaster     // StartTournament's field
services.go:1786 Broadcaster     ports.Broadcaster  // BuildParams' field
```

The only calls are construction, wiring and `Register`. `Broadcast` has **zero call sites** — `StartTournament` holds a `Broadcaster` field and never uses it.

The consequence: a spectator's browser opens a WebSocket, receives nothing, and the bracket never updates. Ticket 16's manual smoke test — "open two browser tabs; record a match result in tab 1; tab 2 updates without a refresh" — would fail.

## Reproduction

```bash
make.ps1 server
# Open http://localhost:8080/tournaments/{id} in two tabs, signed in as the manager.
# The WebSocket connects (the devtools Network tab shows a 101 Switching Protocols).
# Record a match result in tab 1.
# -> tab 2 does not update. No WS frame is received.
```

The connection is accepted and held open, so this is not a connection failure — it is a silent no-op, which is why it is easy to miss.

## Notes

- Ticket 16 specifies that the broadcast belongs in the **handler**, not the service: the service returns, the handler fires the broadcast, and the broadcast is wrapped in a panic-recover so a websocket bug cannot 500 the response. `Broadcaster.Broadcast` is safe to call from the handler because `Hub.Broadcast` holds only an `RLock` while sending.
- The four event types are already defined and unused: `EventMatchStatusChanged`, `EventResultRecorded`, `EventBracketRebuilt`, `EventTournamentLifecycleChanged`.
- Ticket 16's other gaps are separate: the hub has no per-client buffered channel, there is no `client.go` with the 30-second ping/pong heartbeat, and there are no tests at any layer. Those are recorded against ticket 16.

## Acceptance criteria

- [ ] `Broadcaster.Broadcast` is called on every state change that the bracket depends on: match marked in progress, result recorded, result corrected, tournament started, force-closed, cancelled.
- [ ] The event carries the right `EventType`, the `TournamentID`, and `SchemaVersion`.
- [ ] The broadcast happens in the handler after the service returns, wrapped in a panic-recover, so a websocket failure cannot turn a successful write into a 500.
- [ ] Two browser tabs on the same tournament show page update without a refresh when a result is recorded in the other.
- [ ] A test at the service or handler layer uses a fake `Broadcaster` that records the events, and asserts the right event type is published for each state change.
- [ ] A test at the integration level opens two real `httptest.Server` clients, registers both with the hub, broadcasts an event, and asserts both receive the JSON message within a timeout.
- [ ] The subscription for a tournament that has just been started is registered against the right tournament id, so a client that connects before the bracket exists still receives later events.
