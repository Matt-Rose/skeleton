# skeleton — standard agent-guidance files for new projects

A drop-in set of `CLAUDE.md`-adjacent docs so every repo gives Claude (and any other agent)
consistent, self-contained guidance — without bloating the always-loaded context.

## The files

| File                     | Copied into a repo as | Lifecycle            | Loaded / role                              |
|--------------------------|-----------------------|----------------------|--------------------------------------------|
| `CLAUDE.md.template`     | `CLAUDE.md`           | **Per-project**      | Auto-loaded every turn                      |
| `STANDING.md`            | `STANDING.md`         | **Shared, verbatim** | Auto-loaded via `@STANDING.md` in CLAUDE.md |
| `DESIGN.md`              | `DESIGN.md`           | **Shared, verbatim** | On demand — read before planning            |
| `commands/*.md`          | `.claude/commands/*.md` | **Shared, verbatim** | Slash commands (`/review-ceremony`, `/replan`; from tier 2, `/phase-plan`, `/run-orders`, `/work-order`; at tier 3, `/phase-close`) |
| `agents/*.md`            | `.claude/agents/*.md` | **Shared, verbatim** | Subagents: `reviewer` (the ceremonies fork into it); from tier 2, `executor` (runs one work order) and `adjudicator` (escalations); at tier 3, `phase-reviewer` |
| `hooks/ruff-on-edit.sh`  | `.claude/hooks/ruff-on-edit.sh` | **Shared, verbatim** | PostToolUse hook: ruff-format each edited `.py`, feed lint errors back |
| `hooks/check-before-commit.sh` | `.claude/hooks/…` | **Shared, verbatim** | PreToolUse hook: `pixi run check` before any `git commit`; red blocks it |
| `hooks/frozen-guard.sh`  | `.claude/hooks/…`     | **Shared, verbatim** | PreToolUse hook: the edit tools refuse files with a `FROZEN:` line near the top |
| `project-settings.json`  | `.claude/settings.json` | **Per-project**    | `pixi run` task allowlist + wires the three hooks |
| `pyproject.toml.template`| `pyproject.toml`      | **Per-project**      | Build/pixi/ruff/pyright/pytest config; `<name>`/`<module>` filled from the dir name |
| `.gitignore`             | `.gitignore`          | **Per-project**      | Python/pixi ignores                         |
| `decisions.md.template`  | `decisions.md`        | **Per-project**      | Seeds the decision log `DESIGN.md` argues for |
| `LESSONS.md.template`    | `LESSONS.md`          | **Per-project**      | The project's own worked lessons, so `DESIGN.md` can stay general and synced |
| `work-order.md.template`, `work-orders-index.md.template` | `work-orders/TEMPLATE.md`, `work-orders/00-INDEX.md` | **Per-project** (tier 2+) | The order format the planner greps, and the queue's overview |
| `phase-brief.md.template` | `phases/TEMPLATE.md` | **Per-project** (tier 3) | The brief that is the whole handoff from the vision session to a phase planner |
| `scripts/notify_slack.py`| `scripts/notify_slack.py` | **Per-project**  | Standalone Slack-webhook notifier, for long-running jobs |

The split mirrors how the harness loads context: only `CLAUDE.md` is auto-injected, so it
holds the **project-specific** orientation and imports the **shared** standing rules with an
`@STANDING.md` line. `DESIGN.md` (longer, methodological) is *referenced* but not imported, so
it stays out of routine-edit context and is pulled in only at planning time.

Keeping the shared rules in their own files (rather than inlined into each `CLAUDE.md`) is what
lets you update them once and re-propagate — see `--sync` below.

**The copied files carry no skeleton provenance.** All the "where this came from / keep it in
sync" mechanics live here in `README.md` (and in this repo's own `CLAUDE.md`), never in the
files that land in a project — an agent working downstream shouldn't have to know the project
had a skeleton in its past.

