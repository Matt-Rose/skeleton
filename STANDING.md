# Standing instructions (loaded every interaction)

Cross-project rules that govern **every change**. Kept short on purpose — this sits in context
all the time. Copy this file verbatim into each repo; keep it identical across projects so the
guidance is consistent. Project-specific orientation (status, layout, constraints) lives in
`CLAUDE.md`; design methodology lives in `DESIGN.md` — **read that before planning new work.**

> Wiring: add a line `@STANDING.md` to the repo's `CLAUDE.md` so this is always in context.

## Environment & tooling

- **Python**, with **pixi** for environments and dependencies — not bare `pip`. Conda-forge
  packages → `[dependencies]`; PyPI-only → `[pypi-dependencies]`. Define named tasks:
  `test`, `lint`, `typecheck`.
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
