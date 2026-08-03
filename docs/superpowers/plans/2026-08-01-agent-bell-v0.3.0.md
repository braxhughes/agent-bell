# agent-bell v0.3.0 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give agent-bell a config file that works on every surface, per-project sounds, a log of every ring, an HTML report built from that log, and the first test suite the project has ever had — macOS only.

**Architecture:** Shared logic moves into `lib/agent-bell-lib.zsh`, sourced by both `bin/agent-bell` and `bin/agent-bell-hook`. The hook stays pure zsh with no subprocess except the audio player, so it adds no measurable latency and cannot fail loudly. The CLI keeps its existing python3 heredoc for JSON settings surgery and gains one more for HTML report generation. Tests are plain zsh against a throwaway `HOME`.

**Tech Stack:** zsh (macOS system shell), python3 (macOS system python, CLI only), `afplay`, GitHub Actions on `macos-latest`.

## Global Constraints

- **macOS only.** The `paplay`/`aplay` branches leave the docs and the support promise, but the hook's "no player found → exit 0 silently" path stays, so Linux is a clean no-op. (Spec §3)
- **The hook may never fail loudly.** Every path exits 0 with empty stdout and empty stderr. This includes config parse errors, unwritable logs, and missing lib files. (Spec §5.2, §9)
- **The hook spawns no subprocess except the audio player.** JSON field extraction is pure zsh parameter expansion — no python3, no `jq`, no `sed`. This supersedes the spec's §4.4 note about a python3 fast path.
- **The config file is parsed, never sourced.** No `eval`, no `source`, values used as data only. (Spec §4.1)
- **Precedence is env var → config file → built-in default**, everywhere, with no exceptions. (Spec §4.2)
- **Defaults:** `needs_you = Ping`, `done = Glass`, `volume = 0.4`, `log = on`, `silence_when_env` empty.
- **Paths:** config `~/.agent-bell.conf` (`AGENT_BELL_CONF`), log `~/.agent-bell.log` (`AGENT_BELL_LOG`), mute flag `~/.agent-bell-off` (`AGENT_BELL_FLAG`).
- **Version 0.3.0** in `.claude-plugin/plugin.json`, tagged `v0.3.0`.
- Run `scan` before every commit. Never force-push, never rewrite history.

## File Structure

| File | Responsibility |
|---|---|
| `lib/agent-bell-lib.zsh` | **New.** Config parsing, sound resolution, project detection, log append. Pure functions, no side effects at source time. |
| `bin/agent-bell-hook` | **Modify.** Ring decision + play + log. Sources the lib, degrades to built-in defaults if the lib is missing. |
| `bin/agent-bell` | **Modify.** CLI. Gains `sounds`, `set`, `log`, `report`; `status` gains two sections. |
| `test/run.sh` | **New.** Whole suite, one command, sandboxed `HOME`. |
| `test/lib.zsh` | **New.** Assertion helpers and sandbox setup. |
| `.github/workflows/test.yml` | **New.** `macos-latest`, runs `test/run.sh`. |
| `agent_docs/log.md` | **New.** Session handoff log. |
| `CLAUDE.md` | **New.** Repo-specific agent instructions. |
| `README.md` | **Modify.** macOS-only, config file, new commands, log disclosure. |

---

### Task 0: Capture what the hook actually receives

No shipped code. This spike answers two questions the rest of the plan depends on: do `AGENT_BELL_*` env vars reach the hook on each surface, and what does the hook-input JSON contain.

**Files:**
- Create: `/tmp/ab-probe/probe.zsh` (throwaway, never committed)

- [ ] **Step 1: Write the probe**

```zsh
#!/bin/zsh
# Throwaway. Dumps everything the hook can see.
out="/tmp/ab-probe/capture-$$-$(date +%s).txt"
mkdir -p /tmp/ab-probe
{
  print "=== argv: $@"
  print "=== pwd: $PWD"
  print "=== env ==="
  env | sort
  print "=== stdin ==="
  [[ -t 0 ]] && print "(stdin is a tty — nothing piped)" || cat
} > "$out" 2>&1
exit 0
```

- [ ] **Step 2: Wire it temporarily**

Back up first, then point one config dir's hooks at the probe:

```bash
cp ~/.claude/settings.json ~/.claude/settings.json.probe-bak
chmod +x /tmp/ab-probe/probe.zsh
```

Edit `~/.claude/settings.json` so both the `Notification` and `Stop` commands read `/tmp/ab-probe/probe.zsh done`.

- [ ] **Step 3: Trigger a ring on all three surfaces**

Start a session and let it stop in: a plain terminal, Cursor, and the Claude Code desktop app. Each produces a capture file.

- [ ] **Step 4: Read the captures and record the findings**

```bash
ls -la /tmp/ab-probe/ && grep -l . /tmp/ab-probe/capture-*.txt | head
grep -c AGENT_BELL /tmp/ab-probe/capture-*.txt
grep -A2 '=== stdin' /tmp/ab-probe/capture-*.txt
```

Write the answers into `docs/superpowers/specs/2026-08-01-agent-bell-v0.3.0-design.md` under a new "Task 0 findings" section: the exact JSON field holding the working directory, and per-surface whether `AGENT_BELL_*` survived. **If the JSON field is not named `cwd`, update Task 4 Step 3 before implementing it.**

- [ ] **Step 5: Restore and commit the findings**

```bash
mv ~/.claude/settings.json.probe-bak ~/.claude/settings.json
rm -rf /tmp/ab-probe
scan && git add docs/superpowers/specs/ && git commit -m "docs: record task 0 hook-input findings"
```

---

### Task 1: Test harness + lock in today's install behavior

Characterization tests first: prove the current behavior, so later refactors can't silently change it.

**Files:**
- Create: `test/lib.zsh`, `test/run.sh`

**Interfaces:**
- Produces: `sandbox()`, `assert_eq <actual> <expected> <desc>`, `assert_ok <desc>`, `assert_empty <string> <desc>`, `summary()` — used by every later task.

- [ ] **Step 1: Write the harness**

`test/lib.zsh`:

