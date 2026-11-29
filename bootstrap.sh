#!/usr/bin/env bash
#
# Bootstrap a project with the standard agent-guidance files.
#
#   ./bootstrap.sh [--tier N] <target-dir>              # set up a new project (never clobbers)
#   ./bootstrap.sh [--tier N] --no-github <target-dir>  # ...without creating the GitHub repo
#   ./bootstrap.sh [--tier N] --sync <target-dir>       # refresh an existing project's shared files
#   ./bootstrap.sh --sync --force <target-dir>          # ...overwriting local edits too
#
# --sync refuses, writing nothing, if any shared file in the target has local edits: content
# that matches no version of that file this skeleton has ever committed. Those need merging
# by hand (or the skeleton's /sync-project command, which does that merge with an agent).
#
# The tier (1, 2 or 3; see STANDING.md "Project tiers") decides which files a project gets.
# It comes from --tier, else the target's CLAUDE.md "Project tier: N" line, else a prompt on
# the terminal. With no terminal to ask on, bootstrap refuses rather than guess.
#
# Files (each needs a minimum tier; see the manifests below):
#   shared       STANDING.md, DESIGN.md, .claude/{commands,agents,hooks}/*   --sync overwrites
#   per-project  CLAUDE.md, pyproject.toml, decisions.md, ...                only ever created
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

usage="usage: bootstrap.sh [--tier 1|2|3] [--sync [--force] | --no-github] <target-dir>"
sync=false
force=false
github=true
tier_arg=""
while [[ "${1:-}" == --* ]]; do
  case "$1" in
    --sync)      sync=true ;;
    --no-github) github=false ;;
    --force)     force=true ;;
    --tier)      tier_arg="${2:-}"; shift ;;
    --tier=*)    tier_arg="${1#--tier=}" ;;
    *)           echo "$usage" >&2; exit 2 ;;
  esac
  shift
done
dest="${1:?$usage}"

valid_tier() { [[ "$1" == 1 || "$1" == 2 || "$1" == 3 ]]; }
if [[ -n "$tier_arg" ]] && ! valid_tier "$tier_arg"; then
  echo "bootstrap.sh: --tier must be 1, 2 or 3 (got '$tier_arg')" >&2; exit 2
fi

# --- Resolve the tier: --tier, else the CLAUDE.md line, else ask. -------------------------
tier_in_claude=""
if [[ -f "$dest/CLAUDE.md" ]]; then
  lines="$(sed -nE 's/^Project tier: ([123])([^0-9].*)?$/\1/p' "$dest/CLAUDE.md" | sort -u)"
  if [[ "$(grep -c . <<<"$lines" || true)" -gt 1 ]]; then
    echo "bootstrap.sh: $dest/CLAUDE.md has conflicting 'Project tier:' lines; fix it first" >&2
    exit 2
  fi
  tier_in_claude="$lines"
fi
if [[ -n "$tier_arg" && -n "$tier_in_claude" && "$tier_arg" != "$tier_in_claude" ]]; then
  echo "bootstrap.sh: --tier $tier_arg, but $dest/CLAUDE.md says 'Project tier: $tier_in_claude'." >&2
  echo "  Changing tier is the owner's call: edit that line first if it's really changing." >&2
  exit 2
fi
tier="${tier_arg:-$tier_in_claude}"
if [[ -z "$tier" ]]; then
  if [[ -t 0 ]]; then
    cat >&2 <<'EOF'
Which tier is this project? (STANDING.md "Project tiers" has the detail)
  1  one agent does it all: one long session, a cold review now and then
  2  a long-arc planner hands work orders to fresh executor subagents, with regular reviews
  3  a vision session designs phases, and each phase runs like a tier-2 project
EOF
    read -r -p "Tier [1-3]: " tier
    valid_tier "$tier" || { echo "bootstrap.sh: tier must be 1, 2 or 3" >&2; exit 2; }
  else
    echo "bootstrap.sh: no --tier given, no 'Project tier:' line in $dest/CLAUDE.md, and no" >&2
    echo "  terminal to ask on. Ask the project's owner which tier it is (1, 2 or 3; see" >&2
    echo "  STANDING.md 'Project tiers') and re-run with --tier N." >&2
    exit 2
  fi
fi

mkdir -p "$dest"
name="$(basename "$dest")"   # project name (hyphenated) and...
module="${name//-/_}"        # ...the importable package under src/

# --- Shared files: overwrite on --sync, create-if-absent otherwise. ----------------------
# min-tier:src-path:dest-path. commands/, agents/ and hooks/ live at the top level here but
# land under .claude/ in a target repo, where Claude Code picks them up.
shared_files=(
  "1:STANDING.md:STANDING.md"
  "1:DESIGN.md:DESIGN.md"
  "1:commands/review-ceremony.md:.claude/commands/review-ceremony.md"
  "1:commands/replan.md:.claude/commands/replan.md"
  "1:agents/reviewer.md:.claude/agents/reviewer.md"
  "1:hooks/ruff-on-edit.sh:.claude/hooks/ruff-on-edit.sh"
  "1:hooks/check-before-commit.sh:.claude/hooks/check-before-commit.sh"
  "1:hooks/frozen-guard.sh:.claude/hooks/frozen-guard.sh"
  "2:commands/work-order.md:.claude/commands/work-order.md"
  "2:commands/phase-plan.md:.claude/commands/phase-plan.md"
  "2:commands/run-orders.md:.claude/commands/run-orders.md"
  "2:agents/executor.md:.claude/agents/executor.md"
  "2:agents/adjudicator.md:.claude/agents/adjudicator.md"
  "3:commands/phase-close.md:.claude/commands/phase-close.md"
  "3:agents/phase-reviewer.md:.claude/agents/phase-reviewer.md"
)

