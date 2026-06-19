# skeleton — standard agent-guidance files for new projects

A drop-in set of `CLAUDE.md`-adjacent docs so every repo gives Claude (and any other agent)
consistent, self-contained guidance — without bloating the always-loaded context.

## The files

| File                | Copied into a repo as | Lifecycle            | Loaded                                   |
|---------------------|-----------------------|----------------------|------------------------------------------|
| `CLAUDE.md.template`| `CLAUDE.md`           | **Per-project**      | Auto-loaded every turn                   |
| `STANDING.md`       | `STANDING.md`         | **Shared, verbatim** | Auto-loaded via `@STANDING.md` in CLAUDE.md |
| `DESIGN.md`         | `DESIGN.md`           | **Shared, verbatim** | On demand — read before planning         |

The split mirrors how the harness loads context: only `CLAUDE.md` is auto-injected, so it
holds the **project-specific** orientation and imports the **shared** standing rules with an
`@STANDING.md` line. `DESIGN.md` (longer, methodological) is *referenced* but not imported, so
it stays out of routine-edit context and is pulled in only at planning time.

Keeping the shared rules in their own files (rather than inlined into each `CLAUDE.md`) is what
lets you update them once and re-propagate — see `--sync` below.

## Usage

```bash
# New project (never overwrites existing files):
/Users/mat/src/skeleton/bootstrap.sh /path/to/new-project

# Then fill the <…> placeholders in the new CLAUDE.md.
```

`bootstrap.sh` also seeds an empty `decisions.md` (the decision log that `DESIGN.md` argues
for) so the "record the why and the dead ends" habit is wired in from the start.

## Updating the shared guidance

Edit `STANDING.md` / `DESIGN.md` here, then push the change into existing projects:

```bash
/Users/mat/src/skeleton/bootstrap.sh --sync /path/to/existing-project
```

`--sync` overwrites only the two shared files; it never touches `CLAUDE.md` or `decisions.md`.

## Gotcha

The template is named `CLAUDE.md.template`, **not** `CLAUDE.md`, on purpose: a real `CLAUDE.md`
here would be auto-loaded as a *parent-directory* `CLAUDE.md` for every project nested below,
silently polluting all of them. It only becomes a `CLAUDE.md` once `bootstrap.sh` copies it
into a target repo.
