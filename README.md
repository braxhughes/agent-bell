# agent-bell

**What this is:** sound alerts for Claude Code. A quiet *ping* when an agent needs
you, a *glass* chime when it finishes. So you can walk away from long jobs and let
the Mac call you back.

![Terminal demo: agent-bell status shows the hook wiring and today's ring count, agent-bell off mutes it, status confirms the mute, agent-bell on restores it](docs/demo.gif)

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
git clone https://github.com/braxhughes/agent-bell.git ~/agent-bell
ln -s ~/agent-bell/bin/agent-bell      ~/bin/agent-bell       # or anywhere on your PATH
ln -s ~/agent-bell/bin/agent-bell-hook ~/bin/agent-bell-hook
agent-bell install
```

**Symlinks, not copies.** `agent-bell` reads `lib/agent-bell-lib.zsh` from its checkout, so
copying just the two files out of `bin/` leaves it unable to start. Symlinking also means
`git pull` upgrades you — no reinstall step.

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
| `agent-bell sounds` | List and preview every sound your Mac ships with |
| `agent-bell set done Hero` | Pick a sound. `--project myapp` scopes it to one repo |
| `agent-bell log` | Every time the bell has rung, and where |
| `agent-bell report` | An HTML summary of that log |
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

## Where is it actually installed?

**Not per app — per config directory.** This trips everyone up, so it's worth being plain
about.

Cursor, VS Code, the desktop app, and your terminal all run the same `claude` binary, and they
all read the same `~/.claude/settings.json`. agent-bell wires that file. So the moment it's
installed, it rings in **every** one of those places, and there is nothing to set up in any of
them individually.

If you run two accounts with separate config directories, that's the one case where you do
need to say so:

```sh
agent-bell install ~/.claude ~/.claude-alt
agent-bell status  ~/.claude ~/.claude-alt
```

## Configure

Settings live in `~/.agent-bell.conf`. Change them by hand, or just ask Claude — in plugin
mode `agent-bell` is on its PATH, so *"make the done sound Hero in this repo"* works.

```
needs_you = Ping
done      = Glass
volume    = 0.4
log       = on

# A different bell per repo, so you know which one finished
project.myapp.done           = Hero
project.agent-bell-oss.done = Submarine

# Stay quiet where another tool already rings its own notification
silence_when_env = CMUX_SURFACE_ID
```

A bare name like `Hero` means `/System/Library/Sounds/Hero.aiff`. An absolute path means your
own file. Run `agent-bell sounds` to hear every option, then `agent-bell set done Hero` to
pick one.

The config file is **parsed, never sourced** — values are data, so nothing in it can execute.

**On env vars:** `AGENT_BELL_NEEDS_YOU`, `AGENT_BELL_DONE`, `AGENT_BELL_VOLUME` and
`AGENT_BELL_FLAG` still work and still take priority, which is handy in scripts. But a hook
inherits the environment of whatever launched `claude`, not your shell profile — so exports
that work in a terminal session don't necessarily arrive anywhere else. **Measured: none of
them reach a hook spawned by the Claude Code desktop app.** Editor extensions launch `claude`
the same way, so expect the same there. That's why the config file exists. Use the file.

## The ring log

Every ring appends one line to `~/.agent-bell.log`: timestamp, event, project, path.

```
2026-08-01T19:22:03Z	done	agent-bell-oss	/Users/you/Projects/agent-bell-oss
```

**It's on by default and it never leaves your machine.** It exists so `agent-bell status` can
tell you the bell is genuinely firing rather than half-wired, and so you can see where your
agent time actually goes.

| Command | What it does |
|---|---|
| `agent-bell log` | Rings in the last 24h. `--since 7d`, `--repo myapp` |
| `agent-bell report` | Opens an HTML summary — by project, day, event, hour |
| `agent-bell log off` | Stop logging |
| `agent-bell log clear` | Empty it |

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

**macOS only.** `afplay`, `zsh`, and `python3` — all three ship with the system, so there is
nothing to install.

Elsewhere the hook finds no audio player and exits silently, so it does no harm on Linux; it
just doesn't ring, and it isn't tested there.

## License

MIT — see [LICENSE](LICENSE).
