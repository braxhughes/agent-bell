# agent-bell v0.3.0 — design

**Date:** 2026-08-01
**Status:** approved in brainstorming, pending spec review

**What this is:** the design for agent-bell v0.3.0 — a config file that actually works,
per-project sounds, a log of every time the bell rang, an HTML report built from that log,
and the first tests the project has ever had. macOS only.

---

## 1. Why

Three things drove this.

**The documented config mechanism probably doesn't work.** The README tells users to set
`AGENT_BELL_NEEDS_YOU`, `AGENT_BELL_DONE`, `AGENT_BELL_VOLUME`. A hook inherits the
environment of whatever launched `claude`. Exports from an interactive shell profile reach a
terminal-launched session; they do not reach the Cursor extension host or the Claude Code
desktop app, neither of which reads your shell profile. So on most surfaces the Configure
table is fiction. **This must be verified empirically, not assumed** — see task 0 below — but
the design assumes a config file is needed either way, because a file is something an agent
can read back and edit and an env var is not.

### Task 0 findings (2026-08-01)

Ran on the live machine by wiring a dump-everything probe alongside the real hook. Two
captures, both `CLAUDE_CODE_ENTRYPOINT=claude-desktop`.

| Question | Answer |
|---|---|
| Do `AGENT_BELL_*` env vars reach the hook? | **No.** Zero matches for `^AGENT_BELL` in the hook's environment on the desktop app. The README's Configure table does not work there. |
| What holds the working directory? | **`cwd`**, a plain absolute path string. |
| Full payload shape | `session_id`, `transcript_path`, `cwd`, `prompt_id`, `permission_mode`, `effort`, `hook_event_name`, `stop_hook_active`, `last_assistant_*` |
| Marker variables present | `CLAUDECODE=1`, `CLAUDE_CODE_ENTRYPOINT=claude-desktop` |

Sample (elided): `{"session_id":"edac9d10-…","transcript_path":"…jsonl",`
`"cwd":"/Users/braxhughes/Projects/portfolio","hook_event_name":"Stop",…}`

This settles the config-file decision: env-var configuration is not merely awkward, it is
non-functional on the surface the user runs most. The probe was removed and the bell's own
wiring verified intact afterwards.

### Task 0 — capture what the hook actually receives

Before any feature work: temporarily replace the hook with one that dumps its entire
environment and its raw stdin to a file, trigger a ring from a terminal session, from Cursor,
and from the desktop app, and read the three captures. That single experiment answers both
open questions — whether `AGENT_BELL_*` env vars survive to the hook on each surface, and what
the hook-input JSON actually contains. Every design decision below that depends on either
answer is built on the captures, not on recollection.

**"Which apps is it working in" is the wrong question.** agent-bell is not installed per app.
It is installed per *config directory*. The Cursor extension ships its own `claude` binary
(`~/.cursor/extensions/anthropic.claude-code-*/resources/native-binary/claude`) which reads
`~/.claude/settings.json` — the same file agent-bell wires. Every surface running Claude Code
against that directory inherits the bell for free. There is no per-app state to display. What
*can* be displayed honestly is what actually rang, which requires a log.

**The repo has no tests.** A public tool that rewrites a stranger's `settings.json` through a
Python heredoc, with zero automated checks, is the largest risk in the project.

## 2. Non-goals

- **Not building a menu bar app.** The ring log is deliberately the data layer a future
  session-monitor app would read. Revisit in two weeks with real usage data.
- **Not building a settings GUI.** In plugin mode `agent-bell` is on Claude's PATH, so the
  configuration interface is asking Claude — "make the done sound Hero in this repo" becomes
  `agent-bell set done Hero --project agent-bell-oss`. A preferences window would be a worse
  version of an interface the user already has open.
- **Not supporting Linux.** See section 3.
- **No new runtime, no build step, no bundled audio.** Still zsh + python3, both shipped by
  macOS.

## 3. macOS only

The tool is already Mac-first: `afplay`, `/System/Library/Sounds`. v0.3.0 drops the Linux
pretense. This buys honest docs, one CI runner, and freedom to use Mac-native facilities.

The `paplay` / `aplay` fallbacks are **removed from the documentation and from the support
promise** but the hook's "no player found → exit 0 silently" path stays exactly as it is, so
running on Linux is a clean no-op rather than an error. README requirements section says
macOS.

## 4. Configuration

### 4.1 File

`~/.agent-bell.conf` (override with `AGENT_BELL_CONF`). Flat `key = value`, `#` comments,
whitespace around `=` ignored.

