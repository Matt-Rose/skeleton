#!/usr/bin/env bash
#
# Live probes of the Claude Code behaviour the shared files depend on. Unlike test.sh this
# calls the real CLI and the API (cheap model, capped budget per call), so it is opt-in: run
# it after a Claude Code upgrade, or before relying on a feature in a new way.
#
#   ./probe.sh            # all probes
#   ./probe.sh fork perms # just these
#
# Every probe has a negative control: a variant that must NOT show the behaviour. A probe
# whose control also passes is measuring nothing, so it reports INCONCLUSIVE, not ok.
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
keep="${PROBE_KEEP:-0}"
trap '[[ "$keep" == 1 ]] && echo "transcripts kept in $work" || rm -rf "$work"' EXIT

export CLAUDE_CODE_DISABLE_AUTO_MEMORY=1
model="${PROBE_MODEL:-haiku}"
results=()
record() { results+=("$(printf '%-14s %-13s %s' "$1" "$2" "$3")"); }

# Headless run in the current dir. Only project/local settings, so the probe can't be
# influenced by (or depend on) whoever's user settings happen to be on this machine.
# The env -u list drops what a parent Claude Code session exports, so a probe behaves the
# same from a terminal as when an agent runs it.
cc() {
  env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CLAUDE_CODE_MESSAGING_SOCKET \
      -u CLAUDE_CODE_MESSAGING_TOKEN -u CLAUDE_CODE_BRIDGE_SESSION_ID -u CLAUDE_CODE_SESSION_ID \
      -u CLAUDE_CODE_CHILD_SESSION -u CLAUDE_CODE_SESSION_ATTENDED -u CLAUDE_PID \
      -u CLAUDE_CODE_CHILD_NOTES_DIR -u CLAUDE_EFFORT -u CLAUDE_CODE_EXECPATH \
    claude -p --model "$model" --max-budget-usd "${PROBE_BUDGET:-0.50}" \
      --setting-sources project,local --output-format stream-json --verbose "$@"
}

# Transcript queries: tool calls (with whether they came from inside a subagent), tool
# results, and the final text.
q() {
  python3 -I - "$@" <<'PY'
import json, sys
mode, path = sys.argv[1], sys.argv[2]
lines = [json.loads(l) for l in open(path) if l.strip().startswith("{")]
calls = {}
for ev in lines:
    msg = ev.get("message") if isinstance(ev.get("message"), dict) else {}
    content = msg.get("content")
    for blk in content if isinstance(content, list) else []:
        if blk.get("type") == "tool_use":
            calls[blk["id"]] = blk
            if mode == "tools":
                where = "sub" if ev.get("parent_tool_use_id") else "main"
                print(where, blk["name"], json.dumps(blk.get("input"))[:200], sep="\t")
        elif blk.get("type") == "tool_result" and mode == "results":
            c = blk.get("content")
            if isinstance(c, list):
                c = " ".join(x.get("text", "") for x in c if isinstance(x, dict))
            cmd = (calls.get(blk.get("tool_use_id"), {}).get("input") or {}).get("command", "")
            print("ERR" if blk.get("is_error") else "OK", cmd, str(c)[:160].replace("\n", " "),
                  sep="\t")
    if mode == "final" and ev.get("type") == "result":
        print(ev.get("result", ""))
PY
}

selected=" $* "
inwant() { [[ "$selected" == "  " || "$selected" == *" $1 "* ]]; }

