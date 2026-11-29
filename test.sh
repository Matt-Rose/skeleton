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
# Is <tool> an element of the comma-separated frontmatter list <key>: in <file>?
lists_tool()    { awk -v k="$1:" -v t="$2" '$1==k { sub(/^[^:]*: */, ""); n=split($0, a, / *, */);
                    for (i=1; i<=n; i++) if (a[i]==t) found=1 } END { exit !found }' "$3"; }
hashtree()      { ( cd "$1" && find . -type f -not -path './.git/*' -exec shasum {} + | sort ); }


# Account the bootstrap should derive from THIS skeleton's own origin.
account="$(git -C "$here" config --get remote.origin.url 2>/dev/null \
          | sed -E 's#.*github\.com[:/]([^/]+)/.*#\1#')" || account=""

# GitHub without the network. A stub `gh` on PATH logs its calls and "creates" a repo as a
# local bare repo; git's insteadOf rewrites git@github.com:<account>/ to that directory, so
# bootstrap's real `git push` lands there and can be inspected.
remote="$work/remote"; mkdir -p "$remote" "$work/bin"
ghlog="$work/gh.log"; : >"$ghlog"
cat >"$work/bin/gh" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$ghlog"
case "\$1 \$2" in
  "auth status") [[ "\${STUB_GH_AUTH:-ok}" == ok ]] ;;
  "repo view")   [[ -d "$remote/\${3#*/}.git" ]] ;;
  "repo create") git init -q --bare "$remote/\${3#*/}.git" ;;
  *)             exit 1 ;;
esac
EOF
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH"
[[ "$(command -v gh)" == "$work/bin/gh" ]] || { echo "refusing to run: real gh would be used"; exit 1; }
export GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_CONFIG_NOSYSTEM=1
[[ -n "$account" ]] && git config --global url."$remote/".insteadOf "git@github.com:$account/"
ghcalls() { grep -c -- "$1" "$ghlog" || true; }

echo "== files, substitution, git =="
dest="$work/skeltest"
"$boot" --tier 2 "$dest" >/dev/null
agents=(.claude/agents/reviewer.md .claude/agents/adjudicator.md .claude/agents/executor.md)
readonly_agents=(.claude/agents/reviewer.md .claude/agents/adjudicator.md)  # + tier 3's below
tier3_only=(.claude/commands/phase-close.md .claude/agents/phase-reviewer.md phases/TEMPLATE.md)
hooks=(.claude/hooks/ruff-on-edit.sh .claude/hooks/check-before-commit.sh
       .claude/hooks/frozen-guard.sh)
commands=(.claude/commands/work-order.md .claude/commands/review-ceremony.md
          .claude/commands/replan.md .claude/commands/phase-plan.md
          .claude/commands/run-orders.md)
tier2_only=(.claude/commands/work-order.md .claude/commands/phase-plan.md
            .claude/commands/run-orders.md .claude/agents/executor.md
            .claude/agents/adjudicator.md work-orders/00-INDEX.md work-orders/TEMPLATE.md)
for f in CLAUDE.md STANDING.md DESIGN.md decisions.md LESSONS.md pyproject.toml .gitignore \
         "${commands[@]}" "${agents[@]}" "${hooks[@]}" \
         .claude/settings.json scripts/notify_slack.py work-orders/00-INDEX.md \
         work-orders/TEMPLATE.md; do
  assert_file "created $f" "$dest/$f"
done
for h in "${hooks[@]}"; do
  [[ -x "$dest/$h" ]] && pass "$h is executable" || fail "$h is executable"
done
assert_grep   "pyproject name"    'name = "skeltest"'        "$dest/pyproject.toml"
assert_grep   "pyproject package" 'packages = \["src/skeltest"\]' "$dest/pyproject.toml"
assert_nogrep "no <name> token"   '<name>'                   "$dest/pyproject.toml"
assert_nogrep "no <module> token" '<module>'                 "$dest/pyproject.toml"
assert_eq     "git branch main"   "$(git -C "$dest" symbolic-ref --short HEAD)" "main"
assert_eq     "one commit"        "$(git -C "$dest" rev-list --count HEAD)"     "1"
if [[ -n "$account" ]]; then
  assert_eq "git origin" "$(git -C "$dest" config --get remote.origin.url)" "git@github.com:$account/skeltest.git"
  assert_eq "upstream remote" "$(git -C "$dest" config --get branch.main.remote)" "origin"
  assert_eq "upstream merge"  "$(git -C "$dest" config --get branch.main.merge)"  "refs/heads/main"
  assert_eq "gh created it private" "$(ghcalls "repo create $account/skeltest --private")" "1"
  assert_eq "pushed main to it" "$(git -C "$remote/skeltest.git" rev-parse main 2>/dev/null)" \
                                "$(git -C "$dest" rev-parse HEAD)"
  assert_eq "nothing left to push" "$(git -C "$dest" rev-list --count origin/main..HEAD)" "0"
