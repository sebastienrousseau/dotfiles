---
render_with_liquid: false
---

# Real-system tests

Unit tests run most commands against stand-ins. A stand-in answers as we
think the real program does, so each area is also used once against the real
one: the real tmux, the sandbox of the system, a real SSH server, a real
firewall. This page says where.

| Area | What is used for real | Where |
|---|---|---|
| `agent` | bubblewrap or Seatbelt: a write in the project arrives, one in the home is refused | `drill-areas.sh`, step `agent` |
| `ai` | mise installs one agent at its pin, and it starts | step `ai` |
| `attest` | an evidence file with this version | step `attest` |
| `cli` | the public registry: install, verify and remove a module | step `cli` |
| `config` | chezmoi: a file is added, changed, synced and rolled back | `drill-day.sh` |
| `doctor` | the checks, and a rollback, on the installed machine | `drill-day.sh` |
| `fleet` | a report signed with SSH, and one that was changed; a command over a real SSH server | steps `fleet_posture`, `fleet_apply` |
| `mcp` | the server, spoken to as a client does | step `mcp` |
| `secret` | a secret kept and read back, and a certificate `ssh-keygen` can read | `drill-day.sh`, step `cert` |
| `security` | the firewall, and on macOS the screen lock | steps `firewall`, `lock` |
| `session` | tmux: a session is made, restored and stopped | step `session` |
| `shell` | the start-up caches of bash, fish and zsh | step `shell` |
| `system` | install and upgrade | `install-routes.yml`, `drill-newcomer.yml` |
| `theme` | a change of theme on the installed machine | `drill-day.sh` |
| `tool` | mise installs a tool, and it runs | step `tool` |
| `top`, `ui` | the programs, in a real terminal | steps `top`, `ui` |

`tools/ci/drill-areas.sh` and `tools/ci/drill-day.sh` run each day on Linux
and macOS in `.github/workflows/drift-detection.yml`. In the first, a step
that fails does not stop the others.

## Run it yourself

The drill changes the home and the system, so it runs only on a machine you
can throw away. `--list` changes nothing:

```bash
tools/ci/drill-areas.sh --list
```

On such a machine, `DRILL_DISPOSABLE=1 tools/ci/drill-areas.sh session agent`
runs two of its steps.

## What is not covered

- Signing in to an AI provider: it needs an account.
- The screen lock on Linux: it needs a desktop.
- Windows: `cross-platform-test.yml` tests its commands on a real Windows;
  these drills are for Linux and macOS.