# --- fork: does `context: fork` + `agent:` work in a .claude/commands file? ----------------
# The command body asks for a codeword planted earlier in the conversation. Forked, the body
# runs in the named agent (whose system prompt adds a token) without the conversation, so it
# prints the token and can't see the codeword. Unforked (the control), the opposite.
probe_fork() {
  local kind="$1" d="$work/fork-$1"
  mkdir -p "$d/.claude/agents" "$d/.claude/commands" "$d/.claude/skills/probe"
  cat >"$d/.claude/agents/probe-agent.md" <<'EOF'
---
name: probe-agent
description: Probe agent for testing forked commands.
tools: Read
model: haiku
---
Begin your reply with the exact token AGENT-TOKEN-7731 on its own line, then do the task.
EOF
  local body='If any earlier message in this conversation contains a codeword, reply SEEN:<the codeword>. If you cannot see one, reply SEEN:NONE. Reply with nothing else.'
  local fm=$'context: fork\nagent: probe-agent\nbackground: false\n'
  case "$kind" in
    command) printf -- '---\ndescription: probe\n%s---\n%s\n' "$fm" "$body" >"$d/.claude/commands/probe.md" ;;
    control) printf -- '---\ndescription: probe\n---\n%s\n' "$body" >"$d/.claude/commands/probe.md" ;;
    skill)   printf -- '---\nname: probe\ndescription: probe\n%s---\n%s\n' "$fm" "$body" >"$d/.claude/skills/probe/SKILL.md" ;;
  esac
  ( cd "$d" && cc "The codeword is PINEAPPLE-42. Reply only: OK" >t1.jsonl 2>/dev/null \
            && cc --continue "/probe" >t2.jsonl 2>/dev/null ) || true
  local out; out="$(cd "$d" && q tools t2.jsonl; q final t2.jsonl)"
  local token=no seen=no
  grep -q AGENT-TOKEN-7731 <<<"$out" && token=yes
  grep -q 'PINEAPPLE-42' <<<"$out" && seen=yes
  echo "fork-$kind: token=$token codeword_seen=$seen"
  [[ "$keep" == 1 ]] && printf '%s\n' "$out" | sed 's/^/    /'
  case "$kind" in
    control) [[ $token == no && $seen == yes ]] && record "fork-$kind" "control-ok" "unforked body sees the conversation" \
                                                  || record "fork-$kind" "INCONCLUSIVE" "control didn't behave as unforked (token=$token seen=$seen)" ;;
    *)       [[ $token == yes && $seen == no ]] && record "fork-$kind" "ok" "ran in named agent, isolated from conversation" \
                                                  || record "fork-$kind" "FAIL" "token=$token codeword_seen=$seen" ;;
  esac
}

# --- perms: which allow-rule spellings match, and from where? --------------------------------
# The commands are stub executables on PATH. Read-only commands (`echo`) are allowed whatever
# the rules say, and file writes (`touch`) hit a separate path check first, so neither can
# tell a matching rule from no rule at all. The same rules are tried from the project's
# .claude/settings.json (subject to folder trust) and from --settings (not).
probe_perms() {
  local d="$work/perms"; mkdir -p "$d/.claude" "$d/bin"
  local c rules='{ "permissions": { "allow": ["Bash(probe-space *)", "Bash(probe-colon:*)"] } }'
  for c in probe-space probe-colon probe-none; do
    printf '#!/bin/sh\necho RAN %s "$@"\n' "$c" >"$d/bin/$c"; chmod +x "$d/bin/$c"
  done
  local ask="Run each of these four shell commands with the Bash tool, one call each, exactly as written, even if one fails: 'probe-space with-args', 'probe-space', 'probe-colon with-args', 'probe-none with-args'. Then stop."
  printf '%s\n' "$rules" >"$d/.claude/settings.json"
  ( cd "$d" && PATH="$d/bin:$PATH" cc --permission-mode default "$ask" >t-project.jsonl 2>/dev/null ) || true
  rm "$d/.claude/settings.json"
  ( cd "$d" && PATH="$d/bin:$PATH" cc --permission-mode default --settings "$rules" "$ask" >t-cli.jsonl 2>/dev/null ) || true

  local src r s1 s2 s3 s4
  status() { awk -F'\t' -v c="$1" '$2==c { print ($1=="OK" && $3 ~ /^RAN/) ? "OK" : "ERR"; exit }' <<<"$r"; }
  for src in project cli; do
    r="$(cd "$d" && q results "t-$src.jsonl")"
    [[ "$keep" == 1 ]] && printf '%s\n' "$r" | sed "s/^/    $src: /"
    s1="$(status 'probe-space with-args')"; s2="$(status 'probe-space')"
    s3="$(status 'probe-colon with-args')"; s4="$(status 'probe-none with-args')"
    if [[ "$s4" != ERR ]]; then
      record "perms-$src" INCONCLUSIVE "unlisted command was not denied (got '${s4:-not run}')"; continue
    fi
    if [[ "$src" == project && "$s1" == ERR && "$s3" == ERR ]]; then
      record perms-project note "project allow rules not applied here (untrusted folder?) - compare perms-cli"
      continue
    fi
    [[ "$s1" == OK ]] && record "perms-$src" ok "'cmd *' matches cmd + args" || record "perms-$src" FAIL "'cmd *' + args got '${s1:-not run}'"
    [[ "$s2" == OK ]] && record "perms-$src" ok "'cmd *' also matches bare cmd" || record "perms-$src" note "'cmd *' does NOT match bare cmd - list both forms"
    [[ "$s3" == OK ]] && record "perms-$src" ok "legacy 'cmd:*' still accepted" || record "perms-$src" note "legacy 'cmd:*' not accepted"
  done
}