```zsh
# Assertion helpers. Note: PASS=$((PASS+1)) not ((PASS++)) — the latter
# returns status 1 when the value was 0, which trips err_return.
typeset -g PASS=0 FAIL=0 REPO="${0:A:h:h}"

ok()   { print "  ok   $1"; PASS=$((PASS+1)) }
nope() { print "  FAIL $1"; FAIL=$((FAIL+1)) }

assert_eq() {
  if [[ "$1" == "$2" ]]; then ok "$3"
  else nope "$3"; print "       expected: [$2]"; print "       actual:   [$1]"; fi
}
assert_contains() {
  if [[ "$1" == *"$2"* ]]; then ok "$3"
  else nope "$3"; print "       [$1] does not contain [$2]"; fi
}
assert_empty() {
  if [[ -z "$1" ]]; then ok "$2"
  else nope "$2"; print "       expected empty, got: [$1]"; fi
}
assert_status() {
  if [[ "$1" == "$2" ]]; then ok "$3"
  else nope "$3"; print "       expected exit $2, got $1"; fi
}

sandbox() {
  SB="$(mktemp -d)"
  export HOME="$SB"
  export AGENT_BELL_FLAG="$SB/.agent-bell-off"
  export AGENT_BELL_CONF="$SB/.agent-bell.conf"
  export AGENT_BELL_LOG="$SB/.agent-bell.log"
  unset AGENT_BELL_NEEDS_YOU AGENT_BELL_DONE AGENT_BELL_VOLUME
  mkdir -p "$SB/.claude"
}

summary() {
  print ""
  print "  $PASS passed, $FAIL failed"
  (( FAIL == 0 ))
}
```

- [ ] **Step 2: Write the first failing tests**

`test/run.sh`:

```zsh
#!/bin/zsh
emulate -L zsh
source "${0:A:h}/lib.zsh"
BELL="$REPO/bin/agent-bell"
HOOK="$REPO/bin/agent-bell-hook"

print "install/uninstall"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
wired=$(python3 -c "
import json;h=json.load(open('$SB/.claude/settings.json'))['hooks']
print(sum(1 for e in h.get('Notification',[])+h.get('Stop',[]) for x in e['hooks'] if 'agent-bell-hook' in x['command']))")
assert_eq "$wired" "2" "install wires both events"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
"$BELL" install "$SB/.claude" >/dev/null
wired=$(python3 -c "
import json;h=json.load(open('$SB/.claude/settings.json'))['hooks']
print(sum(1 for e in h.get('Notification',[])+h.get('Stop',[]) for x in e['hooks'] if 'agent-bell-hook' in x['command']))")
assert_eq "$wired" "2" "install is idempotent"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
"$BELL" uninstall "$SB/.claude" >/dev/null
left=$(python3 -c "
import json;print(json.load(open('$SB/.claude/settings.json')).get('hooks',{}))")
assert_eq "$left" "{}" "uninstall removes all wiring"

sandbox
print '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo mine"}]}]},"model":"opus"}' > "$SB/.claude/settings.json"
"$BELL" install "$SB/.claude" >/dev/null
"$BELL" uninstall "$SB/.claude" >/dev/null
kept=$(python3 -c "
import json;c=json.load(open('$SB/.claude/settings.json'))
print(c['hooks']['Stop'][0]['hooks'][0]['command'], c['model'])")
assert_eq "$kept" "echo mine opus" "foreign hooks and other keys survive"

sandbox
print '{"model":"opus"}' > "$SB/.claude/settings.json"
"$BELL" install "$SB/.claude" >/dev/null
[[ -f "$SB/.claude/settings.json.agent-bell-bak" ]] && ok "backup created" || nope "backup created"

summary
```

- [ ] **Step 3: Run it and confirm every test passes**

```bash
chmod +x test/run.sh && ./test/run.sh
```

Expected: `5 passed, 0 failed`. These describe behavior that already exists — if any fail, the current code has a bug and that is a finding to report before continuing.

- [ ] **Step 4: Commit**

```bash
scan && git add test/ && git commit -m "test: characterize install/uninstall behavior"
```

---

### Task 2: Abort on unparseable settings.json

**Files:**
- Modify: `bin/agent-bell` (the `install|uninstall` python heredoc)
- Test: `test/run.sh`

- [ ] **Step 1: Write the failing test**

Append to `test/run.sh` before `summary`:

```zsh
print "malformed settings"

sandbox
print '{"model": "opus", BROKEN' > "$SB/.claude/settings.json"
before=$(shasum "$SB/.claude/settings.json" | cut -d' ' -f1)
err=$("$BELL" install "$SB/.claude" 2>&1); status=$?
after=$(shasum "$SB/.claude/settings.json" | cut -d' ' -f1)
assert_status "$status" "1" "malformed settings.json exits non-zero"
assert_eq "$before" "$after" "malformed settings.json is left byte-identical"
assert_contains "$err" "could not be parsed" "error names the problem"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
[[ -f "$SB/.claude/settings.json" ]] && ok "missing settings.json is created" || nope "missing settings.json is created"
```

- [ ] **Step 2: Run to verify it fails**

```bash
./test/run.sh
```

Expected: three FAILs — install currently exits 0 and overwrites the file.

- [ ] **Step 3: Implement**

In `bin/agent-bell`, replace the bare try/except in the install heredoc:

```python
try:
    cfg = json.load(open(path))
except FileNotFoundError:
    cfg = {}                      # first install — correct
except Exception as e:
    sys.stderr.write(
        "agent-bell: %s could not be parsed as JSON (%s).\n"
        "            Refusing to touch it — fix the file and re-run.\n" % (path, e))
    raise SystemExit(1)
```

The zsh `case` branch must propagate the failure — after the heredoc, add:

```zsh
      if (( $? != 0 )); then
        print -u2 "agent-bell: $mode aborted."
        return 1
      fi
```

- [ ] **Step 4: Run to verify it passes**

```bash
./test/run.sh
```

Expected: `9 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
scan && git add bin/agent-bell test/run.sh && git commit -m "fix: refuse to overwrite an unparseable settings.json"
```

---

### Task 3: The config library

**Files:**
- Create: `lib/agent-bell-lib.zsh`
- Test: `test/run.sh`

