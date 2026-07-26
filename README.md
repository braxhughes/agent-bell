# agent-bell

**What this is:** sound alerts for Claude Code. A quiet *ping* when an agent needs
you, a *glass* chime when it finishes. So you can walk away from long jobs and let
the Mac call you back.

**Where it lives:** two tiny scripts in `~/bin` (`agent-bell` and `agent-bell-hook`),
wired into Claude Code's settings so they fire on the right events. macOS system
sounds only — nothing installs, nothing runs in the background.

**Commands:**

```
agent-bell on       # sounds on
agent-bell off      # sounds off
agent-bell status   # what's wired, what's playing
agent-bell test     # hear both sounds now
```

**Status: private for now.** Works on this machine; would need an installer and
settings-merge logic before strangers could use it safely.