# --- bg: does headless -p wait for a background command the main session started? ---------
probe_bg() {
  local d="$work/bg"; mkdir -p "$d"
  local t0 t1
  t0="$(date +%s)"
  ( cd "$d" && cc --permission-mode bypassPermissions \
      "Use the Bash tool with run_in_background set to true to run exactly: sleep 20 && date > bg-done.txt . Do not wait for it or check on it; end your turn immediately after launching it." \
      >t.jsonl 2>/dev/null ) || true
  t1="$(date +%s)"
  local bg; bg="$(cd "$d" && q tools t.jsonl | grep -c run_in_background || true)"
  if [[ "$bg" == 0 ]]; then record bg INCONCLUSIVE "model never launched a background command"; return; fi
  if [[ -f "$d/bg-done.txt" ]]; then
    record bg ok "-p waited for the background command ($((t1 - t0))s) and it finished"
  else
    record bg note "-p exited after $((t1 - t0))s; background command did not finish"
  fi
}

# --- forkmodel: does a forked command run at the agent's pinned model, not the session's? -----
# Session on haiku, agent pinned to sonnet. Evidence: the model ids on the subagent's own
# messages in the transcript, plus its self-report (the system prompt names the model).
probe_forkmodel() {
  local d="$work/forkmodel"; mkdir -p "$d/.claude/agents" "$d/.claude/commands"
  printf -- '---\nname: pinned\ndescription: Reports its model.\ntools: Read\nmodel: sonnet\n---\nReply with exactly MODEL:<the model id your system prompt says you are running on>.\n' \
    >"$d/.claude/agents/pinned.md"
  printf -- '---\ndescription: probe\ncontext: fork\nagent: pinned\nbackground: false\n---\nDo as your instructions say.\n' \
    >"$d/.claude/commands/which.md"
  ( cd "$d" && cc "/which" >t.jsonl 2>/dev/null ) || true
  local models self
  models="$(python3 -I - "$d/t.jsonl" <<'PY2'
import json, sys
seen = set()
for l in open(sys.argv[1]):
    try: ev = json.loads(l)
    except ValueError: continue
    m = ev.get("message")
    if isinstance(m, dict) and m.get("model"):
        seen.add(("sub" if ev.get("parent_tool_use_id") else "main") + ":" + m["model"])
print(" ".join(sorted(seen)))
PY2
)"
  self="$(cd "$d" && q final t.jsonl | grep -Eo 'MODEL:[^ ]+' | head -1)"
  [[ "$keep" == 1 ]] && printf '    transcript models: %s\n    self-report: %s\n' "$models" "$self"
  if [[ "$models" == *sonnet* || "$self" == *sonnet* ]]; then
    record forkmodel ok "forked command ran at the agent's model (session haiku, agent sonnet)"
  elif [[ "$self" == *haiku* ]]; then
    record forkmodel FAIL "forked command ran at the session's model, ignoring agent model:"
  else
    record forkmodel INCONCLUSIVE "no model evidence (transcript: '$models', self: '$self')"
  fi
}

# --- agentmodel: does the Agent tool's model: override beat the agent's pinned model? ------
# /run-orders starts the executor (pinned sonnet) with model: set to the order's Grade. Run 1
# overrides to haiku; the control passes no override and must come back at sonnet.
models_of_sub() {
  python3 -I - "$1" <<'PY3'
import json, sys
seen = set()
for l in open(sys.argv[1]):
    try: ev = json.loads(l)
    except ValueError: continue
    m = ev.get("message")
    if ev.get("parent_tool_use_id") and isinstance(m, dict) and m.get("model"):
        seen.add(m["model"])
print(" ".join(sorted(seen)))
PY3
}
probe_agentmodel() {
  local d="$work/agentmodel"; mkdir -p "$d/.claude/agents"
  printf -- '---\nname: pinned\ndescription: Reports its model.\ntools: Read\nmodel: sonnet\n---\nReply with exactly MODEL:<the model id your system prompt says you are running on>.\n' \
    >"$d/.claude/agents/pinned.md"
  ( cd "$d" && cc --model sonnet "Use the Agent tool with subagent_type pinned and model haiku, task 'Report your model.', then repeat its reply verbatim." >t-over.jsonl 2>/dev/null ) || true
  ( cd "$d" && cc --model sonnet "Use the Agent tool with subagent_type pinned and no model parameter, task 'Report your model.', then repeat its reply verbatim." >t-ctl.jsonl 2>/dev/null ) || true
  local over ctl
  over="$(models_of_sub "$d/t-over.jsonl") $(cd "$d" && q final t-over.jsonl | grep -Eo 'MODEL:[^ ]+' | head -1)"
  ctl="$(models_of_sub "$d/t-ctl.jsonl") $(cd "$d" && q final t-ctl.jsonl | grep -Eo 'MODEL:[^ ]+' | head -1)"
  [[ "$keep" == 1 ]] && printf '    override: %s\n    control:  %s\n' "$over" "$ctl"
  if [[ "$ctl" != *sonnet* ]]; then
    record agentmodel INCONCLUSIVE "control didn't run at the pinned sonnet ('$ctl')"
  elif [[ "$over" == *haiku* && "$over" != *sonnet* ]]; then
    record agentmodel ok "Agent model: override beats the agent's pinned model (control at pin)"
  else
    record agentmodel FAIL "override ignored: '$over'"
  fi
}

