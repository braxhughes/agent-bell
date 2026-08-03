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

1. ~~Foundation Card 4 and Discovery Card 2 remain **PENDING** in
   `~/Projects/agent-os/AUTONOMY_LEDGER.md`. Evidence is written; grading needs `/inspect`
   from a different session — the builder does not grade its own work.~~ **Graded 2026-08-02**
   — Foundation Card 4 (sound cues) **PASS** 3/3; Discovery Card 2 (open-sourcing the three
   tools) **PARTIAL** 6/8. Card 2's remainder is carried forward in the 2026-08-02 entry below.
2. ~~Tag `v0.3.0` and cut the GitHub release **after** the PR merges.~~ **Done 2026-08-02** —
   `v0.3.0` and `v0.3.1` are both tagged and released.

**Post-merge (same session)**

Running the suite on merged main caught a **flaky test** — `played` slept a fixed 0.3s before
reading what the detached audio player had recorded, which passes on an idle machine and fails
on a busy one. Reproduced at ~1 run in 20, fixed to poll with a ceiling, verified with 30
consecutive clean runs. PR #2. Worth remembering: the suite was green in CI and on the branch;
only running it repeatedly surfaced this.

**Next concrete step:** run `/inspect` from `build2` against the two pending ledger cards,
using `docs/evidence/2026-08-01-v0.3.0-evidence.txt`.

---

## 2026-08-02 — v0.3.1 and the overnight soak (Opus 5, acct1, Claude Code)

Three small PRs and one long test run. Nothing new shipped to users except the install docs.

**What shipped**

| PR | Change |
|---|---|
| [#4](https://github.com/braxhughes/agent-bell/pull/4) (`edfca9e`) | Manual install instructions broke in v0.3.0 — fixed |
| [#5](https://github.com/braxhughes/agent-bell/pull/5) (`88990c4`) | `v0.3.1`, tagged and released on GitHub |
| [#6](https://github.com/braxhughes/agent-bell/pull/6) (`33e8f71`) | Test suite stopped leaking a temp directory per sandbox |

**The install bug (#4).** v0.3.0 moved shared logic into `lib/`, but the README still said to
copy `bin/agent-bell` and `bin/agent-bell-hook` and nothing else. Anyone following it got a CLI
that would not start. The behaviour was already right — the bare copy fails loudly and names the
missing file, and the hook still rings its defaults — so this was a docs fix: symlink from the
checkout, which makes `git pull` the upgrade path too. **The real gap:** the tests only ever
exercised the checkout, never the *installed* shape. Five tests now cover it. Suite is at 97.

**The temp-dir leak (#6).** Every `sandbox()` call made a `mktemp` directory and never removed
it — about 35 per run. Invisible at one run. At a thousand it is ~7 directories a second and
roughly 46,000 left behind by morning. `sandbox()` now clears the previous one, an `EXIT` trap
catches the last, and the cleanup is guarded so it can only ever remove a path `mktemp` made.

**The soak.** 1500 runs of `zsh test/run.sh` on `f297902`, 03:38–06:33 PDT, log at
`~/agent-bell-soak.log`.

```
RESULT : 1500 runs, 0 with failures, 0 temp dirs leaked
```

This is the confirmation the PR #2 flaky-player fix actually holds. The old defect reproduced at
about 1 run in 20, which would have surfaced ~75 failures across 1500 runs. Zero is the answer
worth having. Same run confirms the sandbox cleanup: 0 directories left behind.

**Pattern worth keeping:** both defects this session were invisible at n=1 and obvious at n=1000.
Green CI proves the suite passes once. Only volume proves it passes.

**Still open**

1. ~~**Set the GitHub social preview image** — operator action, one upload. `docs/preview.svg` is
   committed, but the repo's Open Graph image was never actually set (`usesCustomOpenGraphImage`
   is `false`, so link cards fall back to GitHub's generic one). It is Settings → General →
   Social preview in the web UI, which is why no agent has done it. This is the remainder of
   Discovery Card 2's **PARTIAL** grade.~~ **Done 2026-08-02** — uploaded by the operator and
   verified: `usesCustomOpenGraphImage` is now `true` and the card serves from
   `repository-images.githubusercontent.com`. That closes agent-bell's share of Discovery
   Card 2; `agent-os-template` and `claude-statusline` are both still `false`.

   **If it ever needs regenerating:** GitHub takes PNG/JPG, not SVG, so `docs/preview.svg` has
   to be rastered first — at 1280×640, or 2560×1280 for retina (both well under the 1 MB cap).
   Nothing on this machine renders it correctly out of the box: there is no `rsvg-convert`,
   `inkscape`, or ImageMagick, and `qlmanage -t` pads the output to a square and clips the right
   edge. What worked was a throwaway Swift tool that loads the SVG in a `WKWebView` sized to the
   target and snapshots it — which is also the only way the `-apple-system` headings render in
   the font they were designed for.

**Next concrete step:** no code is blocked. The open question is the **menu bar app go/no-go on
2026-08-15** — decided by whether `agent-bell report` sees repeat use between now and then. Two
weeks of real ring data, then answer it honestly either way.
