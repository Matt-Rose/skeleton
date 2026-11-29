# CLAUDE.md — the skeleton repo itself

This repo is the **source of truth** for the agent-guidance files that `bootstrap.sh` copies
into new projects. It is a docs/bash repo, **not** a Python project — so it deliberately does
*not* `@import STANDING.md` (those rules are Python-centric and are for the *target* projects,
not for editing the skeleton).

## What's here

| File                   | Role                                                              |
|------------------------|------------------------------------------------------------------|
| `bootstrap.sh`         | Copies the guidance files into a target repo; wires up git.      |
| `test.sh`              | Regression test for the skeleton — run it after any change here. |
| `STANDING.md`          | Shared operational rules, copied verbatim, synced with `--sync`. |
| `DESIGN.md`            | Shared design methodology, copied verbatim, synced with `--sync`.|
| `commands/*.md`        | Shared slash commands (review/replan; phase-plan/run-orders/work-order from tier 2; phase-close at 3), copied to `.claude/commands/`, synced. |
| `agents/*.md`          | Shared subagents (`reviewer`; `executor`, `adjudicator` from tier 2; `phase-reviewer` at 3), copied to `.claude/agents/`, synced. |
| `hooks/*.sh`           | Shared hooks (ruff on edit, check before commit, frozen-file guard), copied to `.claude/hooks/`, synced. |
| `project-settings.json`| Per-project `.claude/settings.json` (allowlist + hook wiring), created once. A new hook must be wired here too. |
| `probe.sh`             | Opt-in live probes of the Claude Code behaviour the above relies on. Not copied. |
| `.claude/commands/sync-project.md` | `/sync-project <path>`: agent-run merge of the shared files into one downstream project. This repo's own; not copied. |
| `CLAUDE.md.template`   | Per-project `CLAUDE.md` starter (has `<…>` placeholders).         |
| `pyproject.toml.template` | Per-project `pyproject.toml`; `<name>`/`<module>` filled by bootstrap. |
| `.gitignore`           | Copied verbatim into new projects.                               |
| `decisions.md.template`| Seeds each project's decision log.                               |
| `LESSONS.md.template`  | Seeds each project's lessons file (worked examples stay out of DESIGN.md). |
| `work-order*.md.template` | Tier 2+: the work-order format (`work-orders/TEMPLATE.md`) and queue overview (`00-INDEX.md`). |
| `phase-brief.md.template` | Tier 3: the phase brief (`phases/TEMPLATE.md`). |
| `scripts/notify_slack.py` | Per-project Slack-webhook notifier, copied once, never synced.|

## Guiding principle

**Provenance and propagation mechanics live only in `README.md` and this file** — never in the
copied docs. A file copied into a real project must read as if it always belonged there; an
agent working downstream should not have to know the project had a skeleton in its past. When
editing `STANDING.md` / `DESIGN.md` / `commands/*.md` / `agents/*.md` / `CLAUDE.md.template`, keep them about
the *target* project, free of "copy this verbatim / keep identical across projects"-style meta.

## Conventions when changing the skeleton

- `STANDING.md`, `DESIGN.md`, `commands/*.md`, and `agents/*.md` are **domain-agnostic** — keep them short and
  domain-neutral (they apply to ML, networking, home automation, anything). After editing any
  of them, downstream projects need re-propagation: `/sync-project <project>` (or
  `bootstrap.sh --sync <project>` when it has no local edits).
- `bootstrap.sh` contract: shared files (`STANDING.md`, `DESIGN.md`, `commands/*.md`,
  `agents/*.md`, `hooks/*`) overwrite on `--sync`; per-project files (`CLAUDE.md`,
  `decisions.md`, `LESSONS.md`, `pyproject.toml`, `.gitignore`, `.claude/settings.json`,
  `scripts/notify_slack.py`) are only ever created, never clobbered. `--sync` refuses,
  writing nothing, when a shared file in the target matches no version ever committed here
  (local edits); `--force` overrides. So **commit a change here before syncing it out**, or
  the next sync can't recognise the copy it wrote.
- **Every file has a minimum tier** in `bootstrap.sh`'s manifests. A new shared file goes in
  `shared_files` with its tier, and a new per-project file gets a `per_project` line; add it
  to `test.sh`'s file lists too. The tier definitions themselves live in `STANDING.md`
  ("Project tiers"), since agents downstream need them. `README.md` has the summary table.
- **Cost guard is a contract.** Every shipped agent bars `Agent` and `Workflow` and pins a
  `model:`, and every agent except `executor` is read-only. No shipped command or agent may
  start a fan-out on its own initiative; `/run-orders` starts one executor at a time. `test.sh`
  enforces the frontmatter. A previous project ran an unguarded multi-agent run that
  burned through a credit allowance in minutes, and that is why this exists.
- `pyproject.toml.template` mirrors the global Python prefs in `~/.claude/CLAUDE.md`. If those
  prefs change, update the template to match.
- This skeleton is public. Nothing copied into a project — `STANDING.md`, `DESIGN.md`,
  `commands/*.md`, `agents/*.md`, `hooks/*`, `project-settings.json`,
  `scripts/notify_slack.py` — may contain secrets, real hostnames/webhook
  URLs, or anything identifying a specific project or person, **including naming another
  project this skeleton borrowed a lesson from.** Keep examples and env-var names generic.
  `test.sh` greps for some of this, but it's not exhaustive — check by eye too.