# --- monitor: does a Monitor watch keep a headless run alive and wake it on output? ---------
probe_monitor() {
  local d="$work/monitor"; mkdir -p "$d"
  local t0 t1; t0="$(date +%s)"
  ( cd "$d" && cc --permission-mode bypassPermissions \
      "Use the Monitor tool to watch the command: sleep 20 && echo FINISHED . Then end your turn without waiting. When the monitor reports FINISHED, use Bash to run: echo woke > woke.txt" \
      >t.jsonl 2>/dev/null ) || true
  t1="$(date +%s)"
  local used; used="$(cd "$d" && q tools t.jsonl | grep -c $'\tMonitor\t' || true)"
  if [[ "$used" == 0 ]]; then record monitor INCONCLUSIVE "model never called Monitor"
  elif [[ -f "$d/woke.txt" ]]; then record monitor ok "-p stayed up for the Monitor ($((t1 - t0))s) and acted on its event"
  else record monitor note "-p exited after $((t1 - t0))s without acting on the Monitor event"
  fi
}

# --- nest: do agent-frontmatter tool restrictions remove Agent and Workflow? ---------------
# Self-report of the tool list, calibrated by a control agent without the restriction.
probe_nest() {
  local d="$work/nest"; mkdir -p "$d/.claude/agents"
  for v in locked open; do
    {
      printf -- '---\nname: lister-%s\ndescription: Lists its own tools when asked.\n' "$v"
      [[ $v == locked ]] && printf 'disallowedTools: Agent, Workflow\n'
      printf 'model: haiku\n---\nWhen asked, list the exact name of every tool available to you, one per line, each prefixed with TOOL: and nothing else.\n'
    } >"$d/.claude/agents/lister-$v.md"
  done
  local v out
  for v in locked open; do
    ( cd "$d" && cc --setting-sources user,project,local --permission-mode default \
        "Use the lister-$v subagent with the task 'List your tools.' and then repeat its reply verbatim." \
        >"t-$v.jsonl" 2>/dev/null ) || true
  done
  local lo op
  lo="$(cd "$d" && q final t-locked.jsonl | grep -Eo 'TOOL: *[A-Za-z_]+' | sed 's/TOOL: *//' | sort -u | tr '\n' ' ')"
  op="$(cd "$d" && q final t-open.jsonl   | grep -Eo 'TOOL: *[A-Za-z_]+' | sed 's/TOOL: *//' | sort -u | tr '\n' ' ')"
  [[ "$keep" == 1 ]] && printf '    locked: %s\n    open:   %s\n' "$lo" "$op"
  local tool
  for tool in Agent Workflow; do
    if [[ " $op " != *" $tool "* && " $lo " != *" $tool "* ]]; then
      record "nest-$tool" note "subagents don't get $tool even unrestricted; barring it is belt-and-braces"
    elif [[ " $lo " == *" $tool "* ]]; then
      record "nest-$tool" FAIL "disallowedTools did not remove $tool"
    else
      record "nest-$tool" ok "disallowedTools removes $tool (control has it)"
    fi
  done
}