`CLAUDE.md` (this repo's own) orients an agent *maintaining the skeleton*; `test.sh` is its
regression test — run it after any change here. `probe.sh` is different: it checks the
*Claude Code* behaviour the shared files rely on (forked commands, agent tool restrictions,
headless background waits, permission-rule syntax, the hooks firing and blocking, messaging a
finished subagent, hooks and background jobs inside subagents) against the real CLI, so it
costs a little and is opt-in. Run it after a Claude Code upgrade.

## Cost guard

The review ceremonies run in one read-only `reviewer` subagent, never a fan-out. Every
shipped agent lists `Agent` and `Workflow` in `disallowedTools` (so it can't start more
agents) and pins its `model:`; all but the `executor` are read-only too. At tier 2 and 3,
`/run-orders` starts one executor at a time, at the order's Grade, which is the tier's plan
rather than a fan-out; `STANDING.md`'s cost rule says so explicitly. `STANDING.md` tells the main session not to start workflows
or `/code-review max`/`ultra` unless the owner asked in the current task, and to recommend
one with a named scope instead. `test.sh` asserts the frontmatter half of this, so it can't
quietly regress.

## Project tiers

Every project declares a tier, which decides how much machinery it gets. The definitions
live in `STANDING.md` ("Project tiers"), so agents downstream read them; in short:

| Tier | Shape | Gets, on top of the tier below |
|------|-------|--------------------------------|
| 1 | One agent does it all; a cold review now and then | `STANDING`/`DESIGN`/`LESSONS`/`decisions`, `/review-ceremony`, `/replan`, `reviewer`, hooks |
| 2 | A long-arc planner hands work orders to fresh executor subagents | `/phase-plan`, `/run-orders`, `/work-order`, `executor`, `adjudicator`, `work-orders/` |
| 3 | A vision session designs phases; each phase runs as a tier-2 project | `phases/` briefs, `/phase-close`, `phase-reviewer` (Fable) |

The tier is recorded as a `Project tier: N` line in the project's `CLAUDE.md`, which is
where agents look for it and where `--sync` reads it back. `bootstrap.sh` asks for it on a
terminal, takes `--tier N`, and refuses when it has neither, so an agent running it has to
ask the owner rather than guess. It also refuses a `--tier` that contradicts the
`CLAUDE.md` line: changing tier is the owner's edit. `/replan` ends with a tier check, so an
agent can recommend a change when the work outgrows its tier or turns out simpler.

## Usage

```bash
# New project (never overwrites existing files); asks for the tier if you don't pass one:
~/src/skeleton/bootstrap.sh --tier 2 /path/to/new-project

# Then fill the <…> placeholders in the new CLAUDE.md (and any left in pyproject.toml).
```

Besides the docs, `bootstrap.sh` writes a `pyproject.toml` (with the project name derived from
the target directory), a `.gitignore`, and `scripts/notify_slack.py` (a standalone Slack
notifier — set `SLACK_WEBHOOK_URL` to use it, unset it's an inert no-op); it seeds an empty
`decisions.md` (the decision log that `DESIGN.md` argues for); and — for a fresh directory —
runs `git init`, makes an initial commit, and sets `origin` to
`git@github.com:<account>/<project>.git`. The `<account>` is read from *this* skeleton's own
`origin`, so it follows whoever owns the skeleton rather than a hardcoded name.

It then creates that repo on GitHub as a **private** repo with `gh` and pushes `main`, so the
project's agents (which commit and push every change, per `STANDING.md`) have a working
upstream from the first commit. Its fallbacks are deliberately conservative:

- **A repo of that name already exists:** it wires the remote but pushes nothing, so it can't
  write into the wrong repo.
- **`gh` missing or not logged in, or `--no-github` given:** upstream tracking is preset
  (no network needed) and the closing message says what to run.

`test.sh` covers all of these against a stub `gh` and local bare repos, so it never touches
GitHub.

## Updating the shared guidance

Edit `STANDING.md` / `DESIGN.md` / `commands/*.md` / `agents/*.md` / `hooks/*` here, then push
the change into existing projects:

```bash
~/src/skeleton/bootstrap.sh --sync /path/to/existing-project
```

`--sync` overwrites only the shared docs, commands, agents, and hooks for the project's tier
(read from its `CLAUDE.md`; pass `--tier N` for a project that predates tiers). It never
overwrites a per-project file. It does create the per-project guidance files a project is
missing (`decisions.md`, `LESSONS.md`, `.claude/settings.json`, and the tier's templates),
but leaves `CLAUDE.md`, `pyproject.toml` and the rest to the owner. When a project's own
`settings.json` doesn't wire a shipped hook, it says so, because that merge has to be done
by hand.

**It refuses to overwrite local edits.** Before writing anything, it compares each shared
file in the project with every version of that file this skeleton has ever committed. A file
that matches one is an old shipped copy and is safe to replace. A file that matches none has
local edits, and then `--sync` lists them and writes nothing at all. `--force` overrides
that.

For a project with local edits, run **`/sync-project <path>`** in a session here. That command
lives in this repo's own `.claude/commands/` and is never copied. It has an agent do the
merge the way you'd merge a pull request: classify each local change (project knowledge to
move into `LESSONS.md`/`CLAUDE.md`/`decisions.md`, an improvement worth bringing back here,
superseded, or a deliberate override to record in `CLAUDE.md`), move things, sync, merge
the hook wiring, check, commit, push, and report.

## Gotcha

The per-project starter is named `CLAUDE.md.template`, **not** `CLAUDE.md`, because it is an
*incomplete, placeholdered* document — full of `<…>` blanks meant to be filled in a target
repo. The real `CLAUDE.md` in this directory is a *different* file: it orients an agent working
on the skeleton itself (it does not get copied anywhere). Keeping the two distinct is what lets
this repo have a proper `CLAUDE.md` without the template's blanks leaking in.
