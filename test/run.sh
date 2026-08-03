#!/bin/zsh
# agent-bell test suite. Run: zsh test/run.sh
#
# Every case runs against a throwaway HOME, so the suite can never touch your
# real configuration. Tests are append-only: never weaken or delete one to make
# something pass.

emulate -L zsh
source "${0:A:h}/lib.zsh"

# Each sandbox is a temp directory. Without this the suite leaked one per test —
# about 35 per run, which only shows up when you run it a thousand times.
trap 'sandbox_cleanup' EXIT INT TERM

BELL="$REPO/bin/agent-bell"
HOOK="$REPO/bin/agent-bell-hook"

print "install/uninstall"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
assert_eq "$(wired_count $SB/.claude/settings.json)" "2" "install wires both events"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
"$BELL" install "$SB/.claude" >/dev/null
assert_eq "$(wired_count $SB/.claude/settings.json)" "2" "install is idempotent"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
"$BELL" uninstall "$SB/.claude" >/dev/null
left=$(python3 -c "import json;print(json.load(open('$SB/.claude/settings.json')).get('hooks',{}))")
assert_eq "$left" "{}" "uninstall removes all wiring"

sandbox
print '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo mine"}]}]},"model":"opus"}' \
  > "$SB/.claude/settings.json"
"$BELL" install "$SB/.claude" >/dev/null
"$BELL" uninstall "$SB/.claude" >/dev/null
kept=$(python3 -c "
import json
c = json.load(open('$SB/.claude/settings.json'))
print(c['hooks']['Stop'][0]['hooks'][0]['command'], c['model'])")
assert_eq "$kept" "echo mine opus" "foreign hooks and other keys survive"

sandbox
print '{"model":"opus"}' > "$SB/.claude/settings.json"
"$BELL" install "$SB/.claude" >/dev/null
if [[ -f "$SB/.claude/settings.json.agent-bell-bak" ]]; then
  ok "backup created"
else
  nope "backup created"
fi

print "malformed settings"

sandbox
print '{"model": "opus", BROKEN' > "$SB/.claude/settings.json"
before=$(shasum "$SB/.claude/settings.json" | cut -d' ' -f1)
err=$("$BELL" install "$SB/.claude" 2>&1); st=$?
after=$(shasum "$SB/.claude/settings.json" | cut -d' ' -f1)
assert_status "$st" "1" "malformed settings.json exits non-zero"
assert_eq "$before" "$after" "malformed settings.json is left byte-identical"
assert_contains "$err" "could not be parsed" "the error names the problem"

sandbox
"$BELL" install "$SB/.claude" >/dev/null
if [[ -f "$SB/.claude/settings.json" ]]; then
  ok "a missing settings.json is created"
else
  nope "a missing settings.json is created"
fi

print "config"

sandbox
source "$REPO/lib/agent-bell-lib.zsh"
print 'needs_you = Tink\ndone=Hero\nvolume = 0.9\n# done = Ignored\nbad line here' > "$AGENT_BELL_CONF"
ab_load_conf
assert_eq "$(ab_get needs_you Ping)" "Tink" "reads a spaced key = value"
assert_eq "$(ab_get done Glass)" "Hero" "reads an unspaced key=value"
assert_eq "$(ab_get volume 0.4)" "0.9" "reads volume"
assert_eq "$(ab_get missing_key fallback)" "fallback" "falls back for absent keys"

assert_eq "$(ab_resolve Hero)" "/System/Library/Sounds/Hero.aiff" "bare name resolves to a system sound"
assert_eq "$(ab_resolve /tmp/x.aiff)" "/tmp/x.aiff" "absolute path passes through"
assert_eq "$(ab_resolve Nonexistent)" "Nonexistent" "unknown bare name passes through"

assert_eq "$(ab_sound done)" "/System/Library/Sounds/Hero.aiff" "the config file sets the sound"
AGENT_BELL_DONE=/System/Library/Sounds/Funk.aiff
assert_eq "$(ab_sound done)" "/System/Library/Sounds/Funk.aiff" "env beats the config file"
unset AGENT_BELL_DONE

sandbox
ab_load_conf
assert_eq "$(ab_sound needs_you)" "/System/Library/Sounds/Ping.aiff" "default needs_you with no config"
assert_eq "$(ab_sound done)" "/System/Library/Sounds/Glass.aiff" "default done with no config"
assert_eq "$(ab_get volume 0.4)" "0.4" "a reload clears stale keys"

sandbox
print 'evil = $(touch '"$SB"'/pwned)' > "$AGENT_BELL_CONF"
ab_load_conf
if [[ -f "$SB/pwned" ]]; then
  nope "config values are never executed"
else
  ok "config values are never executed"
fi

print "per-project sounds"

sandbox
print 'done = Glass\nproject.myapp.done = Hero' > "$AGENT_BELL_CONF"
ab_load_conf
assert_eq "$(ab_sound done myapp)" "/System/Library/Sounds/Hero.aiff" "a project override wins"
assert_eq "$(ab_sound done other)" "/System/Library/Sounds/Glass.aiff" "other projects use the global sound"
assert_eq "$(ab_sound done)" "/System/Library/Sounds/Glass.aiff" "no project means the global sound"

print "hook"

sandbox; fake_player
out=$("$HOOK" done 2>&1 </dev/null); st=$?
assert_status "$st" "0" "hook exits 0"
assert_empty "$out" "hook prints nothing"
assert_contains "$(played)" "Glass.aiff" "hook plays the default done sound"

sandbox; fake_player
out=$("$HOOK" needs-you 2>&1 </dev/null); st=$?
assert_status "$st" "0" "needs-you exits 0"
assert_contains "$(played)" "Ping.aiff" "hook plays the default needs-you sound"

sandbox; fake_player
: > "$AGENT_BELL_FLAG"
out=$("$HOOK" done 2>&1 </dev/null); st=$?
assert_status "$st" "0" "a muted hook exits 0"
assert_empty "$out" "a muted hook prints nothing"
assert_empty "$(played_nothing)" "a muted hook plays nothing"

sandbox; fake_player
out=$("$HOOK" bogus-argument 2>&1 </dev/null); st=$?
assert_status "$st" "0" "an unknown argument exits 0"
assert_empty "$out" "an unknown argument prints nothing"
assert_empty "$(played_nothing)" "an unknown argument plays nothing"

sandbox; fake_player
print 'done = /nonexistent/sound.aiff' > "$AGENT_BELL_CONF"
out=$("$HOOK" done 2>&1 </dev/null); st=$?
assert_status "$st" "0" "an unreadable sound exits 0"
assert_empty "$out" "an unreadable sound prints nothing"
assert_empty "$(played_nothing)" "an unreadable sound plays nothing"

sandbox; fake_player
export AGENT_BELL_PLAYER=/nonexistent/player
out=$("$HOOK" done 2>&1 </dev/null); st=$?
assert_status "$st" "0" "a missing player exits 0"
assert_empty "$out" "a missing player prints nothing"

sandbox; fake_player
print 'silence_when_env = MY_WRAPPER,OTHER' > "$AGENT_BELL_CONF"
MY_WRAPPER=1 "$HOOK" done </dev/null; st=$?
assert_status "$st" "0" "silence_when_env exits 0"
assert_empty "$(played_nothing)" "silence_when_env suppresses the sound"

sandbox; fake_player
print 'silence_when_env = MY_WRAPPER' > "$AGENT_BELL_CONF"
"$HOOK" done </dev/null
assert_contains "$(played)" "Glass.aiff" "silence_when_env unset still rings"

sandbox; fake_player
print 'done = Hero' > "$AGENT_BELL_CONF"
"$HOOK" done </dev/null
assert_contains "$(played)" "Hero.aiff" "the hook honours the config file"

sandbox; fake_player
AGENT_BELL_LIB=/nonexistent/lib.zsh "$HOOK" done </dev/null; st=$?
assert_status "$st" "0" "a missing lib still exits 0"
assert_contains "$(played)" "Glass.aiff" "a missing lib falls back to the default sound"

sandbox; fake_player
mkdir -p "$SB/myapp"
print 'project.myapp.done = Hero' > "$AGENT_BELL_CONF"
print -r -- "{\"session_id\":\"x\",\"cwd\":\"$SB/myapp\",\"hook_event_name\":\"Stop\"}" | "$HOOK" done
assert_contains "$(played)" "Hero.aiff" "the hook reads cwd from stdin and picks the project sound"

sandbox; fake_player
mkdir -p "$SB/elsewhere"
print 'project.myapp.done = Hero' > "$AGENT_BELL_CONF"
print -r -- "{\"cwd\":\"$SB/elsewhere\"}" | "$HOOK" done
assert_contains "$(played)" "Glass.aiff" "a different project falls back to the global sound"

print "ring log"

sandbox; fake_player
mkdir -p "$SB/proj"
print -r -- "{\"cwd\":\"$SB/proj\"}" | "$HOOK" done
played >/dev/null
assert_eq "$(wc -l < $AGENT_BELL_LOG | tr -d ' ')" "1" "one ring writes one line"
line=$(cat "$AGENT_BELL_LOG")
assert_eq "$(print -r -- $line | cut -f2)" "done" "the log records the event"
assert_eq "$(print -r -- $line | cut -f3)" "proj" "the log records the project"
assert_eq "$(print -r -- $line | cut -f4)" "$SB/proj" "the log records the full path"
assert_contains "$(print -r -- $line | cut -f1)" "T" "the timestamp is ISO 8601"

sandbox; fake_player
mkdir -p "$SB/proj"
print -r -- "{\"cwd\":\"$SB/proj\"}" | "$HOOK" needs-you
print -r -- "{\"cwd\":\"$SB/proj\"}" | "$HOOK" done
played >/dev/null
assert_eq "$(wc -l < $AGENT_BELL_LOG | tr -d ' ')" "2" "two rings write two lines"

sandbox; fake_player
print 'log = off' > "$AGENT_BELL_CONF"
"$HOOK" done </dev/null
played >/dev/null
if [[ -f "$AGENT_BELL_LOG" ]]; then
  nope "log = off writes nothing"
else
  ok "log = off writes nothing"
fi

sandbox; fake_player
export AGENT_BELL_LOG=/nonexistent/dir/x.log
out=$("$HOOK" done 2>&1 </dev/null); st=$?
assert_status "$st" "0" "an unwritable log still exits 0"
assert_empty "$out" "an unwritable log prints nothing"
assert_contains "$(played)" "Glass.aiff" "an unwritable log still rings"

print "cli"

sandbox; fake_player
out=$("$BELL" sounds)
assert_contains "$out" "Glass" "sounds lists Glass"
assert_contains "$out" "Submarine" "sounds lists Submarine"
assert_contains "$out" "needs-you" "sounds marks the current selection"

sandbox
"$BELL" set done Hero >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "done = Hero" "set writes the key"
"$BELL" set done Funk >/dev/null
assert_eq "$(grep -c '^done' $AGENT_BELL_CONF)" "1" "set replaces rather than appends"
assert_contains "$(cat $AGENT_BELL_CONF)" "done = Funk" "set updates the value"

sandbox
"$BELL" set needs-you Tink >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "needs_you = Tink" "set maps needs-you to the config key"

sandbox
"$BELL" set done Hero --project myapp >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "project.myapp.done = Hero" "set --project scopes the key"
"$BELL" set done Funk >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "project.myapp.done = Hero" "a global set leaves project keys alone"

sandbox
err=$("$BELL" set bogus Hero 2>&1); st=$?
assert_status "$st" "1" "set rejects an unknown event"
assert_contains "$err" "needs-you" "the error names the valid events"

sandbox
"$BELL" log off >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "log = off" "log off writes the key"
"$BELL" log on >/dev/null
assert_contains "$(cat $AGENT_BELL_CONF)" "log = on" "log on writes the key"
assert_eq "$(grep -c '^log' $AGENT_BELL_CONF)" "1" "log on replaces log off"

sandbox
printf '%s\tdone\tmyapp\t/x/myapp\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$AGENT_BELL_LOG"
printf '2020-01-01T00:00:00Z\tdone\tancient\t/x/old\n' >> "$AGENT_BELL_LOG"
out=$("$BELL" log)
assert_contains "$out" "myapp" "log prints recent history"
if [[ "$out" == *"ancient"* ]]; then
  nope "log respects the default 24h window"
else
  ok "log respects the default 24h window"
fi
out=$("$BELL" log --since 9999d)
assert_contains "$out" "ancient" "log --since widens the window"
out=$("$BELL" log --since 9999d --repo myapp)
if [[ "$out" == *"ancient"* ]]; then
  nope "log --repo filters"
else
  ok "log --repo filters"
fi
"$BELL" log clear >/dev/null
assert_eq "$(wc -c < $AGENT_BELL_LOG | tr -d ' ')" "0" "log clear empties the file"

print "status"

sandbox
printf '%s\tdone\tmyapp\t/x/myapp\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$AGENT_BELL_LOG"
printf '%s\tdone\tmyapp\t/x/myapp\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$AGENT_BELL_LOG"
out=$("$BELL" status "$SB/.claude")
assert_contains "$out" "last 24h" "status shows the rings section"
assert_contains "$out" "myapp" "status names the project"
assert_contains "$out" "2 rings" "status counts the rings"

sandbox
print '{"model":"opus"}' > "$SB/.claude/settings.json"
out=$("$BELL" status "$SB/.claude")
assert_contains "$out" "Notification=NO" "status reports unwired events"

sandbox
out=$("$BELL" status "$SB/.claude")
assert_contains "$out" "unreadable" "status reports a missing settings file"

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
if [[ "$out" == *"rings twice"* ]]; then
  nope "no warning without the plugin"
else
  ok "no warning without the plugin"
fi

print "report"

sandbox
printf '%s\tdone\tmyapp\t/x/myapp\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$AGENT_BELL_LOG"
printf '%s\tneeds-you\tagent-bell-oss\t/x/ab\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$AGENT_BELL_LOG"
"$BELL" report --no-open >/dev/null
if [[ -f "$AGENT_BELL_REPORT" ]]; then
  ok "report writes the file"
else
  nope "report writes the file"
fi
body="$(cat $AGENT_BELL_REPORT 2>/dev/null)"
assert_contains "$body" "myapp" "report names projects"
assert_contains "$body" "agent-bell-oss" "report names every project"
assert_contains "$body" "2 rings" "report counts the rings"
if [[ "$body" == *"http://"* || "$body" == *"https://"* ]]; then
  nope "report is self-contained"
else
  ok "report is self-contained"
fi

sandbox
out=$("$BELL" report --no-open)
assert_contains "$out" "no rings" "report with no log says so"

sandbox
printf '%s\tdone\t<script>x</script>\t/x/y\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$AGENT_BELL_LOG"
"$BELL" report --no-open >/dev/null
body="$(cat $AGENT_BELL_REPORT 2>/dev/null)"
if [[ "$body" == *"<script>x</script>"* ]]; then
  nope "report escapes project names"
else
  ok "report escapes project names"
fi

print "installed shapes"

# v0.3.0 added lib/, and the documented manual install copied only bin/*, which
# left the CLI unable to start. Nothing tested the *installed* shape, only the
# checkout. These do.

sandbox
mkdir -p "$SB/bin"
ln -s "$REPO/bin/agent-bell" "$SB/bin/agent-bell"
ln -s "$REPO/bin/agent-bell-hook" "$SB/bin/agent-bell-hook"
print '{"model":"opus"}' > "$SB/.claude/settings.json"
out=$("$SB/bin/agent-bell" status "$SB/.claude" 2>&1)
if [[ "$out" == *"cannot find lib"* ]]; then
  nope "the CLI finds its lib through a symlink"
else
  ok "the CLI finds its lib through a symlink"
fi
assert_contains "$out" "Notification=NO" "the symlinked CLI reports wiring"

sandbox; fake_player
mkdir -p "$SB/bin"
ln -s "$REPO/bin/agent-bell-hook" "$SB/bin/agent-bell-hook"
print 'done = Hero' > "$AGENT_BELL_CONF"
"$SB/bin/agent-bell-hook" done </dev/null
assert_contains "$(played)" "Hero.aiff" "the hook honours config through a symlink"

sandbox
mkdir -p "$SB/bin"
cp "$REPO/bin/agent-bell" "$REPO/bin/agent-bell-hook" "$SB/bin/"
chmod +x "$SB/bin"/*
out=$("$SB/bin/agent-bell" status "$SB/.claude" 2>&1)
assert_contains "$out" "cannot find lib" "a bare copy of bin/ fails loudly with a fix"

sandbox; fake_player
mkdir -p "$SB/bin"
cp "$REPO/bin/agent-bell-hook" "$SB/bin/"
chmod +x "$SB/bin/agent-bell-hook"
"$SB/bin/agent-bell-hook" done </dev/null
assert_contains "$(played)" "Glass.aiff" "a bare copy of the hook still rings the default"

summary