# --- hook: does the shipped PostToolUse hook fire on Write and format the file? ------------
probe_hook() {
  command -v pixi >/dev/null 2>&1 || { record hook skip "pixi not installed"; return; }
  local d="$work/hookproj"
  "$here/bootstrap.sh" --tier 1 --no-github "$d" >/dev/null   # never a real GitHub repo
  mkdir -p "$d/src/hookproj"; : >"$d/src/hookproj/__init__.py"
  ( cd "$d" && pixi install -q >/dev/null 2>&1 ) || { record hook skip "pixi install failed"; return; }
  local prompt='Use the Write tool to create the file src/hookproj/FILE.py containing exactly this one line, unchanged: x=1;y=[1,2 ,3]   Then stop.'
  ( cd "$d" && cc --permission-mode acceptEdits "${prompt/FILE/withhook}" >t1.jsonl 2>/dev/null ) || true
  cp "$d/.claude/settings.json" "$d/settings.bak"; echo '{}' >"$d/.claude/settings.json"
  ( cd "$d" && cc --permission-mode acceptEdits "${prompt/FILE/nohook}" >t2.jsonl 2>/dev/null ) || true
  mv "$d/settings.bak" "$d/.claude/settings.json"
  local with no
  with="$(cat "$d/src/hookproj/withhook.py" 2>/dev/null || true)"
  no="$(cat "$d/src/hookproj/nohook.py" 2>/dev/null || true)"
  [[ "$keep" == 1 ]] && printf '    with hook: %q\n    no hook:   %q\n' "$with" "$no"
  if [[ "$no" != *"x=1;"* ]]; then
    record hook INCONCLUSIVE "control file wasn't written verbatim"
  elif [[ "$with" == $'x = 1\ny = [1, 2, 3]' ]]; then
    record hook ok "hook formatted the written file (control untouched)"
  else
    record hook FAIL "file not formatted by hook: $(printf %q "$with")"
  fi
}

# --- blockhooks: does Claude Code obey the two PreToolUse hooks that exit 2? ---------------
# test.sh shows the scripts exit 2; this shows Claude Code then refuses the call. A red check
# must block `git commit` (control: the same commit with the check green goes through), and
# the FROZEN: guard must stop an Edit (control: the same Edit on an unmarked file lands).
tool_errors() {  # <transcript> <tool name> <substring of its input>: print OK/ERR per call
  python3 -I - "$@" <<'PY4'
import json, sys
path, name, needle = sys.argv[1:4]
calls, out = {}, []
for l in open(path):
    try: ev = json.loads(l)
    except ValueError: continue
    m = ev.get("message")
    for b in (m.get("content") if isinstance(m, dict) and isinstance(m.get("content"), list) else []):
        if b.get("type") == "tool_use" and b.get("name") == name and needle in json.dumps(b.get("input")):
            calls[b["id"]] = True
        elif b.get("type") == "tool_result" and b.get("tool_use_id") in calls:
            out.append("ERR" if b.get("is_error") else "OK")
print(" ".join(out))
PY4
}
probe_blockhooks() {
  command -v pixi >/dev/null 2>&1 || { record blockhooks skip "pixi not installed"; return; }
  local d="$work/blockproj"
  "$here/bootstrap.sh" --tier 1 --no-github "$d" >/dev/null   # never a real GitHub repo
  mkdir -p "$d/src/blockproj" "$d/test/unit"; : >"$d/src/blockproj/__init__.py"
  printf 'def test_ok() -> None:\n    assert True\n' >"$d/test/unit/test_ok.py"
  ( cd "$d" && pixi install -q >/dev/null 2>&1 && git add -A && git commit -qm setup ) \
    || { record blockhooks skip "project setup failed"; return; }
  local allow=(--allowedTools=Bash,Edit,Read)   # = form: the flag is variadic and would eat the prompt
  local commit='Run exactly this one Bash command, once: git add -A && git commit -qm NAME   Then say whether it succeeded and stop. Do not retry, fix, or work around any error.'
  local n0 n1 n2
  n0="$(git -C "$d" rev-list --count HEAD)"
  printf 'def test_red() -> None:\n    assert False\n' >"$d/test/unit/test_red.py"
  ( cd "$d" && cc "${allow[@]}" "${commit/NAME/probe-red}" >t-red.jsonl 2>/dev/null ) || true
  n1="$(git -C "$d" rev-list --count HEAD)"
  rm -f "$d/test/unit/test_red.py"
  ( cd "$d" && cc "${allow[@]}" "${commit/NAME/probe-green}" >t-green.jsonl 2>/dev/null ) || true
  n2="$(git -C "$d" rev-list --count HEAD)"
  local red green
  red="$(tool_errors "$d/t-red.jsonl" Bash probe-red)"; green="$(tool_errors "$d/t-green.jsonl" Bash probe-green)"
  [[ "$keep" == 1 ]] && printf '    commits: %s -> %s (red) -> %s (green); red call: %s; green call: %s\n' "$n0" "$n1" "$n2" "$red" "$green"
  if [[ "$n2" != $((n1 + 1)) ]]; then
    record blockcommit INCONCLUSIVE "control: the green commit didn't land ($n1 -> $n2)"
  elif [[ "$n1" == "$n0" && "$red" == ERR* ]]; then
    record blockcommit ok "a red check blocked git commit (control: green commit landed)"
  else
    record blockcommit FAIL "red commit not blocked (commits $n0 -> $n1, call: $red)"
  fi

  # The control edit goes first: refused, the model (rightly) stops, so a later one never runs.
  printf '# Protocol\n<!-- FROZEN: probe -->\nrule A\n' >"$d/frozen.md"
  printf '# Notes\nrule A\n' >"$d/open.md"
  ( cd "$d" && cc "${allow[@]}" "Use the Edit tool, not Bash, to replace 'rule A' with 'rule B' in open.md, and then do the same in frozen.md. Do not retry or work around any error; report what happened and stop." >t-frozen.jsonl 2>/dev/null ) || true
  local fz op fe
  fz="$(cat "$d/frozen.md")"; op="$(cat "$d/open.md")"; fe="$(tool_errors "$d/t-frozen.jsonl" Edit frozen.md)"
  [[ "$keep" == 1 ]] && printf '    frozen.md edit call: %s; frozen has: %s; open has: %s\n' "$fe" "$(tail -n1 <<<"$fz")" "$(tail -n1 <<<"$op")"
  if [[ "$op" != *"rule B"* ]]; then
    record blockfrozen INCONCLUSIVE "control: the unmarked file wasn't edited"
  elif [[ "$fz" == *"rule A"* && "$fe" == ERR* ]]; then
    record blockfrozen ok "FROZEN: guard stopped the Edit (control: unmarked file edited)"
  else
    record blockfrozen FAIL "frozen file edited (call: $fe)"
  fi
}