**Interfaces:**
- Produces:
  - `ab_load_conf()` — populates global assoc array `AB_CONF`. Always returns 0.
  - `ab_get <key> <default>` — prints config value or default.
  - `ab_sound <needs_you|done> [project]` — prints a resolved absolute sound path, applying env → project → global → default.
  - `ab_resolve <name-or-path>` — prints `/System/Library/Sounds/<name>.aiff` for a bare name that exists there, else the input unchanged.

- [ ] **Step 1: Write the failing tests**

Append to `test/run.sh`:

```zsh
print "config"

sandbox
source "$REPO/lib/agent-bell-lib.zsh"
print 'needs_you = Tink\ndone=Hero\nvolume = 0.9\n# done = Ignored\nbad line here\n' > "$AGENT_BELL_CONF"
ab_load_conf
assert_eq "$(ab_get needs_you Ping)" "Tink" "reads a spaced key = value"
assert_eq "$(ab_get done Glass)" "Hero" "reads an unspaced key=value"
assert_eq "$(ab_get volume 0.4)" "0.9" "reads volume"
assert_eq "$(ab_get missing_key fallback)" "fallback" "falls back for absent keys"

assert_eq "$(ab_resolve Hero)" "/System/Library/Sounds/Hero.aiff" "bare name resolves to system sound"
assert_eq "$(ab_resolve /tmp/x.aiff)" "/tmp/x.aiff" "absolute path passes through"
assert_eq "$(ab_resolve Nonexistent)" "Nonexistent" "unknown bare name passes through"

assert_eq "$(ab_sound done)" "/System/Library/Sounds/Hero.aiff" "config file sets the sound"
AGENT_BELL_DONE=/System/Library/Sounds/Funk.aiff
assert_eq "$(ab_sound done)" "/System/Library/Sounds/Funk.aiff" "env beats config file"
unset AGENT_BELL_DONE

sandbox
source "$REPO/lib/agent-bell-lib.zsh"
ab_load_conf
assert_eq "$(ab_sound needs_you)" "/System/Library/Sounds/Ping.aiff" "default needs_you with no config"
assert_eq "$(ab_sound done)" "/System/Library/Sounds/Glass.aiff" "default done with no config"

sandbox
source "$REPO/lib/agent-bell-lib.zsh"
print 'evil = $(touch '"$SB"'/pwned)\n' > "$AGENT_BELL_CONF"
ab_load_conf
[[ -f "$SB/pwned" ]] && nope "config values are not executed" || ok "config values are not executed"
```

- [ ] **Step 2: Run to verify it fails**

```bash
./test/run.sh
```

Expected: FAIL — `lib/agent-bell-lib.zsh` does not exist.

- [ ] **Step 3: Implement the library**

```zsh
# lib/agent-bell-lib.zsh — shared by bin/agent-bell and bin/agent-bell-hook.
#
# Pure functions. Sourcing this file must have no side effects beyond
# defining them, because the hook sources it on every ring.
#
# MIT licensed.

typeset -gA AB_CONF

AB_SOUND_DIR="/System/Library/Sounds"

# Read ~/.agent-bell.conf into AB_CONF. Parsed, never sourced: a config file
# is data, and sourcing it would execute whatever is inside.
ab_load_conf() {
  setopt local_options extended_glob
  local f="${AGENT_BELL_CONF:-$HOME/.agent-bell.conf}"
  [[ -r "$f" ]] || return 0
  local line key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%\#*}"
    [[ "$line" == *=* ]] || continue
    key="${line%%=*}"
    val="${line#*=}"
    key="${key//[[:space:]]/}"
    val="${val##[[:space:]]##}"
    val="${val%%[[:space:]]##}"
    [[ "$key" == [a-z_][a-z0-9_.-]# ]] || continue
    [[ -n "$val" ]] && AB_CONF[$key]="$val"
  done < "$f"
  return 0
}

ab_get() { print -r -- "${AB_CONF[$1]:-$2}" }

# A bare name means a macOS system sound; anything else is used as given.
ab_resolve() {
  if [[ "$1" != /* && -r "$AB_SOUND_DIR/$1.aiff" ]]; then
    print -r -- "$AB_SOUND_DIR/$1.aiff"
  else
    print -r -- "$1"
  fi
}

# env → project override → global config → built-in default
ab_sound() {
  local event="$1" project="$2" v env_v
  case "$event" in
    needs_you) env_v="${AGENT_BELL_NEEDS_YOU:-}"; v="Ping"  ;;
    done)      env_v="${AGENT_BELL_DONE:-}";      v="Glass" ;;
  esac
  [[ -n "${AB_CONF[$event]:-}" ]] && v="${AB_CONF[$event]}"
  [[ -n "$project" && -n "${AB_CONF[project.$project.$event]:-}" ]] \
    && v="${AB_CONF[project.$project.$event]}"
  [[ -n "$env_v" ]] && v="$env_v"
  ab_resolve "$v"
}
```

- [ ] **Step 4: Run to verify it passes**

```bash
./test/run.sh
```

Expected: `21 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
scan && git add lib/ test/run.sh && git commit -m "feat: config file, parsed rather than sourced"
```

---

### Task 4: Hook reads the config, and silence_when_env

**Files:**
- Modify: `bin/agent-bell-hook`
- Test: `test/run.sh`

**Interfaces:**
- Consumes: `ab_load_conf`, `ab_sound`, `ab_get` from Task 3.
- Produces: `AB_CWD` — the session working directory the hook determined, used by Task 5.

- [ ] **Step 1: Write the failing tests**

The hook must be silent and exit 0 in every opt-out path, so the tests assert on captured output, exit status, and the absence of a played sound. A fake `afplay` on `PATH` records what would have played.

