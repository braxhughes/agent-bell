# agent-bell-lib.zsh — shared by bin/agent-bell and bin/agent-bell-hook.
#
# Pure functions. Sourcing this file must have no side effects beyond defining
# them, because the hook sources it on every single ring.
#
# MIT licensed.

typeset -gA AB_CONF
typeset -g  AB_SOUND_DIR="/System/Library/Sounds"

# Read ~/.agent-bell.conf into AB_CONF.
#
# The file is PARSED, never sourced. A config file is data; sourcing it would
# execute whatever happens to be inside it, which is a shell injection with
# extra steps. Anything that is not `key = value` is ignored.
#
# Always returns 0 — the hook calls this and the hook may never fail.
ab_load_conf() {
  setopt local_options extended_glob
  AB_CONF=()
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

# ab_get <key> <default>
ab_get() { print -r -- "${AB_CONF[$1]:-$2}" }

# A bare name means a macOS system sound; anything else is used as given, so
# an absolute path to your own file works too.
ab_resolve() {
  if [[ "$1" != /* && -r "$AB_SOUND_DIR/$1.aiff" ]]; then
    print -r -- "$AB_SOUND_DIR/$1.aiff"
  else
    print -r -- "$1"
  fi
}

# ab_sound <needs_you|done> [project]
#
# Precedence: environment variable → per-project config → global config →
# built-in default. Env wins everywhere because it is an explicit override at
# the moment of running.
ab_sound() {
  local event="$1" project="$2" v env_v
  case "$event" in
    needs_you) env_v="${AGENT_BELL_NEEDS_YOU:-}"; v="Ping"  ;;
    done)      env_v="${AGENT_BELL_DONE:-}";      v="Glass" ;;
    *)         return 0 ;;
  esac
  [[ -n "${AB_CONF[$event]:-}" ]] && v="${AB_CONF[$event]}"
  [[ -n "$project" && -n "${AB_CONF[project.$project.$event]:-}" ]] \
    && v="${AB_CONF[project.$project.$event]}"
  [[ -n "$env_v" ]] && v="$env_v"
  ab_resolve "$v"
}