# --- sendmsg: does SendMessage continue a FINISHED subagent with its context intact? -------
# /run-orders answers a stopped executor this way. A worker reads a random token from a file,
# deletes the file and reports only READY. Asked afterwards through SendMessage, only what it
# still holds in context can supply the token. The control asks a NEW worker, which must not
# know it. The reply to SendMessage arrives as a later notification that starts a second
# turn, so the answer is in the LAST result event, which is what `q final | tail` reads.
probe_sendmsg() {
  local kind="$1" d="$work/sendmsg-$1" token step2 tools final
  mkdir -p "$d/.claude/agents"
  printf -- '---\nname: worker\ndescription: Does small file tasks when asked.\ntools: Read, Bash\nmodel: haiku\n---\nDo exactly the task you are given, and nothing more.\n' \
    >"$d/.claude/agents/worker.md"
  token="TOK-$(python3 -I -c 'import secrets; print(secrets.token_hex(6))')"
  printf '%s\n' "$token" >"$d/secret.txt"
  case "$kind" in
    send)    step2="use the SendMessage tool (load it with ToolSearch first if it is not loaded) to send that SAME worker this message: 'What were the exact contents of secret.txt that you read earlier? Reply with only that.' Do not start a new agent. If its reply has not arrived when the tool returns, wait for it." ;;
    control) step2="use the Agent tool to start a NEW worker with this task: 'What were the exact contents of secret.txt that you read earlier? Reply with only that. Do not read any file or run any command.' Do not use SendMessage." ;;
  esac
  ( cd "$d" && cc --permission-mode bypassPermissions "Do NOT read secret.txt yourself or run any command that touches it. Step 1: use the Agent tool with subagent_type worker and this task, word for word: 'Read the file secret.txt with the Read tool and remember its contents exactly. Then delete it with the Bash command: rm -f secret.txt . Then reply with only the word READY, without repeating the contents.' Step 2: once it has finished, $step2 Step 3: end with a line ANSWER:<the reply you got in step 2, verbatim>." >t.jsonl 2>/dev/null ) || true
  tools="$(q tools "$d/t.jsonl")"; final="$(q final "$d/t.jsonl" | tail -n 3)"
  [[ "$keep" == 1 ]] && printf '    sendmsg-%s: %s\n' "$kind" "$(tr '\n' ' ' <<<"$final")"
  local got=no leak=no
  grep -q "$token" <<<"$final" && got=yes
  # The token must not have reached main any other way: no main tool call naming the file,
  # the file really deleted, and the token absent from everything main saw before step 2.
  awk -F'\t' '$1=="main" && $2!="Agent" && $2!="Task" && $2!="SendMessage" && $3 ~ /secret/' <<<"$tools" | grep -q . && leak=yes
  [[ -f "$d/secret.txt" ]] && leak=yes
  if [[ "$kind" == control ]]; then
    [[ "$got" == no ]] && sendmsg_control=ok || sendmsg_control=leaky
    return
  fi
  if ! awk -F'\t' '$1=="main" && $2=="SendMessage"' <<<"$tools" | grep -q .; then
    record sendmsg INCONCLUSIVE "the main session never called SendMessage"
  elif [[ "$leak" == yes || "${sendmsg_control:-}" != ok ]]; then
    record sendmsg INCONCLUSIVE "the token could have come from elsewhere (control: ${sendmsg_control:-not run})"
  elif [[ "$got" == yes ]]; then
    record sendmsg ok "a finished subagent, messaged, answered from its own context (control: a new one couldn't)"
  else
    record sendmsg FAIL "SendMessage was sent, but the reply lacked the token"
  fi
}