else
  assert_nogrep "no origin (skeleton has none)" '.' <(git -C "$dest" remote 2>/dev/null)
fi

echo "== hyphenated dir -> underscore module =="
dest2="$work/my-proj"
"$boot" --tier 1 "$dest2" >/dev/null
assert_grep   "hyphen name"    'name = "my-proj"'              "$dest2/pyproject.toml"
assert_grep   "underscore pkg" 'packages = \["src/my_proj"\]' "$dest2/pyproject.toml"

if [[ -n "$account" ]]; then
  echo "== GitHub repo creation: the cases that must NOT create or push =="
  calls_before="$(wc -l <"$ghlog")"
  "$boot" --tier 1 --no-github "$work/nogh" >/dev/null
  assert_eq   "--no-github: gh never called" "$(wc -l <"$ghlog")" "$calls_before"
  assert_eq   "--no-github: upstream still preset" "$(git -C "$work/nogh" config --get branch.main.remote)" "origin"
  [[ -d "$remote/nogh.git" ]] && fail "--no-github: no remote repo made" || pass "--no-github: no remote repo made"

  STUB_GH_AUTH=fail "$boot" --tier 1 "$work/noauth" >/dev/null
  assert_eq   "logged out: no create" "$(ghcalls 'repo create .*/noauth')" "0"
  assert_eq   "logged out: upstream preset" "$(git -C "$work/noauth" config --get branch.main.remote)" "origin"

  git init -q --bare "$remote/taken.git"
  out="$("$boot" --tier 1 "$work/taken" 2>&1)"
  assert_eq   "existing repo: no create" "$(ghcalls 'repo create .*/taken')" "0"
  assert_eq   "existing repo: nothing pushed" "$(git -C "$remote/taken.git" for-each-ref | wc -l | tr -d ' ')" "0"
  assert_grep "existing repo: says so" 'ALREADY EXISTS' <(printf '%s' "$out")
fi

echo "== idempotency / no clobber =="
before="$(hashtree "$dest")"
out="$("$boot" "$dest" 2>&1)"
after="$(hashtree "$dest")"
assert_eq     "contents unchanged" "$after" "$before"
assert_eq     "skip count 22"      "$(grep -c 'skip (exists)' <<<"$out")" "22"
assert_grep   "git guard fires"    'already a git repo' <(printf '%s' "$out")
assert_eq     "still one commit"   "$(git -C "$dest" rev-list --count HEAD)" "1"
assert_eq     "re-run: no gh repo create" "$(ghcalls "repo create $account/skeltest")" "$([[ -n "$account" ]] && echo 1 || echo 0)"

echo "== tiers =="
assert_grep   "CLAUDE.md records the tier" '^Project tier: 2$' "$dest/CLAUDE.md"
assert_nogrep "no <tier> token"            '<tier>'           "$dest/CLAUDE.md"
# Tier 1 gets the ceremonies but none of the work-order machinery.
for f in .claude/commands/review-ceremony.md .claude/commands/replan.md \
         .claude/agents/reviewer.md LESSONS.md; do
  assert_file "tier 1 has $f" "$dest2/$f"
done
for f in "${tier2_only[@]}"; do
  [[ -e "$dest2/$f" ]] && fail "tier 1 lacks $f" || pass "tier 1 lacks $f"
done
assert_grep "tier 1 recorded" '^Project tier: 1$' "$dest2/CLAUDE.md"
for f in "${tier3_only[@]}"; do
  [[ -e "$dest/$f" ]] && fail "tier 2 lacks $f" || pass "tier 2 lacks $f"
done
t3="$work/t3"
"$boot" --tier=3 "$t3" >/dev/null
assert_grep "--tier=N form works" '^Project tier: 3$' "$t3/CLAUDE.md"
for f in "${commands[@]}" "${agents[@]}" "${tier3_only[@]}" work-orders/TEMPLATE.md; do
  assert_file "tier 3 has $f" "$t3/$f"
