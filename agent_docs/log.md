# agent-bell — progress log

Append-only. Newest entry at the bottom. Every session ends by adding one.

---

## 2026-08-01 — v0.3.0 (Opus 5, acct1, Claude Code)

**Branch:** `feat/v0.3.0-config-log-tests` → https://github.com/braxhughes/agent-bell/pull/1
(CI green on `macos-latest`, 92 passed / 0 failed)

**What shipped**

| Area | Change |
|---|---|
| Config | `~/.agent-bell.conf`, parsed not sourced. Precedence: env → file → default |
| Sounds | `agent-bell sounds` / `set`, per-project overrides via `project.<name>.<event>` |
| Log | One TSV line per ring to `~/.agent-bell.log`, on by default |
| Report | `agent-bell report` — self-contained HTML, no external requests |
| Status | Recent-rings section; warns when plugin + manual are both wired |
| Fix | `install` no longer replaces an unparseable `settings.json` |
| Guard | `silence_when_env` restores the cmux behaviour the OSS version dropped |
| Tests | 92 cases in `test/run.sh` — the project's first. CI on `macos-latest` |
| Scope | macOS only; `paplay`/`aplay` branches removed |

**Task 0 finding, and the reason for all of it:** a probe wired alongside the real hook proved
that **zero `AGENT_BELL_*` variables reach a hook spawned by the desktop app**. The README's
env-var config table was non-functional on the surface used most. Full capture summary is in
`docs/superpowers/specs/2026-08-01-agent-bell-v0.3.0-design.md`.

**Also learned:** agent-bell is scoped per config directory, not per app. Cursor ships its own
`claude` binary that reads `~/.claude/settings.json`, which is why the bell rang there with no
setup. There is no per-app state, so no per-app UI is possible — the ring log is the honest
version of that idea.

**Deliberately not done**

- **Log rotation** (spec §5.4). At one line per ring it takes years to matter, `log clear`
  exists, and untested logic that trims a user's file is a worse risk than a large file.
- **The menu bar app.** The ring log is deliberately its data layer. Revisit around
  2026-08-15 with two weeks of real data: if `agent-bell report` gets opened repeatedly, the
  session monitor is a real product; if not, the question cost a week instead of a quarter.

**Still open**

1. Foundation Card 4 and Discovery Card 2 remain **PENDING** in
   `~/Projects/agent-os/AUTONOMY_LEDGER.md`. Evidence is written; grading needs `/inspect`
   from a different session — the builder does not grade its own work.
2. Tag `v0.3.0` and cut the GitHub release **after** the PR merges.

**Post-merge (same session)**

Running the suite on merged main caught a **flaky test** — `played` slept a fixed 0.3s before
reading what the detached audio player had recorded, which passes on an idle machine and fails
on a busy one. Reproduced at ~1 run in 20, fixed to poll with a ceiling, verified with 30
consecutive clean runs. PR #2. Worth remembering: the suite was green in CI and on the branch;
only running it repeatedly surfaced this.

**Next concrete step:** run `/inspect` from `build2` against the two pending ledger cards,
using `docs/evidence/2026-08-01-v0.3.0-evidence.txt`.
