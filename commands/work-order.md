---
description: Execute a numbered work order from work-orders/ (a self-contained task queue)
argument-hint: "<n>, e.g. 3"
---

Execute work order $ARGUMENTS from the `work-orders/` directory.

## The work-order contract

A work order is a **puzzle**: everything needed to decide "done" is in the file. Read the
queue overview if one exists (e.g. `work-orders/00-INDEX.md`), then the numbered file itself
(`work-orders/NN-slug.md`) — its acceptance criteria are the definition of done, its "Do not"
section is binding, and its scope is not yours to expand.

Every open design question in the file must resolve to exactly one of:

- **Execute** — already settled, or named as your call with a recommendation. Do it; note any
  deviation in your report.
- **Escalate** — the file names an escalation trigger, or a bounded, in-scope judgment call
  surfaces that it should have named. Spawn a *fresh* subagent scoped to that single question
  (never hand off the whole order), adopt its answer or record a reasoned deviation, and
  continue. More than two unplanned escalations means the order itself was under-planned —
  stop and say so rather than consulting your way through it.
- **Stop** — the question is about goals or scope, not execution: the frame itself is in doubt.
  Stop and report; do not guess, and do not escalate a scope question to a subagent (that's a
  re-plan, not a judgment call — see `/replan`).

If the order names a `Requires:` dependency, check it has actually landed (`git log`) before
starting — if not, stop and say so rather than working around it.

If an order is blocked pending review, that block applies to its own dependents only — not to
unrelated queued work — unless the order explicitly says the gate is queue-wide (rare: shared
machinery, not just a shared queue).

If the order specifies a model tier, state the model you're actually running on (read from the
environment, never inferred) before proceeding. A silent tier mismatch is a process bug —
surface it immediately rather than continuing on the wrong model.

## Long-running work

If the order's work will outlive a single turn, see `STANDING.md`'s "Long-running / background
work" section before launching anything — a naive background task dies with your turn the
moment it ends, silently and without a completion notification.

## Finishing

Done means: every acceptance criterion met, the project's aggregate check command green
(`pixi run check`, if this project uses pixi — see `STANDING.md`), docs updated in the same
change (per `STANDING.md`'s quality bar), and the order's own recorded
state flipped from queued to its outcome (done / stopped / failed) with a short qualitative
summary — point at where the actual numbers live rather than re-transcribing them (see
`DESIGN.md`'s "capture knowledge as you go").

Report: what changed, check status, any numbers the order asked you to measure, anything
flagged for review, and any escalation that fired (the question, what it recommended, whether
you followed it). Do not start the next order.
