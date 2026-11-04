# Issue tracker: Local Markdown

Issues and specs for this repo live as markdown files in `.scratch/`.

**This is the only tracker for the repo.** Feature work, bug reports and
implementation tickets all live here — do not open GitHub Issues. GitHub Issues
is enabled on the repository but has never been used; it is not part of this
project's workflow, and a parallel tracker splits the context that an agent
needs to pick the work up.

`.scratch/` is committed, so a ticket here is just as publicly visible as a
GitHub issue would be — there is no visibility to be gained by filing one.

If a defect is reported somewhere else (a GitHub issue, a chat message, a
code-review comment), fold the analysis into a ticket file here and close the
original with a pointer to it. One canonical entry, no competing copies.

## Conventions

- One feature per directory: `.scratch/<feature-slug>/`
- The spec is `.scratch/<feature-slug>/spec.md`
- Implementation issues are one file per ticket at `.scratch/<feature-slug>/issues/<NN>-<slug>.md`, numbered from `01`, never a single combined tickets file
- Triage state is recorded as a `Status:` line near the top of each issue file (see `triage-labels.md` for the role strings)
- Comments and conversation history append to the bottom of the file under a `## Comments` heading

## When a skill says "publish to the issue tracker"

Create a new file under `.scratch/<feature-slug>/` (creating the directory if needed).

## When a skill says "fetch the relevant ticket"

Read the file at the referenced path. The user will normally pass the path or the issue number directly.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a file with one **child** file per ticket.

- **Map**: `.scratch/<effort>/map.md` (the Notes / Decisions-so-far / Fog body).
- **Child ticket**: `.scratch/<effort>/issues/NN-<slug>.md`, numbered from `01`, with the question in the body. A `Type:` line records the ticket type (`research`/`prototype`/`grilling`/`task`); a `Status:` line records `claimed`/`resolved`.
- **Blocking**: a `Blocked by: NN, NN` line near the top. A ticket is unblocked when every file it lists is `resolved`.
- **Frontier**: scan `.scratch/<effort>/issues/` for files that are open, unblocked, and unclaimed; first by number wins.
- **Claim**: set `Status: claimed` and save before any work.
- **Resolve**: append the answer under an `## Answer` heading, set `Status: resolved`, then append a context pointer (gist + link) to the map's Decisions-so-far in `map.md`.

## Existing wayfinder map

The completed wayfinder map for the initial build of this project lives outside `.scratch/` at `.wayfinder/tickets/` and `WAYFINDER.md`. That is a **historical artifact** from before the tracker convention was set up; it is read-only. New efforts use the `.scratch/<effort>/` convention above.
