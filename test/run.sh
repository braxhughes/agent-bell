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

summary