```
needs_you = Ping
done      = Glass
volume    = 0.4
log       = on
silence_when_env = CMUX_SURFACE_ID

project.myapp.done           = Hero
project.agent-bell-oss.done = Submarine
```

**The file is parsed, never sourced.** Sourcing a config file executes whatever is in it;
this file is read line by line and any line not matching `^[a-z_.][a-z0-9_.-]*[ \t]*=` is
ignored. Values are used as data only — never `eval`ed.

Flat keys rather than INI sections, because flat parses in a few lines of zsh and is trivial
to test.

### 4.2 Precedence

Environment variable → config file → built-in default.

Env stays supported so no existing setup breaks and terminal users keep the override.

### 4.3 Sound resolution

| Value | Resolves to |
|---|---|
| `Hero` | `/System/Library/Sounds/Hero.aiff`, if that file exists |
| `/path/to/x.aiff` | used as-is |
| anything unreadable | hook exits 0 silently, as today |

### 4.4 Per-project sounds

`project.<name>.needs_you` and `project.<name>.done` override the global sound when the
ringing session's project matches `<name>`.

`<name>` is the **basename of the session's working directory**. Basename rather than full
path because it is what the user would type and what appears in the log.

**Determining the session cwd depends on task 0** (section 1). Claude Code passes hook input
as JSON on stdin. The exact field names are not assumed here — they come from the captured
payload. Resolution order once known:

1. the cwd field from the hook's stdin JSON, parsed with python3
2. `$PWD`, as fallback

**Superseded during implementation:** the hook extracts `cwd` with plain zsh parameter
expansion and spawns **no** subprocess except the audio player — no python3, no `jq`. The
field name was confirmed against the schema in the shipped `claude` binary
(`session_id`, `transcript_path`, `cwd`). This removes the need for the conditional fast path
originally specified here: there is no cost to avoid.

### 4.5 silence_when_env

Comma-separated list of environment variable names. If any named variable is set and
non-empty, the hook exits 0 without playing.

This generalizes a behavior that exists in the author's local `~/bin` copy but was lost when
the tool was open-sourced: inside cmux, cmux rings its own per-surface notification, so
agent-bell firing too meant two alerts for one event. Hardcoding one tool's variable name into
a public product is wrong; a list of variable names serves anyone whose wrapper owns sound.

Default: empty. The author's machine sets `silence_when_env = CMUX_SURFACE_ID`.

## 5. Ring log

### 5.1 Format

`~/.agent-bell.log` (override with `AGENT_BELL_LOG`). One TSV line per ring, appended:

```
2026-08-01T19:22:03Z	done	agent-bell-oss	/Users/braxhughes/Projects/agent-bell-oss
```

Columns: UTC timestamp (ISO 8601), event (`needs-you` | `done`), project basename, full path.

TSV because paths can contain spaces but not tabs, and it needs no parser.

### 5.2 Failure behavior

Identical to the sound path: every failure is swallowed and the hook exits 0. An unwritable
log directory, a full disk, or a permissions error must never surface to the session.

### 5.3 Default and opt-out

**Logging defaults to on.** A log nobody enables shows nothing, and the feature exists to
answer a question the user actually has. Mitigations, all required:

- it is local-only — nothing is ever transmitted
- `agent-bell status` prints the log path and line count, so it is never invisible
- `agent-bell log off` disables it in one command; `agent-bell log clear` empties it
- the README documents it plainly under its own heading

*Open decision — flagged for spec review: on-by-default records the names and paths of the
user's repositories to a local file. Defensible, but it is a change in character for a tool
whose README currently promises it "writes to exactly one place."*

### 5.4 Rotation

When the log exceeds 20,000 lines, `agent-bell status` and `agent-bell log` trim it to the
most recent 10,000. Trimming happens in the *user-facing* commands, never in the hook — the
hook's only write is one append.

## 6. Commands

| Command | Behavior |
|---|---|
| `agent-bell sounds` | List every sound in `/System/Library/Sounds`, playing each as it prints, marking the two currently selected |
| `agent-bell set <event> <sound> [--project <name>]` | Write a sound choice to the config file. `<event>` is `needs-you` or `done`. Creates the file if absent |
| `agent-bell log [--since <dur>] [--repo <name>]` | Print ring history. `--since` accepts `24h`, `7d`. Default: last 24h |
| `agent-bell log on\|off\|clear` | Toggle or empty the log |
| `agent-bell report` | Write a self-contained HTML page and open it |
| `agent-bell status` | Existing output, plus sections 6.1 and 6.2 |

Existing commands (`install`, `uninstall`, `on`, `off`, `test`) keep their current behavior
and argument shape.

### 6.1 status — recent rings

