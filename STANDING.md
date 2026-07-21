# Standing instructions (loaded every interaction)

Rules that govern **every change** here. Project-specific orientation (status, layout,
constraints) lives in `CLAUDE.md`; design methodology lives in `DESIGN.md` — **read that
before planning new work.**

## Environment & tooling

- **Python**, with **pixi** for environments and dependencies — not bare `pip`. Conda-forge
  packages → `[dependencies]`; PyPI-only → `[pypi-dependencies]`. Define named tasks:
  `test`, `lint`, `typecheck`, and `check` (runs all three, prints `PASS` — the one command a
  cold session or CI needs instead of running each separately).
- **One `pyproject.toml`** for everything (package metadata + pixi env + tool config) wherever
  the tooling allows. One source of truth.
- **ruff** (lint + format), **pytest**, and a strict type checker.

## Quality bar — binary, before any change is "done"

- Lint, types, and tests all pass clean. Nothing lands red.
- No blanket `# noqa` / `# type: ignore` unless a third-party library genuinely lacks stubs.
  A suppression is a visible, rare, deliberate decision.
- **Docs are part of "done."** Update `CLAUDE.md` (status *and* reasoning) in the *same* change
  as the code. If a change makes a doc statement false, fix or delete it — never leave it stale.
  A future reader should not have to reconstruct the "why" from a diff.

## Tests are a design tool — in this priority order

1. **Architecture forcer.** If something is hard to test — needs monkey-patching, or reaching
   into internal state — that is a *design smell, not a testing problem.* Refactor toward
   separation of concerns and dependency injection; don't fight the harness.
2. **Documentation.** A well-named test is the executable spec for a unit's contract — the
   first place to learn what something is supposed to do.
3. **Verification.** Third, because getting 1 and 2 right mostly delivers it.

Keep fast unit tests (no external state) separate from slower integration tests.

## Reproducibility

- Where there is randomness, make behaviour a pure function of an explicit seed, so two runs
  can actually be compared. (The *why*, and the subtler traps, are in `DESIGN.md`.)

## Judgment calls: escalate vs. stop

When a design question comes up mid-task that the current instructions didn't settle: if it's
a bounded, in-scope call, make it and note the deviation — or, for a genuinely hard one,
delegate that single question to a fresh subagent and adopt its answer or record a reasoned
override. Only stop and ask when the goal or scope itself is in doubt; that's a different kind
of question, and guessing at it is worse than asking.

## Long-running / background work

In a headless/non-interactive session, your process ends when your turn ends — anything
backgrounded (a shell job, a scheduled wakeup) dies with it, silently, with no completion
notification. Don't treat "end the turn and wait for the background task" as a strategy. If
work will genuinely outlive a turn: launch it detached from your own process group, give it a
durable way to report its exit (a status file you can read later, not something you `wait()`
on), and have any resumed or relaunched session check for a still-running or already-finished
job before starting a new one. To monitor it, prefer a single blocking wait with a timeout over
a sleep-and-poll loop — a poll loop's cost (and the context it burns) grows with how long you
wait; a blocking wait's doesn't.

## State that survives a stray character

Don't let a hand-edited, human-read document double as parsed machine state — a table that's
part narrative and part database breaks silently (one wrong character corrupts a row and
nothing tells you). If more than one thing needs to read a piece of state, store it as one
small, schema-checked file per item, and generate any human-readable view from that — never
the other way round.

## Know your own tier

If a task specifies which model should run it, state the model you're actually running on —
read from the environment, never inferred — before proceeding. A silently downgraded (or
upgraded) session is a process bug, not a detail; surface a mismatch immediately rather than
continuing on the wrong model.
