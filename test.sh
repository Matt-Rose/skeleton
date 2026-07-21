#!/usr/bin/env bash
#
# Regression test for the skeleton. Run after any change here; must exit 0.
# Bootstraps throwaway projects in temp dirs and asserts the contract holds.
# The pixi-backed checks run only when pixi is installed (and SKEL_TEST_PIXI != 0).
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
boot="$here/bootstrap.sh"

# Deterministic git identity so the bootstrap commit works in any environment.
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@test
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@test

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fails=0
pass() { printf '  ok   %s\n' "$1"; }
fail() { printf '  FAIL %s\n' "$1"; fails=$((fails + 1)); }
assert_file()   { [[ -e "$2" ]] && pass "$1" || fail "$1 (missing $2)"; }
assert_grep()   { grep -q -- "$2" "$3" && pass "$1" || fail "$1"; }
assert_nogrep() { grep -q -- "$2" "$3" && fail "$1" || pass "$1"; }
assert_eq()     { [[ "$2" == "$3" ]] && pass "$1" || fail "$1 (got '$2' want '$3')"; }
hashtree()      { ( cd "$1" && find . -type f -not -path './.git/*' -exec shasum {} + | sort ); }

# Account the bootstrap should derive from THIS skeleton's own origin.
account="$(git -C "$here" remote get-url origin 2>/dev/null \
          | sed -E 's#.*github\.com[:/]([^/]+)/.*#\1#')" || account=""

echo "== files, substitution, git =="
dest="$work/skeltest"
"$boot" "$dest" >/dev/null
for f in CLAUDE.md STANDING.md DESIGN.md decisions.md pyproject.toml .gitignore \
         .claude/commands/work-order.md .claude/commands/review-ceremony.md \
         .claude/commands/replan.md scripts/notify_slack.py; do
  assert_file "created $f" "$dest/$f"
done
assert_grep   "pyproject name"    'name = "skeltest"'        "$dest/pyproject.toml"
assert_grep   "pyproject package" 'packages = \["src/skeltest"\]' "$dest/pyproject.toml"
assert_nogrep "no <name> token"   '<name>'                   "$dest/pyproject.toml"
assert_nogrep "no <module> token" '<module>'                 "$dest/pyproject.toml"
assert_eq     "git branch main"   "$(git -C "$dest" symbolic-ref --short HEAD)" "main"
assert_eq     "one commit"        "$(git -C "$dest" rev-list --count HEAD)"     "1"
if [[ -n "$account" ]]; then
  assert_eq "git origin" "$(git -C "$dest" remote get-url origin)" "git@github.com:$account/skeltest.git"
  assert_eq "upstream remote" "$(git -C "$dest" config --get branch.main.remote)" "origin"
  assert_eq "upstream merge"  "$(git -C "$dest" config --get branch.main.merge)"  "refs/heads/main"
else
  assert_nogrep "no origin (skeleton has none)" '.' <(git -C "$dest" remote 2>/dev/null)
fi

echo "== hyphenated dir -> underscore module =="
dest2="$work/my-proj"
"$boot" "$dest2" >/dev/null
assert_grep   "hyphen name"    'name = "my-proj"'              "$dest2/pyproject.toml"
assert_grep   "underscore pkg" 'packages = \["src/my_proj"\]' "$dest2/pyproject.toml"

echo "== idempotency / no clobber =="
before="$(hashtree "$dest")"
out="$("$boot" "$dest" 2>&1)"
after="$(hashtree "$dest")"
assert_eq     "contents unchanged" "$after" "$before"
assert_eq     "skip count 10"      "$(grep -c 'skip (exists)' <<<"$out")" "10"
assert_grep   "git guard fires"    'already a git repo' <(printf '%s' "$out")
assert_eq     "still one commit"   "$(git -C "$dest" rev-list --count HEAD)" "1"

echo "== --sync scope =="
# Per-project files must survive --sync; only the shared docs/commands are refreshed.
keep_before="$(for f in CLAUDE.md decisions.md pyproject.toml .gitignore scripts/notify_slack.py; do shasum "$dest/$f"; done)"
printf '\nlocal edit\n' >>"$dest/STANDING.md"          # prove --sync overwrites it back
printf '\nlocal edit\n' >>"$dest/.claude/commands/work-order.md"
"$boot" --sync "$dest" >/dev/null
keep_after="$(for f in CLAUDE.md decisions.md pyproject.toml .gitignore scripts/notify_slack.py; do shasum "$dest/$f"; done)"
assert_eq   "per-project files untouched" "$keep_after" "$keep_before"
assert_eq   "STANDING reset from source" \
            "$(shasum <"$dest/STANDING.md")" "$(shasum <"$here/STANDING.md")"
assert_eq   "work-order.md reset from source" \
            "$(shasum <"$dest/.claude/commands/work-order.md")" \
            "$(shasum <"$here/commands/work-order.md")"

echo "== provenance-free copied docs =="
for tok in verbatim skeleton Wiring; do
  assert_nogrep "STANDING lacks '$tok'" "$tok" "$dest/STANDING.md"
  assert_nogrep "DESIGN lacks '$tok'"   "$tok" "$dest/DESIGN.md"
done
assert_nogrep "CLAUDE lacks 'skeleton'" "skeleton" "$dest/CLAUDE.md"
assert_nogrep "CLAUDE lacks 'Starter'"  "Starter"  "$dest/CLAUDE.md"
for f in .claude/commands/work-order.md .claude/commands/review-ceremony.md .claude/commands/replan.md; do
  assert_nogrep "$f lacks 'skeleton'" "skeleton" "$dest/$f"
done

echo "== no leaked identifying info (whole tree, so new files can't slip past this) =="
while IFS= read -r -d '' path; do
  rel="${path#"$dest"/}"
  assert_nogrep "$rel has no hardcoded webhook" 'hooks.slack.com' "$path"
  assert_nogrep "$rel has no home path"         '/Users/'         "$path"
done < <(find "$dest" -type f -not -path '*/.git/*' -print0)

echo "== no home paths leak =="
assert_nogrep "README uses ~ not \$HOME path" "/Users/" "$here/README.md"

echo "== pixi tasks (optional) =="
if [[ "${SKEL_TEST_PIXI:-1}" != 0 ]] && command -v pixi >/dev/null 2>&1; then
  mkdir -p "$dest/src/skeltest" "$dest/test/unit"
  printf '' >"$dest/src/skeltest/__init__.py"
  printf 'def test_smoke() -> None:\n    assert True\n' >"$dest/test/unit/test_smoke.py"
  if ( cd "$dest" && pixi install && pixi run lint && pixi run typecheck && pixi run test ); then
    pass "pixi install/lint/typecheck/test"
  else
    fail "pixi install/lint/typecheck/test"
  fi
  assert_eq "pixi run check prints PASS" "$(cd "$dest" && pixi run check | tail -n1)" "PASS"
else
  echo "  skip (pixi unavailable or SKEL_TEST_PIXI=0)"
fi

echo
if [[ "$fails" -eq 0 ]]; then
  echo "PASS"
else
  echo "FAILED ($fails)"
  exit 1
fi