done
for f in .claude/commands/phase-close.md; do
  a="$(sed -n 's/^agent: *//p' "$t3/$f")"
  assert_grep "$f forks into agent '$a', which exists" "^name: $a\$" "$t3/.claude/agents/$a.md"
done
f=.claude/agents/phase-reviewer.md
for tool in Agent Workflow Edit Write; do
  lists_tool disallowedTools "$tool" "$t3/$f" && pass "$f bars $tool" || fail "$f bars $tool"
done
assert_grep "$f pins a model" '^model: [a-z]' "$t3/$f"
for f in "${tier3_only[@]}"; do
  assert_nogrep "$f lacks 'skeleton'" "skeleton" "$t3/$f"
  head -n 5 "$t3/$f" | grep -q 'FROZEN:' && fail "$f isn't frozen by accident" || pass "$f isn't frozen by accident"
done
# No tier and no terminal: refuse, tell the agent to ask, and create nothing.
rc=0; out="$("$boot" "$work/notier" </dev/null 2>&1)" || rc=$?
assert_eq   "no tier, no tty: refuses" "$rc" "2"
assert_grep "no tier, no tty: says ask the owner" "Ask the project's owner" <(printf '%s' "$out")
[[ -e "$work/notier" ]] && fail "no tier, no tty: creates nothing" || pass "no tier, no tty: creates nothing"
rc=0; "$boot" --tier 4 "$work/badtier" >/dev/null 2>&1 || rc=$?
assert_eq   "--tier 4 rejected" "$rc" "2"
# A --tier that contradicts CLAUDE.md is refused: changing tier is the owner's edit.
before_t="$(hashtree "$dest2")"
rc=0; out="$("$boot" --tier 2 --sync "$dest2" 2>&1)" || rc=$?
assert_eq   "tier mismatch refused" "$rc" "2"
assert_eq   "tier mismatch wrote nothing" "$(hashtree "$dest2")" "$before_t"
# --sync reads the tier from CLAUDE.md; a project with no tier line needs --tier.
old="$work/old-proj"; mkdir -p "$old"; printf '# old\n' >"$old/CLAUDE.md"
rc=0; "$boot" --sync "$old" </dev/null >/dev/null 2>&1 || rc=$?
assert_eq   "sync without any tier refuses" "$rc" "2"
out="$("$boot" --sync --tier 1 "$old" 2>&1)"
assert_grep "sync --tier on untiered project says add the line" "add the line 'Project tier: 1'" <(printf '%s' "$out")
assert_file "sync creates missing LESSONS.md" "$old/LESSONS.md"
assert_file "sync creates missing settings.json" "$old/.claude/settings.json"
[[ -e "$old/pyproject.toml" ]] && fail "sync leaves pyproject.toml to the owner" || pass "sync leaves pyproject.toml to the owner"
assert_eq   "sync leaves CLAUDE.md alone" "$(cat "$old/CLAUDE.md")" "# old"

echo "== --sync scope =="
# Per-project files must survive --sync; only the shared docs/commands are refreshed.
per_project=(CLAUDE.md decisions.md LESSONS.md pyproject.toml .gitignore .claude/settings.json
             scripts/notify_slack.py work-orders/00-INDEX.md work-orders/TEMPLATE.md)
keep_before="$(for f in "${per_project[@]}"; do shasum "$dest/$f"; done)"
# An old shipped copy is safe to overwrite: plant the first committed STANDING.md.
first="$(git -C "$here" log --format=%H --diff-filter=A -- STANDING.md | tail -n1)"
if [[ -n "$first" ]]; then
  git -C "$here" show "$first:STANDING.md" >"$dest/STANDING.md"
  out="$("$boot" --sync "$dest" 2>&1)"
  assert_grep "old shipped copy: updated" "updated: $dest/STANDING.md" <(printf '%s' "$out")
  assert_eq   "old shipped copy: reset from source" \
              "$(shasum <"$dest/STANDING.md")" "$(shasum <"$here/STANDING.md")"
  assert_grep "identical files reported unchanged" "unchanged: $dest/DESIGN.md" <(printf '%s' "$out")
else
  echo "  skip (skeleton has no git history to compare against)"
