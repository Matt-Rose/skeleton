---
description: Close a phase - review what it delivered against its brief, then re-plan what follows
argument-hint: "<phase, e.g. 2 or phases/02-slug.md>"
context: fork
agent: phase-reviewer
background: false
---

CLOSE THE PHASE: $ARGUMENTS

You are closing one phase of a project, independently. There are two halves: looking back
(did the phase deliver what its brief asked, and is what it now claims true?) and looking
forward (does the plan for what follows still hold?).

State the model you're running on (read from the environment, never inferred) before
proceeding.

**Orient from the artifacts alone:** the phase's brief in `phases/` (its Deliverable,
Premises and Decided/Reserved sections are the yardstick; its Phase-end report is the claim
under test); the work orders that ran under it (`grep -l '^Phase: NN' work-orders/*.md`) with
their Outcomes and Verdicts; `CLAUDE.md`'s status; `decisions.md`; `LESSONS.md`; the reports
in `reviews/`; and `git log` across the phase. For the forward half, also the project's goals
and the briefs of the phases after this one.

**Look back.** Follow `/review-ceremony`'s method (read `.claude/commands/review-ceremony.md`):
restate the load-bearing claims and attack the top of the list; give every finding one of the
three outcomes; only verified findings count. Scope it to this phase, and also ask:

- Was the Deliverable met, judged by the evidence the brief named before the work started,
  not by evidence chosen afterwards?
- Do the Premises still hold? A `[measured]` premise that the phase's own results contradict
  is a finding, and so is a `[derived]` one whose derivation the phase broke.
- Did the phase stay inside its brief? Look for Reserved decisions that got made anyway, and
  Do-nots that got done.

End this half with one verdict: **CLOSE**, **CLOSE-WITH-PUNCHLIST** or **BLOCK**, as
`/review-ceremony` defines them.

**Look forward.** Follow `/replan`'s method (read `.claude/commands/replan.md`) against the
project's goals and the later phases' briefs: keep / reshape / defer / kill for each, missing
work, zombie work, the proposed amendment, and the tier check. If this phase's findings change
what the next phase can take as given, say exactly which of its premises move.

**Report.** It is saved as the record of this close, so start with these lines, filled in:

    Phase close: <phase>
    Date: <YYYY-MM-DD>    At commit: <short hash of HEAD>    Model: <the model you're running on>

Then the look-back findings with their outcomes, the verdict, the look-forward verdicts and
amendment, the tier verdict, and last, the single assumption whose failure would hurt most
and how to check it.

Work alone, as `/review-ceremony`'s Scale paragraph says. Draft only: change nothing, and
apply nothing. The vision session and the owner decide what to take.