# Every blob this skeleton has ever committed at <src-path>, following renames. A target file
# matching one of these is an old shipped copy, so overwriting it loses nothing.
shipped_blobs() {
  git -C "$src" log --all --no-abbrev --format= --raw --follow -- "$1" 2>/dev/null \
    | awk '/^:/ { print $3; print $4 }'
}
has_local_edits() {  # <src-path> <dest-path>
  cmp -s "$src/$1" "$dest/$2" && return 1
  shipped_blobs "$1" | grep -qx "$(git hash-object "$dest/$2")" && return 1
  return 0
}

if $sync; then
  conflicts=()
  for entry in "${shared_files[@]}"; do
    min="${entry%%:*}"; rest="${entry#*:}"; s="${rest%%:*}"; f="${rest#*:}"
    [[ "$min" -le "$tier" && -e "$dest/$f" ]] || continue
    has_local_edits "$s" "$f" && conflicts+=("$f")
  done
  if [[ "${#conflicts[@]}" -gt 0 ]]; then
    if $force; then
      for f in "${conflicts[@]}"; do echo "overwriting local edits (--force): $dest/$f"; done
    else
      for f in "${conflicts[@]}"; do
        echo "local edits: $dest/$f (matches no version this skeleton ever shipped)" >&2
      done
      echo "Refusing to sync: nothing was written. Move what those edits hold somewhere" >&2
      echo "project-owned first (LESSONS.md, CLAUDE.md, decisions.md), or re-run with --force." >&2
      exit 1
    fi
  fi
fi

for entry in "${shared_files[@]}"; do
  min="${entry%%:*}"; rest="${entry#*:}"
  s="${rest%%:*}"; f="${rest#*:}"
  if [[ "$min" -gt "$tier" ]]; then
    [[ -e "$dest/$f" ]] && echo "not part of tier $tier, left as is: $dest/$f"
    continue
  fi
  mkdir -p "$(dirname "$dest/$f")"
  if [[ -e "$dest/$f" && "$sync" == false ]]; then
    echo "skip (exists): $dest/$f"
  elif [[ -e "$dest/$f" ]] && cmp -s "$src/$s" "$dest/$f"; then
    echo "unchanged: $dest/$f"
  else
    [[ -e "$dest/$f" ]] && verb=updated || verb=wrote
    cp "$src/$s" "$dest/$f"
    echo "$verb: $dest/$f"
  fi
done

# --- Per-project files: only ever create, never clobber. ---------------------------------
# A file marked "sync" is also created by --sync when it's missing (guidance files an older
# project may predate); the rest (CLAUDE.md, pyproject.toml, ...) are left to the owner.
per_project() {  # <min-tier> <sync|nosync> <dest-relative-path> <command writing it to stdout>
  local min="$1" on_sync="$2" f="$3"; shift 3
  [[ "$min" -gt "$tier" ]] && return 0
  [[ "$sync" == true && "$on_sync" != sync ]] && return 0
  if [[ -e "$dest/$f" ]]; then
    "$sync" || echo "skip (exists): $dest/$f"
  else
    mkdir -p "$(dirname "$dest/$f")"
    "$@" >"$dest/$f"
    echo "wrote: $dest/$f"
  fi
}
per_project 1 nosync CLAUDE.md               sed "s/<tier>/$tier/g" "$src/CLAUDE.md.template"
per_project 1 nosync pyproject.toml          sed "s/<name>/$name/g; s/<module>/$module/g" "$src/pyproject.toml.template"
per_project 1 nosync .gitignore              cat "$src/.gitignore"
per_project 1 sync   decisions.md            cat "$src/decisions.md.template"
per_project 1 sync   LESSONS.md              cat "$src/LESSONS.md.template"
per_project 1 sync   .claude/settings.json   cat "$src/project-settings.json"
per_project 1 nosync scripts/notify_slack.py cat "$src/scripts/notify_slack.py"
per_project 2 sync   work-orders/00-INDEX.md cat "$src/work-orders-index.md.template"
per_project 2 sync   work-orders/TEMPLATE.md cat "$src/work-order.md.template"
per_project 3 sync   phases/TEMPLATE.md      cat "$src/phase-brief.md.template"

if $sync; then
  # settings.json is per-project, so a newer hook can't be wired in for you. Say so.
  for h in "$src"/hooks/*; do
    rel=".claude/hooks/$(basename "$h")"
    if [[ -e "$dest/$rel" ]] && ! grep -q "$rel" "$dest/.claude/settings.json"; then
      echo "note: $dest/.claude/settings.json doesn't wire $rel; merge it in by hand"
    fi
  done
  if [[ -z "$tier_in_claude" ]]; then
    echo "note: add the line 'Project tier: $tier' to $dest/CLAUDE.md"
  fi
  echo "Synced tier-$tier shared files into $dest"
  exit 0
fi

# --- Git: init + initial commit + origin (+ private GitHub repo), unless already a repo. --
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
echo "Done (tier $tier). Next:"
echo "  1. fill the <…> placeholders in $dest/CLAUDE.md"
echo "  2. $next_step"