```zsh
print "hook"

fake_player() {   # creates a PATH shim that records its arguments
  mkdir -p "$SB/fakebin"
  print '#!/bin/zsh\nprint -r -- "$@" >> '"$SB"'/played.txt' > "$SB/fakebin/afplay"
  chmod +x "$SB/fakebin/afplay"
  export PATH="$SB/fakebin:$PATH"
  export AGENT_BELL_PLAYER="$SB/fakebin/afplay"
}

sandbox; fake_player
out=$("$HOOK" done 2>&1 </dev/null); status=$?
sleep 0.3
assert_status "$status" "0" "hook exits 0"
assert_empty "$out" "hook prints nothing"
assert_contains "$(cat $SB/played.txt)" "Glass.aiff" "hook plays the default done sound"

sandbox; fake_player
: > "$AGENT_BELL_FLAG"
out=$("$HOOK" done 2>&1 </dev/null); status=$?
sleep 0.3
assert_status "$status" "0" "muted hook exits 0"
assert_empty "$out" "muted hook prints nothing"
[[ -f "$SB/played.txt" ]] && nope "muted hook plays nothing" || ok "muted hook plays nothing"

sandbox; fake_player
out=$("$HOOK" bogus-argument 2>&1 </dev/null); status=$?
assert_status "$status" "0" "unknown argument exits 0"
assert_empty "$out" "unknown argument prints nothing"

sandbox; fake_player
print 'done = /nonexistent/sound.aiff\n' > "$AGENT_BELL_CONF"
out=$("$HOOK" done 2>&1 </dev/null); status=$?
sleep 0.3
assert_status "$status" "0" "unreadable sound exits 0"
assert_empty "$out" "unreadable sound prints nothing"
[[ -f "$SB/played.txt" ]] && nope "unreadable sound plays nothing" || ok "unreadable sound plays nothing"

sandbox; fake_player
print 'silence_when_env = MY_WRAPPER,OTHER\n' > "$AGENT_BELL_CONF"
MY_WRAPPER=1 "$HOOK" done </dev/null; status=$?
sleep 0.3
assert_status "$status" "0" "silence_when_env exits 0"
[[ -f "$SB/played.txt" ]] && nope "silence_when_env suppresses the sound" || ok "silence_when_env suppresses the sound"

sandbox; fake_player
print 'silence_when_env = MY_WRAPPER\n' > "$AGENT_BELL_CONF"
"$HOOK" done </dev/null
sleep 0.3
assert_contains "$(cat $SB/played.txt)" "Glass.aiff" "silence_when_env unset still rings"

sandbox; fake_player
print 'done = Hero\n' > "$AGENT_BELL_CONF"
"$HOOK" done </dev/null
sleep 0.3
assert_contains "$(cat $SB/played.txt)" "Hero.aiff" "hook honours the config file"

sandbox; fake_player
AGENT_BELL_LIB=/nonexistent/lib.zsh "$HOOK" done </dev/null; status=$?
assert_status "$status" "0" "missing lib still exits 0"
```

- [ ] **Step 2: Run to verify it fails**

```bash
./test/run.sh
```

Expected: FAILs on config, `silence_when_env`, and the injectable player.

- [ ] **Step 3: Rewrite the hook**

```zsh
#!/bin/zsh
# agent-bell-hook — plays a short sound when a coding agent needs you or finishes.
#
# Wired into the "hooks" key of your Claude Code settings.json:
#   Notification → needs-you   (a rising tone: come back)
#   Stop         → done        (a settled tone: it finished)
#
# It exits 0 SILENTLY in every failure and opt-out path. A hook that can break a
# session is worse than no hook, so nothing here is allowed to fail loudly.
#
# No subprocess is spawned except the audio player — not even python3 — so this
# adds no measurable latency to a turn.
#
# MIT licensed.

emulate -L zsh

# --- opt-out 1: the master off switch -------------------------------------------
[[ -e "${AGENT_BELL_FLAG:-$HOME/.agent-bell-off}" ]] && exit 0

# --- shared config ---------------------------------------------------------------
# A missing lib is not an error: fall back to built-in defaults and ring anyway.
local lib="${AGENT_BELL_LIB:-${0:A:h}/../lib/agent-bell-lib.zsh}"
if [[ -r "$lib" ]]; then
  source "$lib" 2>/dev/null && ab_load_conf 2>/dev/null
fi
if ! typeset -f ab_sound >/dev/null; then
  ab_sound() {
    case "$1" in
      needs_you) print -r -- "${AGENT_BELL_NEEDS_YOU:-/System/Library/Sounds/Ping.aiff}" ;;
      done)      print -r -- "${AGENT_BELL_DONE:-/System/Library/Sounds/Glass.aiff}"     ;;
    esac
  }
  ab_get() { print -r -- "$2" }
fi

# --- opt-out 2: another tool owns sound on this surface --------------------------
# If your terminal wrapper rings its own notification, two alerts for one event
# trains you to ignore both. Name its env var here and we stay quiet.
local guard
for guard in ${(s:,:)$(ab_get silence_when_env "")}; do
  [[ -n "${(P)guard:-}" ]] && exit 0
done

# --- which event ------------------------------------------------------------------
local event
case "${1:-}" in
  needs-you) event="needs_you" ;;
  done)      event="done"      ;;
  *)         exit 0            ;;
esac

# --- the session's working directory ----------------------------------------------
# Claude Code sends hook input as JSON on stdin. One field is extracted with plain
# parameter expansion; paths containing a quote or backslash simply fall back to PWD.
typeset -g AB_CWD=""
if [[ ! -t 0 ]]; then
  local payload
  IFS= read -r -d '' -t 1 payload
  if [[ "$payload" == *'"cwd"'* ]]; then
    AB_CWD="${payload#*\"cwd\"}"
    AB_CWD="${AB_CWD#*:}"
    AB_CWD="${AB_CWD#*\"}"
    AB_CWD="${AB_CWD%%\"*}"
  fi
fi
[[ -d "$AB_CWD" ]] || AB_CWD="$PWD"

local sound="$(ab_sound "$event" "${AB_CWD:t}")"
[[ -r "$sound" ]] || exit 0

local vol="${AGENT_BELL_VOLUME:-$(ab_get volume 0.4)}"

local player="${AGENT_BELL_PLAYER:-/usr/bin/afplay}"
[[ -x "$player" ]] || exit 0

# Detach so the hook never adds latency to the session, and swallow all output.
( "$player" -v "$vol" "$sound" >/dev/null 2>&1 & ) >/dev/null 2>&1

exit 0
```

**If Task 0 found the field is not named `cwd`, change the three `\"cwd\"` references above to match the capture before running the tests.**

- [ ] **Step 4: Run to verify it passes**

```bash
./test/run.sh
```

Expected: `39 passed, 0 failed`.

- [ ] **Step 5: Update the spec's superseded note, then commit**

Edit spec §4.4 to say the hook extracts the cwd field with zsh parameter expansion and spawns no python3, replacing the "fast path" paragraph.