fi
# Local edits (matching no shipped version) make --sync refuse, and write nothing at all.
git -C "$here" show "${first:-HEAD}:STANDING.md" >"$dest/STANDING.md" 2>/dev/null || true
printf '\nlocal edit\n' >>"$dest/.claude/commands/work-order.md"
printf '\nlocal edit\n' >>"$dest/.claude/agents/reviewer.md"
before_sync="$(hashtree "$dest")"
rc=0; out="$("$boot" --sync "$dest" 2>&1)" || rc=$?
assert_eq   "local edits: sync refuses" "$rc" "1"
assert_grep "local edits: names work-order.md" "local edits: $dest/.claude/commands/work-order.md" <(printf '%s' "$out")
assert_grep "local edits: names reviewer.md" "local edits: $dest/.claude/agents/reviewer.md" <(printf '%s' "$out")
assert_nogrep "local edits: old copy isn't called an edit" "local edits: $dest/STANDING.md" <(printf '%s' "$out")
assert_eq   "local edits: nothing written, not even the safe file" "$(hashtree "$dest")" "$before_sync"
# --force overwrites them.
"$boot" --sync --force "$dest" >/dev/null
keep_after="$(for f in "${per_project[@]}"; do shasum "$dest/$f"; done)"
assert_eq   "per-project files untouched" "$keep_after" "$keep_before"
assert_eq   "--force: work-order.md reset from source" \
            "$(shasum <"$dest/.claude/commands/work-order.md")" \
            "$(shasum <"$here/commands/work-order.md")"
assert_eq   "--force: reviewer.md reset from source" \
            "$(shasum <"$dest/.claude/agents/reviewer.md")" \
            "$(shasum <"$here/agents/reviewer.md")"
assert_eq   "STANDING reset from source" \
            "$(shasum <"$dest/STANDING.md")" "$(shasum <"$here/STANDING.md")"
[[ -x "$dest/.claude/hooks/ruff-on-edit.sh" ]] && pass "hooks stay executable after sync" || fail "hooks stay executable after sync"

echo "== provenance-free copied docs =="
for tok in verbatim skeleton Wiring; do
  assert_nogrep "STANDING lacks '$tok'" "$tok" "$dest/STANDING.md"
  assert_nogrep "DESIGN lacks '$tok'"   "$tok" "$dest/DESIGN.md"
done
assert_nogrep "CLAUDE lacks 'skeleton'" "skeleton" "$dest/CLAUDE.md"
assert_nogrep "LESSONS lacks 'skeleton'" "skeleton" "$dest/LESSONS.md"
assert_nogrep "decisions lacks 'skeleton'" "skeleton" "$dest/decisions.md"
assert_nogrep "CLAUDE lacks 'Starter'"  "Starter"  "$dest/CLAUDE.md"
for f in "${commands[@]}" "${agents[@]}" "${hooks[@]}" work-orders/00-INDEX.md \
         work-orders/TEMPLATE.md; do
  assert_nogrep "$f lacks 'skeleton'" "skeleton" "$dest/$f"
done

echo "== .claude wiring =="
python3 -m json.tool "$dest/.claude/settings.json" >/dev/null 2>&1 \
  && pass "settings.json is valid JSON" || fail "settings.json is valid JSON"
for h in "${hooks[@]}"; do
  assert_grep "settings.json wires $h" "$h" "$dest/.claude/settings.json"
done
# None of the shipped files may freeze itself by carrying the marker near its top.
for f in "${commands[@]}" "${agents[@]}" "${hooks[@]}" STANDING.md DESIGN.md LESSONS.md; do
  head -n 5 "$dest/$f" | grep -q 'FROZEN:' && fail "$f isn't frozen by accident" || pass "$f isn't frozen by accident"
done

echo "== check-before-commit without a check task =="
# A project with a pixi env but no `check` task must not have every commit blocked.
# Stub pixi (lists tasks without check; `run` would fail) and a fake env python.
nochk="$work/no-check"; mkdir -p "$nochk/.pixi/envs/default/bin" "$work/stubpixi"
# (a wrapper, not a symlink: macOS's /usr/bin/python3 shim dispatches on its own name)
printf '#!/bin/sh\nexec python3 "$@"\n' >"$nochk/.pixi/envs/default/bin/python"
chmod +x "$nochk/.pixi/envs/default/bin/python"
printf '#!/usr/bin/env bash\n[[ "$1 $2" == "task list" ]] && { echo "Task Description"; echo "lint"; echo "test"; exit 0; }\nexit 1\n' \
  >"$work/stubpixi/pixi"; chmod +x "$work/stubpixi/pixi"
rc=0; PATH="$work/stubpixi:$PATH" CLAUDE_PROJECT_DIR="$nochk" "$dest/.claude/hooks/check-before-commit.sh" \
  <<<'{"tool_name":"Bash","tool_input":{"command":"git commit -m x"}}' 2>/dev/null || rc=$?
