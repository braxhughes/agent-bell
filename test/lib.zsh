# test/lib.zsh — assertions and sandboxing for test/run.sh.
#
# Note: PASS=$((PASS+1)) rather than ((PASS++)). The latter returns status 1
# when the value was 0, which trips any caller running with err_return.

typeset -g PASS=0 FAIL=0
typeset -g REPO="${0:A:h:h}"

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

# Remove the sandbox from the previous test.
#
# Guarded on purpose: this only ever removes a path mktemp handed us, and never
# an empty or unexpected value. An unguarded `rm -rf $VAR` in a test helper is
# how a suite eats someone's home directory.
sandbox_cleanup() {
  [[ -n "$SB" && -d "$SB" && "$SB" == */tmp.* ]] && rm -rf "$SB"
  SB=""
}

# A throwaway HOME per test, so nothing here can touch the real config.
sandbox() {
  sandbox_cleanup
  SB="$(mktemp -d)"
  export HOME="$SB"
  export AGENT_BELL_FLAG="$SB/.agent-bell-off"
  export AGENT_BELL_CONF="$SB/.agent-bell.conf"
  export AGENT_BELL_LOG="$SB/.agent-bell.log"
  export AGENT_BELL_REPORT="$SB/.agent-bell-report.html"
  unset AGENT_BELL_NEEDS_YOU AGENT_BELL_DONE AGENT_BELL_VOLUME AGENT_BELL_PLAYER
  mkdir -p "$SB/.claude"
}

# Counts agent-bell entries across both events in a settings file.
wired_count() {
  python3 -c "
import json,sys
h = json.load(open(sys.argv[1])).get('hooks', {})
print(sum(1 for e in h.get('Notification', []) + h.get('Stop', [])
          for x in e.get('hooks', [])
          if 'agent-bell-hook' in x.get('command', '')))" "$1"
}

# A PATH-independent stand-in for afplay that records what it was asked to play.
fake_player() {
  mkdir -p "$SB/fakebin"
  print '#!/bin/zsh\nprint -r -- "$@" >> '"$SB"'/played.txt' > "$SB/fakebin/afplay"
  chmod +x "$SB/fakebin/afplay"
  export AGENT_BELL_PLAYER="$SB/fakebin/afplay"
}

# The hook detaches its player, so the record appears asynchronously.
#
# Poll for it rather than sleeping a fixed interval: a fixed sleep passes on an
# idle machine and fails on a busy one, which is how a real assertion turns into
# a coin flip. Caught in practice at roughly 1 run in 20.
played() {
  local i
  for i in {1..60}; do
    [[ -s "$SB/played.txt" ]] && break
    sleep 0.05
  done
  cat "$SB/played.txt" 2>/dev/null
}

# For assertions that nothing played. Polling cannot prove a negative, so give
# the player a fair chance to have written and then look once.
played_nothing() { sleep 0.5; cat "$SB/played.txt" 2>/dev/null }

summary() {
  print ""
  print "  $PASS passed, $FAIL failed"
  (( FAIL == 0 ))
}
