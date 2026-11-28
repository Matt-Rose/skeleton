# skeleton — standard agent-guidance files for new projects

A drop-in set of `CLAUDE.md`-adjacent docs so every repo gives Claude (and any other agent)
consistent, self-contained guidance — without bloating the always-loaded context.

## The files

| File                     | Copied into a repo as | Lifecycle            | Loaded / role                              |
|--------------------------|-----------------------|----------------------|--------------------------------------------|
| `CLAUDE.md.template`     | `CLAUDE.md`           | **Per-project**      | Auto-loaded every turn                      |
| `STANDING.md`            | `STANDING.md`         | **Shared, verbatim** | Auto-loaded via `@STANDING.md` in CLAUDE.md |
| `DESIGN.md`              | `DESIGN.md`           | **Shared, verbatim** | On demand — read before planning            |
| `commands/*.md`          | `.claude/commands/*.md` | **Shared, verbatim** | Slash commands (`/work-order`, `/review-ceremony`, `/replan`) |
| `agents/*.md`            | `.claude/agents/*.md` | **Shared, verbatim** | Subagents: `reviewer` (the ceremonies fork into it), `adjudicator` (work-order escalations) |
| `hooks/ruff-on-edit.sh`  | `.claude/hooks/ruff-on-edit.sh` | **Shared, verbatim** | PostToolUse hook: ruff-format each edited `.py`, feed lint errors back |
| `project-settings.json`  | `.claude/settings.json` | **Per-project**    | `pixi run` task allowlist + wires the ruff hook |
| `pyproject.toml.template`| `pyproject.toml`      | **Per-project**      | Build/pixi/ruff/pyright/pytest config; `<name>`/`<module>` filled from the dir name |
| `.gitignore`             | `.gitignore`          | **Per-project**      | Python/pixi ignores                         |
| `decisions.md.template`  | `decisions.md`        | **Per-project**      | Seeds the decision log `DESIGN.md` argues for |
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
headless background waits, permission-rule syntax, the hook) against the real CLI, so it
costs a little and is opt-in. Run it after a Claude Code upgrade.

## Cost guard

The review ceremonies run in one read-only `reviewer` subagent, never a fan-out. Both
shipped agents list `Agent` and `Workflow` in `disallowedTools` (so they can't start more
agents) and pin their `model:`. `STANDING.md` tells the main session not to start workflows
or `/code-review max`/`ultra` unless the owner asked in the current task, and to recommend
one with a named scope instead. `test.sh` asserts the frontmatter half of this, so it can't
quietly regress.

## Usage

```bash
# New project (never overwrites existing files):
~/src/skeleton/bootstrap.sh /path/to/new-project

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

Edit `STANDING.md` / `DESIGN.md` / `commands/*.md` here, then push the change into existing
projects:

```bash
~/src/skeleton/bootstrap.sh --sync /path/to/existing-project
```

`--sync` overwrites only the shared docs, commands, agents, and hook; it never touches
`CLAUDE.md`, `decisions.md`, `.claude/settings.json`, or the per-project scripts.

## Gotcha

The per-project starter is named `CLAUDE.md.template`, **not** `CLAUDE.md`, because it is an
*incomplete, placeholdered* document — full of `<…>` blanks meant to be filled in a target
repo. The real `CLAUDE.md` in this directory is a *different* file: it orients an agent working
on the skeleton itself (it does not get copied anywhere). Keeping the two distinct is what lets
this repo have a proper `CLAUDE.md` without the template's blanks leaking in.