assert_eq "check hook: no check task -> commit allowed" "$rc" "0"
# Control: same stub, but it lists check and `run check` fails -> blocked.
printf '#!/usr/bin/env bash\n[[ "$1 $2" == "task list" ]] && { echo "Task Description"; echo "check"; exit 0; }\necho boom; exit 1\n' \
  >"$work/stubpixi/pixi"
rc=0; PATH="$work/stubpixi:$PATH" CLAUDE_PROJECT_DIR="$nochk" "$dest/.claude/hooks/check-before-commit.sh" \
  <<<'{"tool_name":"Bash","tool_input":{"command":"git commit -m x"}}' 2>/dev/null || rc=$?
assert_eq "check hook: control with a failing check task blocks" "$rc" "2"

echo "== frozen-file guard =="
guard="$dest/.claude/hooks/frozen-guard.sh"
gev() { printf '{"tool_name":"%s","tool_input":{"%s":"%s"}}' "$1" "$2" "$3"; }
run_guard() { CLAUDE_PROJECT_DIR="$dest" "$guard" <<<"$(gev "$@")" 2>"$work/guard.err"; }
printf '# Protocol\n<!-- FROZEN: fixed before run 1 -->\nrule\n' >"$dest/protocol.md"
printf '# Notes\nnot frozen\n' >"$dest/notes.md"
{ printf 'l1\nl2\nl3\nl4\nl5\nl6\n'; echo 'FROZEN: too far down to count'; } >"$dest/late.md"
rc=0; run_guard Edit file_path "$dest/protocol.md" || rc=$?
assert_eq   "guard: frozen file refused (exit 2)" "$rc" "2"
assert_grep "guard: says why" 'fixed before run 1' "$work/guard.err"
rc=0; run_guard Write file_path "$dest/protocol.md" || rc=$?
assert_eq   "guard: Write refused too" "$rc" "2"
rc=0; run_guard NotebookEdit notebook_path "$dest/protocol.md" || rc=$?
assert_eq   "guard: NotebookEdit refused too" "$rc" "2"
rc=0; run_guard Edit file_path "$dest/notes.md" || rc=$?
assert_eq   "guard: unmarked file allowed" "$rc" "0"
rc=0; run_guard Edit file_path "$dest/late.md" || rc=$?
assert_eq   "guard: marker below line 5 ignored" "$rc" "0"
rc=0; run_guard Write file_path "$dest/new-file.md" || rc=$?
assert_eq   "guard: new file allowed" "$rc" "0"
rm -f "$dest/protocol.md" "$dest/notes.md" "$dest/late.md"
# Every forked command must name an agent that exists, under the name it declares.
for f in "${commands[@]}"; do
  a="$(sed -n 's/^agent: *//p' "$dest/$f")"
  [[ -z "$a" ]] && continue
  assert_grep "$f -> agent '$a' exists" "^name: $a\$" "$dest/.claude/agents/$a.md"
  assert_grep "$f forks" '^context: fork$' "$dest/$f"
done
assert_grep "review-ceremony forks into reviewer" '^agent: reviewer$' "$dest/.claude/commands/review-ceremony.md"
# Cost guard: no shipped agent may start further agents or workflows, and each pins a tier.
for f in "${agents[@]}"; do
  lists_tool disallowedTools Agent    "$dest/$f" && pass "$f bars Agent" || fail "$f bars Agent"
  lists_tool disallowedTools Workflow "$dest/$f" && pass "$f bars Workflow" || fail "$f bars Workflow"
  assert_grep "$f pins a model"  '^model: [a-z]'                    "$dest/$f"
done
# Reviewers and adjudicators are read-only; only the executor edits.
for f in "${readonly_agents[@]}"; do
  lists_tool disallowedTools Edit     "$dest/$f" && pass "$f bars Edit" || fail "$f bars Edit"
  lists_tool disallowedTools Write    "$dest/$f" && pass "$f bars Write" || fail "$f bars Write"
done
# Every agent a shipped file tells someone to start must exist.
for f in "${commands[@]}" "${agents[@]}"; do
  for a in $(grep -oE 'subagent_type: [a-z-]+' "$dest/$f" | sed 's/.*: //' | sort -u); do
    assert_file "$f starts agent '$a', which exists" "$dest/.claude/agents/$a.md"
  done
