#!/usr/bin/env bash
#
# Bootstrap a project with the standard agent-guidance files.
#
#   ./bootstrap.sh <target-dir>              # set up a new project (never clobbers)
#   ./bootstrap.sh --no-github <target-dir>  # ...without creating the GitHub repo
#   ./bootstrap.sh --sync <target-dir>       # re-copy the shared files into an existing project
#
# Files:
#   STANDING.md / DESIGN.md / .claude/{commands,agents,hooks}/*   shared → --sync overwrites them
#   CLAUDE.md / pyproject.toml / .gitignore / decisions.md /
#     .claude/settings.json / scripts/notify_slack.py           per-project → only ever created
#
# For a fresh dir it also runs git init, makes an initial commit, sets origin to
# git@github.com:<account>/<dir>.git (account read from this skeleton's own origin), and —
# if `gh` is installed and logged in — creates that repo on GitHub as a *private* repo and
# pushes to it, so the project's agents have a working upstream from the first commit.
# An existing GitHub repo of that name is never pushed to; without gh it just presets the
# upstream and tells you to create the repo.
#
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage="usage: bootstrap.sh [--sync | --no-github] <target-dir>"
sync=false
github=true
while [[ "${1:-}" == --* ]]; do
  case "$1" in
    --sync)      sync=true ;;
    --no-github) github=false ;;
    *)           echo "$usage" >&2; exit 2 ;;
  esac
  shift
done
dest="${1:?$usage}"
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

# Git: init + initial commit + origin remote (+ private GitHub repo) — unless it's already a repo.
next_step="push when ready: git -C $dest push"
if git -C "$dest" rev-parse --git-dir >/dev/null 2>&1; then
  echo "skip (already a git repo): $dest"
  next_step="(existing repo: remotes untouched)"
else
  # Derive the GitHub account from THIS skeleton's origin — not a hardcoded username.
  account="$(git -C "$src" config --get remote.origin.url 2>/dev/null \
            | sed -E 's#.*github\.com[:/]([^/]+)/.*#\1#')" || account=""
  git -C "$dest" init -q -b main
  git -C "$dest" add -A
  git -C "$dest" commit -q -m "Initial commit from skeleton"
  if [[ -z "$account" ]]; then
    echo "git: init + commit; no origin (couldn't derive a GitHub account)"
    next_step="add a remote, then push"
  else
    repo="$account/$name"
    git -C "$dest" remote add origin "git@github.com:$repo.git"
    preset_upstream() {  # so the first push needs no -u, without contacting the remote
      git -C "$dest" config branch.main.remote origin
      git -C "$dest" config branch.main.merge refs/heads/main
    }
    if ! $github; then
      preset_upstream
      echo "git: init + commit, origin → $repo (GitHub repo not created: --no-github)"
      next_step="create $repo on GitHub, then: git -C $dest push"
    elif ! command -v gh >/dev/null 2>&1 || ! gh auth status >/dev/null 2>&1; then
      preset_upstream
      echo "git: init + commit, origin → $repo (gh missing or not logged in: repo not created)"
      next_step="gh auth login, then: gh repo create $repo --private && git -C $dest push"
    elif gh repo view "$repo" >/dev/null 2>&1; then
      preset_upstream
      echo "git: init + commit, origin → $repo — that GitHub repo ALREADY EXISTS, so nothing was pushed"
      next_step="check $repo is the one you meant, then: git -C $dest push"
    elif gh repo create "$repo" --private >/dev/null && git -C "$dest" push -q -u origin main; then
      echo "git: init + commit, created private GitHub repo $repo and pushed main"
      next_step="nothing — it's pushed and tracking origin/main"
    else
      preset_upstream
      echo "git: init + commit, origin → $repo — creating or pushing to the GitHub repo FAILED"
      next_step="check gh repo view $repo, then: git -C $dest push"
    fi
  fi
fi

echo
echo "Done. Next:"
echo "  1. fill the <…> placeholders in $dest/CLAUDE.md"
echo "  2. $next_step"
