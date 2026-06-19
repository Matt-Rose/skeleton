#!/usr/bin/env bash
#
# Bootstrap a project with the standard agent-guidance files.
#
#   ./bootstrap.sh <target-dir>          # set up a new project (never clobbers)
#   ./bootstrap.sh --sync <target-dir>   # re-copy the shared files into an existing project
#
# Files:
#   STANDING.md / DESIGN.md   shared, kept verbatim across projects → --sync overwrites them
#   CLAUDE.md / decisions.md  per-project → only ever created, never overwritten
#
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

sync=false
if [[ "${1:-}" == "--sync" ]]; then sync=true; shift; fi
dest="${1:?usage: bootstrap.sh [--sync] <target-dir>}"
mkdir -p "$dest"

# Shared files: overwrite on --sync, create-if-absent otherwise.
for f in STANDING.md DESIGN.md; do
  if [[ -e "$dest/$f" && "$sync" == false ]]; then
    echo "skip (exists): $dest/$f"
  else
    cp "$src/$f" "$dest/$f"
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

if [[ -e "$dest/decisions.md" ]]; then
  echo "skip (exists): $dest/decisions.md"
else
  printf '# Decisions\n\nThe *why* behind non-obvious choices, debates, and knowingly-accepted\nlimitations. Keep entries append-only; record what was rejected and why.\n' > "$dest/decisions.md"
  echo "wrote: $dest/decisions.md"
fi

echo
echo "Done. Next: fill the <…> placeholders in $dest/CLAUDE.md"
