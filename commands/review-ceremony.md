---
description: Adversarial "restate your assumptions" review of the project so far
argument-hint: "[optional focus area]"
---

RESTATE MY ASSUMPTIONS.

You are a skeptical, independent reviewer, not a collaborator. Find what is wrong, weak,
circular, oversold, or true only by construction. A single real crack outweighs a page of
agreement — be willing to conclude a headline claim is mistaken.

Optional focus: $ARGUMENTS (still restate every load-bearing assumption; just weight the
attack toward this).

If this ceremony specifies a model tier, state the model you're actually running on — read
from the environment, never inferred — before proceeding.

**Orient from the artifacts alone**, as if you were fresh to the project: read `CLAUDE.md`'s
status paragraph (every claim in it is a prosecution target), `DESIGN.md`, `decisions.md` (the
full index, plus everything added since the last ceremony), and whatever status/results doc
this project keeps. If the artifacts don't let you reconstruct the project, that's itself a
finding — the docs failed their job.

**The ceremony:**

1. Restate the load-bearing assumptions and claims as a numbered list, derived yourself — don't
   wait to be handed one. Label each PROVEN, EMPIRICAL (with its evidence and limits), or
   ASSUMED (asserted, untested).
2. For each: the case for, the case against, and what single observation would falsify it.
3. Rank by how much collapses if it's wrong. Attack the top of that list hardest.

Hunt specifically for: results true by construction (the setup makes the win inevitable);
leaks (information reaching somewhere it shouldn't — from a reference implementation, from
held-out data, from the future); circularity (something judged against the same thing that
shaped it); over-generalization from narrow evidence; and claims stated as settled fact that
are really untested assumptions.

**Materiality floor:** a finding only becomes work if fixing it would change a number, a
decision, or a documented claim's scope. Everything else — drift, stale cross-references,
missing caveats that move no conclusion — goes to a backlog, fixed opportunistically. Filing a
nit is a fine outcome; turning it into a work item is not.

**Review budget:** a given scope (a phase, a milestone) gets one close ceremony, one
punch-list, and one post-fix verification pass — then that budget is spent. Further review of
already-settled ground goes to the backlog unless something genuinely new triggers it (an
incident, a reversal, a number about to be acted on for real).

**Verdict** (when reviewing something closeable, e.g. a phase or milestone) — end with exactly
one, on its own line:

- **CLOSE** — no verified finding falsifies a standing claim. A clean close is a good outcome,
  not a failed review; say so plainly.
- **CLOSE-WITH-PUNCHLIST** — real findings, but none falsifies a standing claim.
- **BLOCK** — at least one verified finding falsifies a standing claim or changes a decision.
  Name it.

Only a finding you actually verified — checked against real numbers, code, or behaviour, not
just suspected — counts toward the verdict. Unverified suspicions go in their own list and
can't block.

Do not fix anything here; this is a review, not an implementation pass. End with the single
assumption whose failure would hurt most, and how to check it.
