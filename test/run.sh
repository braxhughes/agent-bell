#!/bin/zsh
# agent-bell test suite. Run: zsh test/run.sh
#
# Every case runs against a throwaway HOME, so the suite can never touch your
# real configuration. Tests are append-only: never weaken or delete one to make
# something pass.

emulate -L zsh
source "${0:A:h}/lib.zsh"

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
print 'done = Glass\nproject.peat.done = Hero' > "$AGENT_BELL_CONF"
ab_load_conf
assert_eq "$(ab_sound done peat)" "/System/Library/Sounds/Hero.aiff" "a project override wins"
assert_eq "$(ab_sound done other)" "/System/Library/Sounds/Glass.aiff" "other projects use the global sound"
assert_eq "$(ab_sound done)" "/System/Library/Sounds/Glass.aiff" "no project means the global sound"

summary