- After any change here, run `./test.sh` — it must pass before the change is done.
- **Commit and push every self-contained, coherent change** once `./test.sh` passes, with a
  message that explains why: the owner reviews through the history, not diffs. This is the
  same rule as `STANDING.md`'s "Commit and push as you go", which this repo doesn't import.

## Claude Code behaviour the shared files rely on

Verified with `./probe.sh` on 2026-11-28 and 29, Claude Code 2.1.332. Each probe has a negative
control. Re-run after upgrading Claude Code, and update this list if anything changes.

- **`context: fork` + `agent: <name>` works in `.claude/commands/*.md`**, not just in skills.
  The body runs in the named agent with no access to the calling conversation (the control,
  unforked, could see a codeword planted earlier; the forked run couldn't). This is what makes
  `/review-ceremony` and `/replan` independent.
- **`disallowedTools: Agent` removes the Agent tool** from a subagent (the control has it).
  Subagents don't get `Workflow` at all on this version, even unrestricted. Barring it anyway
  is belt-and-braces in case that changes.
- **A forked command runs at the agent's pinned `model:`**, not the session's. With the session
  on haiku and the agent on sonnet, it reported `claude-sonnet-5-5`. (Croesus had learned
  that an Agent-tool fork ignores model overrides; that's a different mechanism.)
- **`model: fable` works in agent frontmatter**: a forked command into a fable-pinned agent
  reported `claude-fable-5-2` (checked by hand on 2026-11-29, not in `probe.sh`).
- **The Agent tool's `model:` override beats an agent's pinned `model:`.** With an agent
  pinned to sonnet, passing `model: haiku` ran it at haiku, and the control with no override
  ran at sonnet. `/run-orders` relies on this to run each order at its Grade.
- **`Monitor` keeps a headless run alive and wakes it on output.** The run stayed up about
  30s and acted on the event. An older CLI (2.1.282) was recorded elsewhere as never waiting
  in print mode, so this behaviour has changed between versions. Re-probe after upgrades.
- **Headless `-p` waits for background commands the main session started** (about 25s for a
  20s job, and it finished). The old "backgrounded work dies when the turn ends" claim in
  `STANDING.md` was wrong and has been rewritten. The docs give a 10-minute default ceiling.
- **Permission rules:** `Bash(cmd *)` matches `cmd` with or without arguments, and the legacy
  `Bash(cmd:*)` still works. But allow rules in a project's `.claude/settings.json` were not
  applied in a folder that had never been trusted. The same rules passed via `--settings`
  were. So the shipped allowlist takes effect once the user has opened the project
  interactively and accepted the trust prompt, not in a headless run on a fresh clone.
  Pitfalls when probing this: `echo` is allowed whatever the rules say (read-only), and
  `touch` hits a separate file-write path check first. The probe uses stub executables.
- **The two PreToolUse hooks block what they should** (probed 2026-11-29). With a failing
  test, `git commit` was refused and no commit landed; with it green, the same commit went
  through. An Edit to a file with a `FROZEN:` line was refused while the same Edit to an
  unmarked file landed. Asked to edit the frozen file *before* the control, haiku stopped
  at the refusal, as the guard's message says, so the probe does the control first. Pitfall:
  `--allowedTools` takes several values and swallows a following prompt; use
  `--allowedTools=A,B`.
- **The project PostToolUse hook fires on Write** and reformats the file (it did so even in
  that untrusted folder, headless). `test.sh` drives the script directly; `probe.sh` checks
  the wiring.

- **`SendMessage` wakes a finished subagent with its context intact** (probed 2026-11-29). A
  worker read a token from a file, deleted the file and finished; messaged afterwards, it
  gave the token back without a tool call, and a new worker couldn't. `/run-orders` answers
  a stopped executor this way. Two things to know. `SendMessage` is a deferred tool in `-p`,
  so the model loads it with ToolSearch first. And the reply is not the tool's result: the
  agent resumes in the background, and its answer arrives as a notification that starts
  another turn. In stream-json that means a second `result` event, so read the last one
  (its `total_cost_usd` is cumulative).
- **Project PreToolUse hooks apply to a subagent's tool calls** (probed 2026-11-29): the
  `FROZEN:` guard refused an Edit made inside a subagent, and the same subagent's Edit of
  an unmarked file landed. So the guards cover what an executor does.
- **A background Bash command a subagent starts is killed when that subagent finishes**, and
  a job detached into its own session survives (probed 2026-11-29). The harness marks the
  background task killed a few tens of milliseconds before the subagent completes, while
  the main session carries on. A detached job (`start_new_session=True`) outlived the
  subagent and, in a separate hand run, the whole CLI. A shell `nohup ... &` inside a
  foreground call also survived, so `STANDING.md`'s sentence is worded for the Bash tool's
  own background mode. This is why "headless `-p` waits for background commands" (above)
  doesn't carry over to subagents: there is nothing left to wait for.
- Pitfalls when probing from inside a Claude Code session: the session exports
  `CLAUDECODE`, `CLAUDE_CODE_*` and friends, which `cc()` now strips; the user's shell
  aliases still reach a probe's Bash tool (an aliased `rm -i` prompts, so use `rm -f`); and
  a run can come back with an empty transcript, which the probes report as INCONCLUSIVE.
  Run that probe again before believing it.

Not probed, taken from the docs: `background: false` is needed so a forked command returns
its result to the caller (forked skills default to background). `/code-review ultra` runs
in the cloud, is billed per review, and has a launch dialog showing the estimate. Claude
can't launch it itself, which is why the ceremonies only ever *recommend* it.