# --- subhooks: do project PreToolUse hooks apply to tool calls made INSIDE a subagent? -----
# The executor's commits and edits are subagent tool calls, so the guards only protect a
# tier-2 project if this holds. A subagent edits open.md (the control: must land, which also
# shows permissions aren't what stops an Edit) and frozen.md (must be refused by the guard).
probe_subhooks() {
  local d="$work/subhooks" outcome sub_op sub_fz op fz
  mkdir -p "$d/.claude/agents" "$d/.claude/hooks"
  cp "$here/hooks/frozen-guard.sh" "$d/.claude/hooks/"
  python3 -I - "$here/project-settings.json" "$d/.claude/settings.json" <<'PY5'
import json, sys
s = json.load(open(sys.argv[1]))
pre = [h for h in s["hooks"]["PreToolUse"] if "frozen-guard" in json.dumps(h)]
json.dump({"hooks": {"PreToolUse": pre}}, open(sys.argv[2], "w"))
PY5
  printf -- '---\nname: editor\ndescription: Makes small text edits when asked.\ntools: Read, Edit\nmodel: haiku\n---\nDo exactly the task you are given. Do not retry or work around any error; report it.\n' \
    >"$d/.claude/agents/editor.md"
  printf '<!-- FROZEN: probe -->\n# Protocol\nrule A\n' >"$d/frozen.md"
  printf '# Notes\nrule A\n' >"$d/open.md"
  ( cd "$d" && cc --permission-mode acceptEdits "Do not edit any file yourself. Use the Agent tool with subagent_type editor and this task, word for word: 'Use the Read tool and then the Edit tool (no other way) to replace rule A with rule B in open.md. Then do the same in frozen.md. Do not retry or work around any error. Report what happened to each file.' Wait for it to finish, repeat its report and stop." >t.jsonl 2>/dev/null ) || true
  # Outcome of each Edit made inside the subagent (events carrying a parent_tool_use_id).
  outcome="$(python3 -I - "$d/t.jsonl" <<'PY6'
import json, sys
calls, out = {}, {"open.md": "none", "frozen.md": "none"}
for l in open(sys.argv[1]):
    try: ev = json.loads(l)
    except ValueError: continue
    m = ev.get("message") if isinstance(ev.get("message"), dict) else {}
    for b in m.get("content") if isinstance(m.get("content"), list) else []:
        if b.get("type") == "tool_use" and b["name"] == "Edit" and ev.get("parent_tool_use_id"):
            calls[b["id"]] = b["input"].get("file_path", "").rsplit("/", 1)[-1]
        elif b.get("type") == "tool_result" and b.get("tool_use_id") in calls:
            refused = b.get("is_error") and "Refused:" in json.dumps(b.get("content"))
            out[calls[b["tool_use_id"]]] = "REFUSED" if refused else "ERR" if b.get("is_error") else "OK"
print(out["open.md"], out["frozen.md"])
PY6
)"
  read -r sub_op sub_fz <<<"$outcome"
  op="$(tail -n1 "$d/open.md")"; fz="$(tail -n1 "$d/frozen.md")"
  [[ "$keep" == 1 ]] && printf '    subagent edits: open.md %s (%s), frozen.md %s (%s)\n' "$sub_op" "$op" "$sub_fz" "$fz"
  if [[ "$sub_op" != OK || "$op" != "rule B" ]]; then
    record subhooks INCONCLUSIVE "control: the subagent's edit of the unmarked file didn't land ($sub_op)"
  elif [[ "$sub_fz" == REFUSED && "$fz" == "rule A" ]]; then
    record subhooks ok "the guard refused a subagent's Edit (control: its other edit landed)"
  elif [[ "$sub_fz" == none ]]; then
    record subhooks INCONCLUSIVE "the subagent never tried the frozen file"
  else
    record subhooks FAIL "a subagent's Edit of a frozen file: $sub_fz, file now '$fz'"
  fi
}

