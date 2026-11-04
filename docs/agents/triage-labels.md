# Triage Labels

The skills speak in terms of five canonical triage roles. This file maps those roles to the actual label strings used in this repo's issue tracker.

| Label in mattpocock/skills | Label in our tracker | Meaning                                  |
| -------------------------- | -------------------- | ---------------------------------------- |
| `needs-triage`             | `needs-triage`       | Maintainer needs to evaluate this issue  |
| `needs-info`               | `needs-info`         | Waiting on reporter for more information |
| `ready-for-agent`          | `ready-for-agent`    | Fully specified, ready for an AFK agent  |
| `ready-for-human`          | `ready-for-human`    | Requires human implementation            |
| `wontfix`                  | `wontfix`            | Will not be actioned                     |

When a skill mentions a role (e.g. "apply the AFK-ready triage label"), use the corresponding label string from this table.

Edit the "Label in our tracker" column to match whatever vocabulary you actually use.

## Lifecycle states

The five roles above are triage states: they say whether a ticket is ready to be picked up. They say nothing about whether the work is *done*. These three states cover that, and are recorded on the same `Status:` line:

| Status | Meaning |
|---|---|
| `in-progress` | Claimed and actively being worked on. |
| `partially-done` | The behaviour the ticket describes is shipped and working, but some checklist items are unmet — typically the specified file layout, or the per-service / per-handler test files. The ticket is not `resolved` until the checklist is complete. |
| `resolved` | Every checklist item is ticked. The ticket is closed. |

A ticket is `resolved` when **every** item in its checklist is ticked, not when the feature works. The two are different claims, and a ticket that says `resolved` with unticked boxes is lying about its own state.

When a ticket is swept, append a `## Verification` section recording the date, the commit it was checked against, what was confirmed and what was found missing. That section is what lets the next reader trust the `Status:` without re-deriving it.

## Where defects live

Bug reports are filed as tickets like any other work item — see `docs/agents/issue-tracker.md`. `.scratch/` is the only tracker for this repo; GitHub Issues is not used, and a defect reported elsewhere gets folded into a ticket file rather than left as a parallel copy.

