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
| `CLAUDE.md.template`   | Per-project `CLAUDE.md` starter (has `<…>` placeholders).         |
| `pyproject.toml.template` | Per-project `pyproject.toml`; `<name>`/`<module>` filled by bootstrap. |
| `.gitignore`           | Copied verbatim into new projects.                               |
| `decisions.md.template`| Seeds each project's decision log.                               |

## Guiding principle

**Provenance and propagation mechanics live only in `README.md` and this file** — never in the
copied docs. A file copied into a real project must read as if it always belonged there; an
agent working downstream should not have to know the project had a skeleton in its past. When
editing `STANDING.md` / `DESIGN.md` / `CLAUDE.md.template`, keep them about the *target*
project, free of "copy this verbatim / keep identical across projects"-style meta.

## Conventions when changing the skeleton

- `STANDING.md` and `DESIGN.md` are **domain-agnostic** — keep them short and domain-neutral
  (they apply to ML, networking, home automation, anything). After editing either, downstream
  projects need re-propagation: `bootstrap.sh --sync <project>`.
- `bootstrap.sh` contract: shared files (`STANDING.md`, `DESIGN.md`) overwrite on `--sync`;
  per-project files (`CLAUDE.md`, `decisions.md`, `pyproject.toml`, `.gitignore`) are only ever
  created, never clobbered.
- `pyproject.toml.template` mirrors the global Python prefs in `~/.claude/CLAUDE.md`. If those
  prefs change, update the template to match.
- After any change here, run `./test.sh` — it must pass before the change is done.
