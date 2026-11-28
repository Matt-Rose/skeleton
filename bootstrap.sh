#!/usr/bin/env bash
#
# Bootstrap a project with the standard agent-guidance files.
#
#   ./bootstrap.sh <target-dir>          # set up a new project (never clobbers)
#   ./bootstrap.sh --sync <target-dir>   # re-copy the shared files into an existing project
#
# Files:
#   STANDING.md / DESIGN.md / .claude/{commands,agents,hooks}/*   shared → --sync overwrites them
#   CLAUDE.md / pyproject.toml / .gitignore / decisions.md /
#     .claude/settings.json / scripts/notify_slack.py           per-project → only ever created
#
# For a fresh dir it also runs git init, makes an initial commit, and sets origin to
# git@github.com:<account>/<dir>.git (account read from this skeleton's own origin).
#
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

sync=false
if [[ "${1:-}" == "--sync" ]]; then sync=true; shift; fi
dest="${1:?usage: bootstrap.sh [--sync] <target-dir>}"
mkdir -p "$dest"

name="$(basename "$dest")"   # project name (hyphenated) and...
module="${name//-/_}"        # ...the importable package under src/

# Shared files: overwrite on --sync, create-if-absent otherwise.
# (src-relative-path:dest-relative-path — commands/, agents/ and hooks/ live at the top level
# here but land under .claude/ in a target repo, where Claude Code picks them up.)
shared_files=(
  "STANDING.md:STANDING.md"
  "DESIGN.md:DESIGN.md"
  "commands/work-order.md:.claude/commands/work-order.md"
  "commands/review-ceremony.md:.claude/commands/review-ceremony.md"
  "commands/replan.md:.claude/commands/replan.md"
  "agents/reviewer.md:.claude/agents/reviewer.md"
  "agents/adjudicator.md:.claude/agents/adjudicator.md"
  "hooks/ruff-on-edit.sh:.claude/hooks/ruff-on-edit.sh"
)
for pair in "${shared_files[@]}"; do
  s="${pair%%:*}"
  f="${pair##*:}"
  mkdir -p "$(dirname "$dest/$f")"
  if [[ -e "$dest/$f" && "$sync" == false ]]; then
    echo "skip (exists): $dest/$f"
  else
    cp "$src/$s" "$dest/$f"
    echo "wrote: $dest/$f"
  fi
done

if $sync; then
  echo "Synced shared files into $dest"
  exit 0
fi

# Per-project files: only ever create, never clobber.
create_once() {  # <dest-relative-path> <command that writes the file to stdout>
  local f="$1"; shift
  if [[ -e "$dest/$f" ]]; then
    echo "skip (exists): $dest/$f"
  else
    mkdir -p "$(dirname "$dest/$f")"
    "$@" >"$dest/$f"
    echo "wrote: $dest/$f"
  fi
}
create_once CLAUDE.md               cat "$src/CLAUDE.md.template"
create_once pyproject.toml          sed "s/<name>/$name/g; s/<module>/$module/g" "$src/pyproject.toml.template"
create_once .gitignore              cat "$src/.gitignore"
create_once decisions.md            cat "$src/decisions.md.template"
create_once .claude/settings.json   cat "$src/project-settings.json"
create_once scripts/notify_slack.py cat "$src/scripts/notify_slack.py"

# Git: init + initial commit + origin remote — unless it's already a repo.
if git -C "$dest" rev-parse --git-dir >/dev/null 2>&1; then
  echo "skip (already a git repo): $dest"
else
  # Derive the GitHub account from THIS skeleton's origin — not a hardcoded username.
  account="$(git -C "$src" remote get-url origin 2>/dev/null \
            | sed -E 's#.*github\.com[:/]([^/]+)/.*#\1#')" || account=""
  git -C "$dest" init -q -b main
  if [[ -n "$account" ]]; then
    git -C "$dest" remote add origin "git@github.com:$account/$name.git"
    # Preset upstream tracking so the first push needs no -u, without contacting the remote.
    git -C "$dest" config branch.main.remote origin
    git -C "$dest" config branch.main.merge refs/heads/main
  fi
  git -C "$dest" add -A
  git -C "$dest" commit -q -m "Initial commit from skeleton"
  echo "git: init, commit, origin → git@github.com:${account:-?}/$name.git (upstream preset)"
fi

echo
echo "Done. Next:"
echo "  1. fill the <…> placeholders in $dest/CLAUDE.md"
echo "  2. create the repo as ${account:-<account>}/$name on GitHub, then just: git -C $dest push"