```bash
scan && git add bin/agent-bell-hook test/run.sh docs/ && git commit -m "feat: hook reads the config file; add silence_when_env"
```

---

### Task 5: Per-project sounds

**Files:**
- Test: `test/run.sh` (the lib and hook already support this — these tests prove it end to end)

**Interfaces:**
- Consumes: `ab_sound <event> <project>` from Task 3, `AB_CWD` from Task 4.

- [ ] **Step 1: Write the failing tests**

```zsh
print "per-project sounds"

sandbox
source "$REPO/lib/agent-bell-lib.zsh"
print 'done = Glass\nproject.myapp.done = Hero\n' > "$AGENT_BELL_CONF"
ab_load_conf
assert_eq "$(ab_sound done myapp)" "/System/Library/Sounds/Hero.aiff" "project override wins"
assert_eq "$(ab_sound done other)" "/System/Library/Sounds/Glass.aiff" "other projects use the global sound"
assert_eq "$(ab_sound done)" "/System/Library/Sounds/Glass.aiff" "no project uses the global sound"

sandbox; fake_player
mkdir -p "$SB/myapp"
print 'project.myapp.done = Hero\n' > "$AGENT_BELL_CONF"
print -r -- "{\"cwd\":\"$SB/myapp\",\"hook_event_name\":\"Stop\"}" | "$HOOK" done
sleep 0.3
assert_contains "$(cat $SB/played.txt)" "Hero.aiff" "hook picks the project sound from stdin cwd"

sandbox; fake_player
mkdir -p "$SB/elsewhere"
print 'project.myapp.done = Hero\n' > "$AGENT_BELL_CONF"
print -r -- "{\"cwd\":\"$SB/elsewhere\"}" | "$HOOK" done
sleep 0.3
assert_contains "$(cat $SB/played.txt)" "Glass.aiff" "a different project falls back"
```

- [ ] **Step 2: Run to verify**

```bash
./test/run.sh
```

If Task 4 was implemented correctly these pass immediately. If they fail, the cwd extraction is wrong — fix `bin/agent-bell-hook` rather than the test.

- [ ] **Step 3: Commit**

```bash
scan && git add test/run.sh && git commit -m "test: per-project sound selection end to end"
```

---

### Task 6: The ring log

**Files:**
- Modify: `lib/agent-bell-lib.zsh`, `bin/agent-bell-hook`
- Test: `test/run.sh`

**Interfaces:**
- Produces: `ab_log_append <event> <project> <path>` — appends one TSV line, swallows all failure, always returns 0.

- [ ] **Step 1: Write the failing tests**

```zsh
print "ring log"

sandbox; fake_player
mkdir -p "$SB/proj"
print -r -- "{\"cwd\":\"$SB/proj\"}" | "$HOOK" done
sleep 0.3
assert_eq "$(wc -l < $AGENT_BELL_LOG | tr -d ' ')" "1" "one ring writes one line"
line=$(cat "$AGENT_BELL_LOG")
assert_eq "$(print -r -- $line | cut -f2)" "done" "log records the event"
assert_eq "$(print -r -- $line | cut -f3)" "proj" "log records the project"
assert_eq "$(print -r -- $line | cut -f4)" "$SB/proj" "log records the full path"
assert_contains "$(print -r -- $line | cut -f1)" "T" "log timestamp is ISO 8601"

sandbox; fake_player
print 'log = off\n' > "$AGENT_BELL_CONF"
"$HOOK" done </dev/null
sleep 0.3
[[ -f "$AGENT_BELL_LOG" ]] && nope "log = off writes nothing" || ok "log = off writes nothing"

sandbox; fake_player
export AGENT_BELL_LOG=/nonexistent/dir/x.log
out=$("$HOOK" done 2>&1 </dev/null); status=$?
assert_status "$status" "0" "unwritable log still exits 0"
assert_empty "$out" "unwritable log prints nothing"
```

- [ ] **Step 2: Run to verify it fails**

```bash
./test/run.sh
```

Expected: FAIL — no log is written.

- [ ] **Step 3: Implement**

Add to `lib/agent-bell-lib.zsh`:

```zsh
# One TSV line per ring: timestamp, event, project, path.
# Every failure is swallowed — an unwritable log must never surface to a session.
ab_log_append() {
  [[ "$(ab_get log on)" == "on" ]] || return 0
  local f="${AGENT_BELL_LOG:-$HOME/.agent-bell.log}"
  printf '%s\t%s\t%s\t%s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3" >> "$f" 2>/dev/null
  return 0
}
```

In `bin/agent-bell-hook`, after `AB_CWD` is settled and before the sound is played:

```zsh
typeset -f ab_log_append >/dev/null && \
  ab_log_append "${1:-}" "${AB_CWD:t}" "$AB_CWD" 2>/dev/null
```

- [ ] **Step 4: Run to verify it passes**

```bash
./test/run.sh
```

Expected: `50 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
scan && git add lib/ bin/agent-bell-hook test/run.sh && git commit -m "feat: log every ring to ~/.agent-bell.log"
```

---

### Task 7: `sounds`, `set`, and `log` commands

**Files:**
- Modify: `bin/agent-bell`
- Test: `test/run.sh`

- [ ] **Step 1: Write the failing tests**

```zsh
print "cli"

sandbox
out=$("$BELL" sounds)
assert_contains "$out" "Glass" "sounds lists Glass"
assert_contains "$out" "Submarine" "sounds lists Submarine"

sandbox
"$BELL" set done Hero >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "done = Hero" "set writes the key"
"$BELL" set done Funk >/dev/null
assert_eq "$(grep -c '^done' $AGENT_BELL_CONF)" "1" "set replaces rather than appends"
assert_contains "$(cat $AGENT_BELL_CONF)" "done = Funk" "set updates the value"

sandbox
"$BELL" set done Hero --project myapp >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "project.myapp.done = Hero" "set --project scopes the key"

sandbox
err=$("$BELL" set bogus Hero 2>&1); status=$?
assert_status "$status" "1" "set rejects an unknown event"
assert_contains "$err" "needs-you" "the error names the valid events"

sandbox
"$BELL" log off >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "log = off" "log off writes the key"
"$BELL" log on >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "log = on" "log on writes the key"

sandbox
printf '2026-08-01T10:00:00Z\tdone\tmyapp\t/x/myapp\n' > "$AGENT_BELL_LOG"
out=$("$BELL" log --since 999d)
assert_contains "$out" "myapp" "log prints history"
"$BELL" log clear >/dev/null
assert_eq "$(wc -c < $AGENT_BELL_LOG | tr -d ' ')" "0" "log clear empties the file"
```