```
  log         : ~/.agent-bell.log  (on, 412 lines)
  last 24h    : 14 rings
      agent-bell-oss   9   last 2m ago
      myapp             5   last 1h ago
```

### 6.2 status — double-install warning

If the agent-bell **plugin** is installed *and* manual hooks are present in a settings file,
every event rings twice. This is invisible today. `status` must detect both and warn:

```
  WARNING: plugin and manual hooks are both active — every event rings twice.
           Run `agent-bell uninstall` to keep only the plugin.
```

Detection: plugin presence from `~/.claude/plugins/installed_plugins.json`; manual wiring from
the existing per-config-dir check.

## 7. HTML report

`agent-bell report` renders the log to a **single self-contained HTML file** (no external
requests — no CDN, no fonts, no remote images), writes it to `~/.agent-bell-report.html`, and
opens it with `open`.

Contents: rings per day over the selected window, breakdown by project, split by event type,
and busiest hours. Generated by the same python3 already required — no new dependency.

This is the two-week probe. If it gets opened repeatedly, the session-monitor app is real and
this is its first screen. If it gets opened twice and forgotten, the answer cost a week.

## 8. install/uninstall hardening

Current behavior on an unparseable `settings.json`:

```python
try:    cfg = json.load(open(path))
except: cfg = {}
```

A syntax error therefore causes the user's entire settings file to be **replaced** with a
config containing only agent-bell's hooks. The backup makes it recoverable, but recovery
should not be needed.

**Change:** on a file that exists but does not parse, print a clear error naming the file and
exit non-zero without writing. A missing file still means `cfg = {}` — that is a first
install, which is correct.

## 9. Tests

`test/run.sh` — plain shell, no framework, each case against a throwaway `HOME` in a temp
directory. Runnable locally with one command.

**install / uninstall**
1. install writes both `Notification` and `Stop` hooks
2. uninstall removes both and leaves no empty `hooks` key
3. install run twice produces exactly one agent-bell entry per event
4. pre-existing unrelated hooks survive install and uninstall untouched
5. a backup file is created before any write
6. a malformed `settings.json` aborts with a message, exits non-zero, and **leaves the file
   byte-identical** (section 8)
7. a missing settings.json is created cleanly

**hook — must never break a session**
8. mute flag set → exit 0, no output, no sound
9. unknown argument → exit 0, no output
10. unreadable sound file → exit 0, no output
11. no audio player available → exit 0, no output
12. `silence_when_env` variable set → exit 0, no output
13. in every case above, stdout and stderr are both empty
14. unwritable log path → still exit 0, silent

**config**
15. env var beats config file beats default
16. bare sound name resolves to the system path; absolute path passes through
17. per-project override wins over the global sound for a matching project
18. non-matching project falls back to the global sound
19. a config line that is not `key = value` is ignored rather than executed
20. no `project.` keys and log off → python3 is never spawned (fast path)

**log**
21. one ring appends exactly one correctly-formed TSV line
22. `log off` suppresses the append
23. rotation trims to 10,000 lines once past 20,000

## 10. CI

GitHub Actions, `macos-latest`, running `test/run.sh` on push and PR. One runner — Linux is no
longer a supported target (section 3).

## 11. Maintenance items shipped alongside

| # | Item | Action |
|---|---|---|
| 1 | Tests + CI | Sections 9 and 10 |
| 2 | `~/bin` drift | `~/bin/agent-bell` and `~/bin/agent-bell-hook` become symlinks to the repo, so the author runs what he ships. The cmux guard returns via `silence_when_env` (4.5) |
| 3 | Plugin never dogfooded | Install `agent-bell@braxhughes` from the author's own marketplace, verify the README's steps work verbatim, fix what doesn't. The double-ring risk this exposes is handled by 6.2 |
| 4 | No handoff file | Add `agent_docs/log.md` and a repo `CLAUDE.md` |
| 5 | Ledger | Foundation Card 4 and Discovery Card 2 are still PENDING. **The builder does not grade its own work** — this session writes an evidence file only; grading is a separate `/inspect` session |

## 12. Compatibility

- Existing installs keep working: env vars still win, and an absent config file means today's
  defaults.
- `install` / `uninstall` / `on` / `off` / `status` / `test` keep their current arguments.
- Version → **0.3.0** in `.claude-plugin/plugin.json`, tagged `v0.3.0` with a GitHub release.

## 13. Assumptions taken

Stated rather than asked, and reversible at spec review:

1. **Log defaults to on** (5.3).
2. **The cmux guard is generalized** to `silence_when_env` rather than hardcoding
   `CMUX_SURFACE_ID` (4.5).
3. **Project identity is the directory basename**, not the full path or a git remote (4.4).
