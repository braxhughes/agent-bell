# agent-bell

**What this is:** sound alerts for Claude Code. A quiet *ping* when an agent needs
you, a *glass* chime when it finishes. So you can walk away from long jobs and let
the Mac call you back.

![agent-bell status output showing hook wiring across two Claude config directories](docs/preview.svg)

**Commands:**

```
agent-bell on       # sounds on
agent-bell off      # sounds off
agent-bell status   # what's wired, what's playing
agent-bell test     # hear both sounds now
```

That's the whole product.

## Why

If you run an agent for more than a minute, you leave the window. Then you either sit
watching a spinner, or you come back six minutes after it stopped. A sound fixes this
completely, and every attempt to solve it with a notification center or a dashboard is worse.

The two events are deliberately different sounds because they mean different things. A rising
tone asks something of you; a settled tone reports. After a day you stop hearing them as
sounds and start hearing them as *"go"* and *"done"* — which only works if they're distinct
and quiet enough not to startle you.

## Install

**As a Claude Code plugin** (easiest — the hooks ship with it, nothing touches your
settings.json):

```
/plugin marketplace add braxhughes/agent-bell
/plugin install agent-bell@braxhughes
```

Uninstall with `/plugin uninstall agent-bell`. In plugin mode, mute by creating the flag
file directly (`touch ~/.agent-bell-off`) or by running `agent-bell off` — the plugin puts
`agent-bell` on Claude's PATH, so you can also just ask Claude to run it.

**Or manually** (no plugin system, works with any config):

```sh
git clone https://github.com/braxhughes/agent-bell.git
cd agent-bell
cp bin/agent-bell bin/agent-bell-hook ~/bin/  # or anywhere on your PATH
chmod +x ~/bin/agent-bell ~/bin/agent-bell-hook
agent-bell install
```

`install` writes the two hooks into `~/.claude/settings.json`. It **backs the file up first**
(`settings.json.agent-bell-bak`), leaves any hooks you already had alone, and is idempotent —
run it twice and you still get one bell.

Start a new session to pick it up. Then:

```sh
agent-bell test      # hear both sounds right now
```

**Running two accounts?** Pass both config dirs:

```sh
agent-bell install ~/.claude ~/.claude-alt
agent-bell status  ~/.claude ~/.claude-alt
```

## Use

| Command | What it does |
|---|---|
| `agent-bell on` | Sounds enabled |
| `agent-bell off` | Muted — creates `~/.agent-bell-off`; the hook sees it and exits |
| `agent-bell status` | State, hook path, both sounds, and **whether the wiring is actually there** in each config dir |
| `agent-bell test` | Play both sounds (ignores the mute, on purpose) |
| `agent-bell uninstall` | Remove the hooks again |

`status` is the one worth knowing about. Half-installed hook wiring is invisible — you just
get silence and assume it's off. `status` prints `Notification=yes Stop=yes` per config file
so you can see the truth.

```
agent-bell: ON    (turn off: agent-bell off)
  hook script : /Users/you/bin/agent-bell-hook (executable)
  sounds      : Notification → Ping.aiff   Stop → Glass.aiff   (volume 0.4)
  /Users/you/.claude/settings.json          Notification=yes  Stop=yes
  /Users/you/.claude-alt/settings.json      Notification=yes  Stop=NO
```

## Configure

| Variable | Default |
|---|---|
| `AGENT_BELL_NEEDS_YOU` | `/System/Library/Sounds/Ping.aiff` |
| `AGENT_BELL_DONE` | `/System/Library/Sounds/Glass.aiff` |
| `AGENT_BELL_VOLUME` | `0.4` |
| `AGENT_BELL_FLAG` | `~/.agent-bell-off` |

macOS ships a good set in `/System/Library/Sounds` — `Ping`, `Glass`, `Tink`, `Morse`,
`Submarine`. Any file your player can read works.

## Design notes

**The hook cannot break your session.** Every path in `agent-bell-hook` exits 0 and silent:
mute flag set, unknown argument, unreadable sound file, no audio player. A hook that can fail
loudly is a hook that will eventually eat a session, and no sound cue is worth that.

**It never blocks.** The player is detached and its output discarded, so the hook adds no
latency to the agent's turn.

**It writes to exactly one place** — the `hooks` key of the settings files you name — and
backs up before it does. Nothing else on your machine is touched. (Plugin mode writes
nowhere at all: the hooks live inside the plugin.)

## Requirements

- **macOS**: `afplay` (built in). Nothing to install.
- **Linux**: `paplay` (PulseAudio) or `aplay` (ALSA), plus sound files of your own — point
  `AGENT_BELL_NEEDS_YOU` / `AGENT_BELL_DONE` at them.
- `zsh` and `python3`, both of which macOS ships.

## License

MIT — see [LICENSE](LICENSE).