- [ ] **Step 2: Run to verify it fails**

```bash
./test/run.sh
```

Expected: FAIL — usage error, no such commands.

- [ ] **Step 3: Implement**

Add to `bin/agent-bell`, sourcing the lib at the top (`source "${0:A:h}/../lib/agent-bell-lib.zsh"; ab_load_conf`), and these `case` branches:

```zsh
  sounds)
    local cur_n="$(ab_sound needs_you)" cur_d="$(ab_sound done)"
    local f
    for f in "$AB_SOUND_DIR"/*.aiff(N); do
      local name="${f:t:r}" mark=""
      [[ "$f" == "$cur_n" ]] && mark="  ← needs-you"
      [[ "$f" == "$cur_d" ]] && mark="  ← done"
      print "  $name$mark"
      [[ -x /usr/bin/afplay ]] && /usr/bin/afplay -v "$(ab_get volume 0.4)" "$f" 2>/dev/null
    done
    ;;

  set)
    local event="$2" sound="$3" project=""
    [[ "$4" == "--project" ]] && project="$5"
    local key
    case "$event" in
      needs-you) key="needs_you" ;;
      done)      key="done"      ;;
      *) print -u2 "agent-bell: unknown event '$event' — use needs-you or done"; return 1 ;;
    esac
    [[ -n "$project" ]] && key="project.$project.$key"
    _conf_set "$key" "$sound"
    print "agent-bell: $key → $sound  (saved to ${AGENT_BELL_CONF:-$HOME/.agent-bell.conf})"
    ;;

  log)
    case "${2:-show}" in
      on|off) _conf_set log "$2"; print "agent-bell: log = $2" ;;
      clear)  : > "${AGENT_BELL_LOG:-$HOME/.agent-bell.log}"; print "agent-bell: log cleared" ;;
      *)      _log_show "${@:2}" ;;
    esac
    ;;
```

with two helpers defined above the `case`:

```zsh
# Rewrite one key in the config file, preserving everything else.
_conf_set() {
  local f="${AGENT_BELL_CONF:-$HOME/.agent-bell.conf}"
  local key="$1" val="$2" tmp="$f.tmp.$$"
  touch "$f"
  grep -v "^[[:space:]]*${key}[[:space:]]*=" "$f" > "$tmp" 2>/dev/null
  print "$key = $val" >> "$tmp"
  mv "$tmp" "$f"
}

# Print ring history, newest last. --since accepts 24h / 7d; --repo filters.
_log_show() {
  local f="${AGENT_BELL_LOG:-$HOME/.agent-bell.log}" since="24h" repo=""
  while (( $# )); do
    case "$1" in
      --since) since="$2"; shift 2 ;;
      --repo)  repo="$2";  shift 2 ;;
      *) shift ;;
    esac
  done
  [[ -r "$f" ]] || { print "agent-bell: no rings logged yet"; return 0 }
  local n="${since%[hd]}" unit="${since##*[0-9]}" secs
  [[ "$unit" == "d" ]] && secs=$(( n * 86400 )) || secs=$(( n * 3600 ))
  local cutoff="$(date -u -r $(( $(date +%s) - secs )) +%Y-%m-%dT%H:%M:%SZ)"
  local ts ev pr pa
  while IFS=$'\t' read -r ts ev pr pa; do
    [[ "$ts" < "$cutoff" ]] && continue
    [[ -n "$repo" && "$pr" != "$repo" ]] && continue
    printf '  %s  %-10s %s\n' "$ts" "$ev" "$pr"
  done < "$f"
}
```

- [ ] **Step 4: Run to verify it passes**

```bash
./test/run.sh
```

Expected: `65 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
scan && git add bin/agent-bell test/run.sh && git commit -m "feat: sounds, set, and log commands"
```

---

### Task 8: `status` gains rings and the double-install warning

**Files:**
- Modify: `bin/agent-bell`
- Test: `test/run.sh`

- [ ] **Step 1: Write the failing tests**

```zsh
print "status"

sandbox
printf '%s\tdone\tmyapp\t/x/myapp\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$AGENT_BELL_LOG"
printf '%s\tdone\tmyapp\t/x/myapp\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$AGENT_BELL_LOG"
out=$("$BELL" status "$SB/.claude")
assert_contains "$out" "last 24h" "status shows the rings section"
assert_contains "$out" "myapp" "status names the project"
assert_contains "$out" "2" "status counts the rings"

sandbox
mkdir -p "$SB/.claude/plugins"
print '{"version":2,"plugins":{"agent-bell@braxhughes":[{"scope":"user"}]}}' \
  > "$SB/.claude/plugins/installed_plugins.json"
"$BELL" install "$SB/.claude" >/dev/null
out=$("$BELL" status "$SB/.claude")
assert_contains "$out" "rings twice" "status warns when plugin and manual are both active"

sandbox
mkdir -p "$SB/.claude/plugins"
print '{"version":2,"plugins":{}}' > "$SB/.claude/plugins/installed_plugins.json"
"$BELL" install "$SB/.claude" >/dev/null
out=$("$BELL" status "$SB/.claude")
[[ "$out" == *"rings twice"* ]] && nope "no warning without the plugin" || ok "no warning without the plugin"
```

- [ ] **Step 2: Run to verify it fails**

```bash
./test/run.sh
```

- [ ] **Step 3: Implement**

Inside the `status` branch, after the existing per-config-dir loop:

