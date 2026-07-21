#!/usr/bin/env bash
#
# Bootstrap a project with the standard agent-guidance files.
#
#   ./bootstrap.sh <target-dir>          # set up a new project (never clobbers)
#   ./bootstrap.sh --sync <target-dir>   # re-copy the shared files into an existing project
#
# Files:
#   STANDING.md / DESIGN.md / .claude/commands/*.md          shared → --sync overwrites them
#   CLAUDE.md / pyproject.toml / .gitignore / decisions.md /
#     scripts/notify_slack.py                                per-project → only ever created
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
# (src-relative-path:dest-relative-path — the command templates live under commands/ here but
# land under .claude/commands/ in a target repo, so Claude Code picks them up as slash commands.)
shared_files=(
  "STANDING.md:STANDING.md"
  "DESIGN.md:DESIGN.md"
  "commands/work-order.md:.claude/commands/work-order.md"
  "commands/review-ceremony.md:.claude/commands/review-ceremony.md"
  "commands/replan.md:.claude/commands/replan.md"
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
if [[ -e "$dest/CLAUDE.md" ]]; then
  echo "skip (exists): $dest/CLAUDE.md"
else
  cp "$src/CLAUDE.md.template" "$dest/CLAUDE.md"
  echo "wrote: $dest/CLAUDE.md"
fi

if [[ -e "$dest/pyproject.toml" ]]; then
  echo "skip (exists): $dest/pyproject.toml"
else
  sed "s/<name>/$name/g; s/<module>/$module/g" "$src/pyproject.toml.template" > "$dest/pyproject.toml"
  echo "wrote: $dest/pyproject.toml"
fi

if [[ -e "$dest/.gitignore" ]]; then
  echo "skip (exists): $dest/.gitignore"
else
  cp "$src/.gitignore" "$dest/.gitignore"
  echo "wrote: $dest/.gitignore"
fi

if [[ -e "$dest/decisions.md" ]]; then
  echo "skip (exists): $dest/decisions.md"
else
  cp "$src/decisions.md.template" "$dest/decisions.md"
  echo "wrote: $dest/decisions.md"
fi

if [[ -e "$dest/scripts/notify_slack.py" ]]; then
  echo "skip (exists): $dest/scripts/notify_slack.py"
else
  mkdir -p "$dest/scripts"
  cp "$src/scripts/notify_slack.py" "$dest/scripts/notify_slack.py"
  echo "wrote: $dest/scripts/notify_slack.py"
fi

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