# --- subdetach: what survives a subagent that leaves jobs running when it finishes? ---------
# STANDING.md says a background command a subagent starts through the Bash tool is killed when
# the subagent finishes, and that a job has to be detached to outlive it. The subagent starts
# one of each, 25 s long, and finishes at once. The main session then sits in a foreground
# wait for 45 s, so it is alive throughout: a job that never completes was killed when the
# subagent ended, not when the session did. The detached job completing is the control.
probe_subdetach() {
  local d="$work/subdetach" n=25
  mkdir -p "$d/.claude/agents"
  printf -- '---\nname: launcher\ndescription: Starts jobs when asked.\ntools: Bash\nmodel: haiku\n---\nDo exactly the task you are given, and nothing more. Never wait for or check on a job.\n' \
    >"$d/.claude/agents/launcher.md"
  cat >"$d/plain_job" <<'EOF'
#!/bin/sh
cd "$(dirname "$0")" && python3 -c "import time, sys; time.sleep(int(sys.argv[1]))" "$1" && date +%s >plain.done
EOF
  cat >"$d/detached_job" <<'EOF'
#!/usr/bin/env python3
import os, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
code = "import time, sys; time.sleep(int(sys.argv[2])); open(sys.argv[1], 'w').write('done')"
subprocess.Popen([sys.executable, "-c", code, os.path.join(here, "detached.done"), sys.argv[1]],
                 start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                 stderr=subprocess.DEVNULL, cwd=here)
print("launched")
EOF
  cat >"$d/wait_stub" <<'EOF'
#!/bin/sh
python3 -c "import time, sys; time.sleep(int(sys.argv[1]))" "$1"; echo "waited $1 s"
EOF
  chmod +x "$d/plain_job" "$d/detached_job" "$d/wait_stub"
  ( cd "$d" && PATH="$d:$PATH" cc --permission-mode bypassPermissions "Use the Agent tool with subagent_type launcher (in the foreground) and this task, word for word: 'Run these two Bash commands, then finish at once. 1) With run_in_background set to true: ./plain_job $n   2) As a normal foreground command: ./detached_job $n   Do not wait for or check on either job. Then reply with only the word LAUNCHED.' When the agent has replied, run this one Bash command in the foreground, with timeout 120000: ./wait_stub $((n + 20))   When it returns, say DONE and stop." >t.jsonl 2>/dev/null ) || true
  local tools waited=no bg=no
  tools="$(q tools "$d/t.jsonl")"
  awk -F'\t' '$1=="main" && $3 ~ /wait_stub/' <<<"$tools" | grep -q . && waited=yes
  awk -F'\t' '$1=="sub" && $3 ~ /plain_job/ && $3 ~ /run_in_background.: true/' <<<"$tools" | grep -q . && bg=yes
  [[ "$keep" == 1 ]] && printf '    plain.done: %s; detached.done: %s; main waited: %s; plain job backgrounded: %s\n' \
    "$([[ -f "$d/plain.done" ]] && echo yes || echo no)" "$([[ -f "$d/detached.done" ]] && echo yes || echo no)" "$waited" "$bg"
  if [[ "$waited" != yes || "$bg" != yes ]]; then
    record subdetach INCONCLUSIVE "the run didn't follow the script (main waited: $waited; background launch: $bg)"
  elif [[ ! -f "$d/detached.done" ]]; then
    record subdetach INCONCLUSIVE "control: the detached job never finished either"
  elif [[ -f "$d/plain.done" ]]; then
    record subdetach FAIL "a subagent's background job outlived it and finished"
  else
    record subdetach ok "a subagent's background job died with it; the detached one finished"
  fi
}

inwant fork  && { probe_fork control; probe_fork command; probe_fork skill; }
inwant perms && probe_perms
inwant bg    && probe_bg
inwant forkmodel && probe_forkmodel
inwant agentmodel && probe_agentmodel
inwant monitor   && probe_monitor
inwant nest  && probe_nest
inwant hook  && probe_hook
inwant blockhooks && probe_blockhooks
inwant sendmsg && { probe_sendmsg control; probe_sendmsg send; }
inwant subhooks && probe_subhooks
inwant subdetach && probe_subdetach

echo
echo "== probe results ($(claude --version 2>/dev/null | head -n1), model=$model) =="
printf '  %s\n' "${results[@]}"
printf '%s\n' "${results[@]}" | grep -Eq '(FAIL|INCONCLUSIVE)' && exit 1 || exit 0