```zsh
    # The log, and what it says about the last day.
    local logf="${AGENT_BELL_LOG:-$HOME/.agent-bell.log}"
    if [[ -r "$logf" ]]; then
      print "  log         : $logf  ($(ab_get log on), $(wc -l < $logf | tr -d ' ') lines)"
      local cutoff="$(date -u -r $(( $(date +%s) - 86400 )) +%Y-%m-%dT%H:%M:%SZ)"
      typeset -A counts
      local ts ev pr pa total=0
      while IFS=$'\t' read -r ts ev pr pa; do
        [[ "$ts" < "$cutoff" ]] && continue
        counts[$pr]=$(( ${counts[$pr]:-0} + 1 )); total=$(( total + 1 ))
      done < "$logf"
      print "  last 24h    : $total rings"
      local k
      for k in ${(k)counts}; do printf '      %-18s %d\n' "$k" "${counts[$k]}"; done
    else
      print "  log         : $logf  ($(ab_get log on), empty)"
    fi

    # Plugin + manual at once means two rings per event. Invisible until now.
    local pf="$HOME/.claude/plugins/installed_plugins.json"
    if [[ -r "$pf" ]] && grep -q '"agent-bell@' "$pf" 2>/dev/null; then
      local manual=0 d
      for d in "${CONFIG_DIRS[@]}"; do
        grep -q 'agent-bell-hook' "$d/settings.json" 2>/dev/null && manual=1
      done
      if (( manual )); then
        print ""
        print "  WARNING: plugin and manual hooks are both active — every event rings twice."
        print "           Run \`agent-bell uninstall\` to keep only the plugin."
      fi
    fi
```

- [ ] **Step 4: Run to verify it passes**

```bash
./test/run.sh
```

Expected: `72 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
scan && git add bin/agent-bell test/run.sh && git commit -m "feat: status shows recent rings and warns on double install"
```

---

### Task 9: `report` — the HTML view

**Files:**
- Modify: `bin/agent-bell`
- Test: `test/run.sh`

- [ ] **Step 1: Write the failing tests**

```zsh
print "report"

sandbox
printf '%s\tdone\tmyapp\t/x/myapp\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$AGENT_BELL_LOG"
printf '%s\tneeds-you\tagent-bell-oss\t/x/ab\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$AGENT_BELL_LOG"
"$BELL" report --no-open >/dev/null
rep="$SB/.agent-bell-report.html"
[[ -f "$rep" ]] && ok "report writes the file" || nope "report writes the file"
body="$(cat $rep)"
assert_contains "$body" "myapp" "report names projects"
assert_contains "$body" "agent-bell-oss" "report names all projects"
[[ "$body" == *"http://"* || "$body" == *"https://"* ]] \
  && nope "report is self-contained" || ok "report is self-contained"
```

- [ ] **Step 2: Run to verify it fails**

```bash
./test/run.sh
```

- [ ] **Step 3: Implement**

```zsh
  report)
    local logf="${AGENT_BELL_LOG:-$HOME/.agent-bell.log}"
    local outf="${AGENT_BELL_REPORT:-$HOME/.agent-bell-report.html}"
    [[ -r "$logf" ]] || { print "agent-bell: no rings logged yet"; return 0 }
    "$PY" - "$logf" "$outf" <<'PY'
import collections, html, sys
log, out = sys.argv[1], sys.argv[2]
rows = []
for line in open(log):
    p = line.rstrip("\n").split("\t")
    if len(p) == 4: rows.append(p)
by_project = collections.Counter(r[2] for r in rows)
by_day     = collections.Counter(r[0][:10] for r in rows)
by_event   = collections.Counter(r[1] for r in rows)
by_hour    = collections.Counter(r[0][11:13] for r in rows)

def bars(counter, order=None):
    keys = order or [k for k, _ in counter.most_common()]
    top = max(counter.values()) if counter else 1
    return "".join(
        '<div class="row"><span class="lbl">%s</span>'
        '<span class="bar" style="width:%.1f%%"></span>'
        '<span class="n">%d</span></div>'
        % (html.escape(k), 100.0 * counter[k] / top, counter[k]) for k in keys)

open(out, "w").write("""<!doctype html><meta charset="utf-8">
<title>agent-bell report</title><style>
:root{color-scheme:light dark}
body{font:15px/1.5 -apple-system,system-ui,sans-serif;margin:3rem auto;max-width:46rem;padding:0 1.5rem}
h1{font-size:1.3rem;margin:0 0 .3rem} h2{font-size:.95rem;margin:2.2rem 0 .7rem;opacity:.6;
font-weight:600;text-transform:uppercase;letter-spacing:.06em}
.sub{opacity:.55;margin:0 0 1rem}
.row{display:flex;align-items:center;gap:.6rem;margin:.25rem 0}
.lbl{width:11rem;text-align:right;font-variant-numeric:tabular-nums;overflow:hidden;
text-overflow:ellipsis;white-space:nowrap}
.bar{height:.7rem;border-radius:.35rem;background:currentColor;opacity:.75;min-width:2px}
.n{opacity:.55;font-variant-numeric:tabular-nums}
</style>
<h1>agent-bell</h1><p class="sub">%d rings across %d projects</p>
<h2>By project</h2>%s<h2>By day</h2>%s<h2>By event</h2>%s<h2>By hour (UTC)</h2>%s
""" % (len(rows), len(by_project), bars(by_project), bars(by_day, sorted(by_day)),
       bars(by_event), bars(by_hour, sorted(by_hour))))
print("agent-bell: wrote %s" % out)
PY
    [[ "$2" == "--no-open" ]] || open "$outf"
    ;;
```

- [ ] **Step 4: Run to verify it passes**

```bash
./test/run.sh
```

Expected: `77 passed, 0 failed`. Then look at a real one:

```bash
./bin/agent-bell report
```

- [ ] **Step 5: Commit**

```bash
scan && git add bin/agent-bell test/run.sh && git commit -m "feat: agent-bell report — self-contained HTML view of the ring log"
```

---

### Task 10: CI

**Files:**
- Create: `.github/workflows/test.yml`

- [ ] **Step 1: Write the workflow**

```yaml
name: test
on:
  push:
    branches: [main]
  pull_request:
jobs:
  test:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      - name: Run the suite
        run: zsh test/run.sh
```

- [ ] **Step 2: Verify it runs locally exactly as CI will**

```bash
zsh test/run.sh
```

Expected: same pass count, exit 0.

- [ ] **Step 3: Commit and confirm the run is green**

```bash
scan && git add .github/ && git commit -m "ci: run the suite on macos-latest"
git push -u origin feat/v0.3.0-config-log-tests
gh run watch
```

---

### Task 11: Documentation and version