done
# The planner greps Status lines; the template's must match what it greps for.
assert_grep "order template has a Status line" '^Status: queued$' "$dest/work-orders/TEMPLATE.md"
for h in Grade Size Requires Gate; do
  assert_grep "order template has a $h line" "^$h: " "$dest/work-orders/TEMPLATE.md"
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

  # The ruff hook, driven directly with the JSON event it receives on stdin.
  hook="$dest/.claude/hooks/ruff-on-edit.sh"
  ev() { printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$1"; }
  run_hook() { CLAUDE_PROJECT_DIR="$1" "$hook" <<<"$(ev "$2")" 2>"$work/hook.err"; }
  py="$dest/src/skeltest/messy.py"
  printf 'x=1;y=[1,2 ,3]\n' >"$py"
  rc=0; run_hook "$dest" "$py" || rc=$?
  assert_eq "hook: clean file exits 0" "$rc" "0"
  assert_eq "hook: formats the file" "$(cat "$py")" $'x = 1\ny = [1, 2, 3]'
  printf 'import os\n' >"$py"
  rc=0; run_hook "$dest" "$py" || rc=$?
  assert_eq   "hook: lint error exits 2" "$rc" "2"
  assert_grep "hook: reports the rule"  'F401' "$work/hook.err"
  assert_eq   "hook: does not --fix"    "$(cat "$py")" "import os"
  printf 'x=1;y=[1,2 ,3]\n' >"$dest/notes.txt"
  rc=0; run_hook "$dest" "$dest/notes.txt" || rc=$?
  assert_eq "hook: ignores non-Python" "$rc:$(cat "$dest/notes.txt")" "0:x=1;y=[1,2 ,3]"
  # Control: same messy file, but in a project with no pixi env -> silent no-op.
  bare="$work/no-env"; mkdir -p "$bare"; printf 'x=1;y=[1,2 ,3]\n' >"$bare/m.py"
  rc=0; run_hook "$bare" "$bare/m.py" || rc=$?
  assert_eq "hook: no-op without pixi env" "$rc:$(cat "$bare/m.py")" "0:x=1;y=[1,2 ,3]"
  rm -f "$py"

  # The pre-commit check: only commits trigger it, and a red check blocks them.
  chk="$dest/.claude/hooks/check-before-commit.sh"
  bev() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"; }
  run_chk() { CLAUDE_PROJECT_DIR="$dest" "$chk" <<<"$(bev "$1")" 2>"$work/chk.err"; }
  rc=0; run_chk 'git commit -m green' || rc=$?
  assert_eq "check hook: green commit allowed" "$rc" "0"
  printf 'def test_red() -> None:\n    assert False\n' >"$dest/test/unit/test_red.py"
  rc=0; run_chk 'git -C . commit -qm red' || rc=$?
  assert_eq   "check hook: red commit blocked (exit 2)" "$rc" "2"
  assert_grep "check hook: shows the failure" 'test_red' "$work/chk.err"
  rc=0; run_chk 'git status && ls' || rc=$?
  assert_eq "check hook: non-commit ignored even when red" "$rc" "0"
  rc=0; CLAUDE_PROJECT_DIR="$bare" "$chk" <<<"$(bev 'git commit -m x')" 2>/dev/null || rc=$?
  assert_eq "check hook: no-op without pixi env" "$rc" "0"
  rm -f "$dest/test/unit/test_red.py"

  # notify_slack --watch: the wait and the posted text, with a fake clock.
  if ( cd "$dest" && .pixi/envs/default/bin/python - <<'PY'
import importlib.util, pathlib, tempfile
spec = importlib.util.spec_from_file_location("n", "scripts/notify_slack.py")
n = importlib.util.module_from_spec(spec); spec.loader.exec_module(n)
d = pathlib.Path(tempfile.mkdtemp()); f = d / "run.status"
now = [0.0]
def sleep(s):
    now[0] += s
    if now[0] >= 60: f.write_text("exit 0\n")
assert n.wait_for(f, 30, None, sleep, lambda: now[0]) and now[0] == 60
assert n.watch_text(f, "run finished", True) == "run finished\nexit 0"
g = d / "never"; now[0] = 0.0
assert not n.wait_for(g, 30, 90, lambda s: now.__setitem__(0, now[0] + s), lambda: now[0])
assert n.watch_text(g, None, False) == f"gave up waiting for {g}"
PY
  ); then pass "notify_slack --watch waits, then posts the file"; else fail "notify_slack --watch"; fi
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
