# agent-bell

**What this is:** two sounds for Claude Code — one when the agent needs you, one when it
finishes — plus a log of every time it rang.

## Rules for working here

- **The hook may never fail loudly.** Every path in `bin/agent-bell-hook` exits 0 with empty
  stdout and stderr. A hook that can fail eventually eats a session, and no sound cue is worth
  that.
- **The hook spawns no subprocess except the audio player.** No python3, no `jq`, no `sed`.
  JSON comes off stdin via zsh parameter expansion.
- **The config file is parsed, never sourced.** Values are data. There is a test asserting a
  config value of `$(touch ...)` creates no file — keep it passing.
- **`zsh test/run.sh` must pass before every commit.** Tests are append-only: never weaken or
  delete one to make something pass. If a test looks wrong, say so and stop.
- **`scan` before every commit.**
- **macOS only.** Linux is a silent no-op, not a supported target.

## Layout

| Path | What |
|---|---|
| `bin/agent-bell` | the CLI |
| `bin/agent-bell-hook` | what Claude Code actually runs |
| `lib/agent-bell-lib.zsh` | config parsing and sound resolution, shared by both |
| `test/run.sh` | the whole suite, one command |
| `hooks/hooks.json` | plugin-mode wiring (`${CLAUDE_PLUGIN_ROOT}`) |

## Things that are easy to get wrong

- `status` is a **read-only variable in zsh** — it aliases `$?`. Never use it as a variable
  name in the tests.
- agent-bell is scoped **per config directory, not per app**. Cursor, VS Code, the desktop
  app, and the terminal all read `~/.claude/settings.json`, so one install covers all of them.
- Environment variables do **not** reach a hook launched by the desktop app or Cursor. This
  was measured (see the design spec's Task 0 findings) — it is why the config file exists.
- Installing the plugin *and* the manual hooks rings twice per event. `status` warns about it.