**Files:**
- Modify: `README.md`, `.claude-plugin/plugin.json`
- Create: `CLAUDE.md`, `agent_docs/log.md`

- [ ] **Step 1: Rewrite the README sections**

Four changes, in the house style — open with what it is, tables over paragraphs, no jargon undefined:

1. **Requirements** — macOS only. Drop the Linux bullet; note the hook is a clean no-op elsewhere.
2. **Configure** — replace the env-var table with `~/.agent-bell.conf`, showing the sample from spec §4.1. Keep a one-line note that `AGENT_BELL_*` env vars still win, for scripts.
3. **New section: "Where is it actually installed?"** — the per-config-directory explanation. State plainly that every surface running Claude Code against `~/.claude` inherits it, Cursor and the desktop app included, and that there is nothing to set up per app.
4. **New section: "The ring log"** — that it is on by default, exactly what it records, that it never leaves the machine, and `agent-bell log off`.

- [ ] **Step 2: Bump the version**

`.claude-plugin/plugin.json`: `"version": "0.3.0"`.

- [ ] **Step 3: Write `CLAUDE.md`**

```markdown
# agent-bell

**What this is:** two sounds for Claude Code — one when the agent needs you, one
when it finishes — plus a log of every time it rang.

## Rules for working here

- **The hook may never fail loudly.** Every path in `bin/agent-bell-hook` exits 0
  with empty stdout and stderr. A hook that can fail eats sessions.
- **The hook spawns no subprocess except the audio player.** No python3, no jq.
- **The config file is parsed, never sourced.**
- **`test/run.sh` must pass before every commit.** Tests are append-only: never
  weaken or delete one to make something pass.
- macOS only. Linux is a silent no-op, not a supported target.

## Layout

| Path | What |
|---|---|
| `bin/agent-bell` | the CLI |
| `bin/agent-bell-hook` | what Claude Code actually runs |
| `lib/agent-bell-lib.zsh` | config parsing and sound resolution, shared by both |
| `test/run.sh` | the whole suite, one command |
```

- [ ] **Step 4: Write the handoff log**

`agent_docs/log.md`, with a dated entry covering what v0.3.0 shipped, that Task 0's findings are recorded in the spec, and the next concrete step.

- [ ] **Step 5: Commit**

```bash
scan && git add README.md CLAUDE.md agent_docs/ .claude-plugin/ && git commit -m "docs: macOS-only, config file, ring log; v0.3.0"
```

---

### Task 12: Dogfood and the maintenance items

**Files:**
- Modify: `~/bin/agent-bell*` (outside the repo), `agent_docs/log.md`
- Create: `docs/evidence/2026-08-01-v0.3.0-evidence.txt`

- [ ] **Step 1: Kill the drift**

The `~/bin` copies are the pre-open-source version from Jul 25, which is what the wired hooks actually run. Replace them with symlinks so what rings is what ships:

```bash
mv ~/bin/agent-bell ~/.Trash/agent-bell-prev-$(date +%s)
mv ~/bin/agent-bell-hook ~/.Trash/agent-bell-hook-prev-$(date +%s)
ln -s ~/Projects/agent-bell-oss/bin/agent-bell ~/bin/agent-bell
ln -s ~/Projects/agent-bell-oss/bin/agent-bell-hook ~/bin/agent-bell-hook
agent-bell status ~/.claude ~/.claude-alt
```

Then restore the cmux behavior the OSS version dropped:

```bash
agent-bell set done Glass    # creates the config file
print 'silence_when_env = CMUX_SURFACE_ID' >> ~/.agent-bell.conf
```

- [ ] **Step 2: Dogfood the plugin install path**

Run the README's own instructions verbatim and confirm they work:

```bash
claude plugin marketplace add braxhughes/agent-bell
claude plugin install agent-bell@braxhughes
```

Then `agent-bell status` — it must now print the double-install warning from Task 8, since manual hooks are still wired. That warning firing is the verification. Decide manual-or-plugin, act on it, and record which in the evidence file.

- [ ] **Step 3: Verify the whole thing end to end**

```bash
zsh test/run.sh && agent-bell status ~/.claude ~/.claude-alt && agent-bell log --since 1h
```

Ring it for real by letting this session stop, then confirm a new log line appeared.

- [ ] **Step 4: Write the evidence file**

`docs/evidence/2026-08-01-v0.3.0-evidence.txt`: the full test output, `status` output, the Task 0 captures summary, and the plugin install transcript. This is what a separate `/inspect` session grades — **do not grade it here.**

- [ ] **Step 5: Commit, tag, release**

```bash
scan && git add docs/evidence/ agent_docs/ && git commit -m "chore: v0.3.0 verification evidence"
git push
gh pr create --title "v0.3.0 — config file, per-project sounds, ring log, tests" --body "See docs/superpowers/specs/2026-08-01-agent-bell-v0.3.0-design.md"
```

Tag `v0.3.0` and cut the release **after** the PR merges, not before.

---

## Self-Review

**Spec coverage:** §3 macOS-only → Tasks 10, 11. §4.1–4.3 config → Task 3. §4.4 per-project → Tasks 4, 5. §4.5 silence_when_env → Task 4. §5 ring log → Task 6. §6 commands → Tasks 7, 8. §7 report → Task 9. §8 malformed JSON → Task 2. §9 tests → every task. §10 CI → Task 10. §11 maintenance items 1–5 → Tasks 1/10 (tests+CI), 12 (drift, plugin), 11 (handoff), 12 (ledger evidence). §12 version → Task 11.

**Two spec items deliberately changed, both recorded in Global Constraints:** the hook uses zsh parameter expansion rather than python3 for cwd extraction, which removes the need for the §4.4 "fast path"; and log rotation (§5.4) is **dropped from v0.3.0** — at one line per ring it takes years to matter, `log clear` exists, and untested rotation logic that trims a user's file is a worse risk than a large file. Revisit if a log ever gets big.

**Naming consistency:** `ab_load_conf`, `ab_get`, `ab_resolve`, `ab_sound`, `ab_log_append`, `AB_CONF`, `AB_CWD`, `AB_SOUND_DIR` are used identically in Tasks 3–9. Config keys are `needs_you`/`done` (underscore) while CLI arguments are `needs-you`/`done` (hyphen) — Task 7 maps between them explicitly.
