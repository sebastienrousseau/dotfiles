---
render_with_liquid: false
title: "PowerShell parity matrix"
description: "What works on Windows-native PowerShell 7.5+ vs the bash surface."
---

# PowerShell parity matrix

This document tracks what is supported on Windows-native PowerShell 7.5+ compared to the bash/zsh surface that ships on macOS and Linux. PowerShell is a supported target, and this page says what that covers.

## Support tiers

| Tier | Meaning | Examples |
|---|---|---|
| **Full** | Native PowerShell path; tested in CI on `windows-latest`. | `dot version`, `dot help`, `dot agent context check`. |
| **WSL-bridged** | Runs under WSL2 bash with the same UX as Linux. | All `dot` subcommands, the test suite, the cold-start bench. |
| **Bash-bridged** | The PowerShell dispatcher delegates to Git Bash or WSL bash and fails clearly when bash is unavailable. Old command names are always bridged, so they warn and expire exactly as on macOS and Linux. | `dot cli list --available`, `dot fleet apply`, Unix-specific diagnostics. |
| **N/A** | The command targets a Unix-only surface and is not exposed on PowerShell. | Wallpaper-driven theming via macOS `defaults`; the Unix-only `lock-configs` alias (`scripts/security/lock-configs.sh`). |

A native view answers exactly the words in the table below. With one word or option more (`dot doctor score show`, `dot tool list --help`) the command goes to `bin/dot`, so nothing you type is ignored; without bash it says so and exits 2.

## Commands per domain

What CI has seen on `windows-latest`, and what it has not. It is generated
from the plugin manifests and the cases that run, so a command without a case
is listed as one, not as working.

- **Without bash**: `bin/dot.ps1` answers it itself. `tools/ci/windows-native-commands.ps1`
  runs each as written here with no bash on `PATH`; `apply` and `sync` with
  `--dry-run` only. `dot version` and `dot help` belong to no domain and work
  this way too. `dot tool list` does with mise, which the runner has not.
- **Git Bash: report**: `--json` printed a report with the fields it has on
  Linux, from `bin/dot` and through `bin/dot.ps1` (`tools/ci/diff-cli-transcripts.py`).
  Its values are not compared, and it ran in an empty home.
- **Git Bash: no report**: `--json` gave the same answer as on Linux, which was
  no report, because the empty home lacks what is in brackets. That the command
  works once it is there is not shown.
- **Git Bash: `--help` only**: the help was the same as on Linux; the command
  itself did not run.
- **Git Bash: no case**: a command that changes something. Nothing ran.

<!-- BEGIN GENERATED: tools/docs/gen_windows_parity.py -->
<!-- Do not edit: run `make generate` after changing a manifest or tools/ci/windows-parity.json. -->

| Domain | Without bash | Git Bash: report | Git Bash: no report | Git Bash: `--help` only | Git Bash: no case |
|---|---|---|---|---|---|
| `agent` | `dot agent context check`, `dot agent context show` | `card show`, `skill list`, `skill check`, `card check` | `budget show` (no `dot-policy`) | `status`, `check`, `export`, `mode list`, `mode show`, `context show`, `log show`, `checkpoint list`, `policy show`, `delegate list`, `context check` | `run`, `suspend`, `resume`, `mode set`, `checkpoint save`, `skill install`, `delegate run`, `context apply`, `mode run` |
| `ai` | — | `inventory show` | `open` (no agent session), `cost show` (no `dot-ai`), `gateway show` (no gateway token), `gateway export` (no `--output`), `status` (no agent session) | `list`, `gateway serve`, `check`, `ask`, `pattern list`, `pattern show`, `policy show`, `policy check`, `pattern export`, `wait` | `install`, `update`, `start`, `run`, `login`, `pattern edit`, `send` |
| `attest` | — | `show`, `export` | `verify` (no wasmtime) | — | — |
| `cli` | — | — | `hook status` (no agent session) | `list`, `show`, `verify`, `completion show`, `registry show`, `hook check` | `install`, `update`, `remove`, `new`, `registry set`, `hook run`, `hook install`, `hook remove` |
| `config` | `dot status`, `dot diff`, `dot apply`, `dot sync`, `dot cd` | `profile show` | — | `status`, `diff`, `check`, `export`, `path show` | `apply`, `sync`, `update`, `edit`, `add`, `save`, `init`, `uninstall`, `profile set`, `import` |
| `doctor` | `dot doctor` | `status`, `check`, `score show`, `snapshot list`, `perf show`, `drift show`, `report show` | — | `perf measure`, `conflict list`, `metric list` | `fix`, `backup`, `restore`, `rollback`, `snapshot new` |
| `fleet` | `dot fleet status` | `status`, `posture show` | `posture export` (no signing key), `posture verify` (no file named) | `drift show`, `namespace list`, `log show`, `policy show` | `apply`, `push`, `policy set` |
| `mcp` | — | `list`, `check` | — | `serve` | — |
| `secret` | — | `status`, `key list` | — | `list`, `show`, `export`, `check`, `cert list`, `provider show` | `init`, `edit`, `new`, `set`, `key new`, `cert new`, `cert remove` |
| `security` | — | `status`, `score show`, `firewall show`, `telemetry show`, `dns show`, `lock show`, `usb show` | — | `policy show`, `disk show` | `firewall apply`, `telemetry apply`, `dns apply`, `lock apply`, `usb apply` |
| `session` | — | — | — | `select`, `list`, `open` | `new`, `stop`, `restore` |
| `shell` | — | `status` | — | `history list`, `alias list`, `alias check`, `alias show`, `alias status`, `alias export` | `update`, `clean` |
| `system` | — | `show` | `settings show` (macOS and Linux only), `icloud status` (no dotfiles source) | `status`, `schedule list` | `update`, `clean`, `schedule set`, `schedule run`, `settings apply`, `icloud apply` |
| `theme` | — | `font list` | — | `show`, `list` | `set`, `wallpaper set`, `font install` |
| `tool` | `dot tool list` | — | `list` (no mise) | `export` | `install`, `update`, `remove`, `set`, `new` |
| `top` | — | — | `record show` (Linux and macOS only), `report show` (Linux and macOS only) | — | `record start` |
| `ui` | — | — | — | `show`, `select`, `table show` | `run` |

<!-- END GENERATED -->

WSL 2 runs the Linux `bin/dot`, and the same cases are compared there.

## Outside `dot`

| What | Windows-native | WSL2 | macOS | Linux |
|---|---|---|---|---|
| `lock-configs` / `unlock-configs` aliases (not a `dot` command) | N/A (Windows ACL model differs; tracked) | N/A | Full (`chflags uchg`) | Full (`sudo chattr +i`) |
| Shell startup integration | Full (`Microsoft.PowerShell_profile.ps1` ships) | Full (zsh, bash, fish) | Full (zsh, bash, fish, nu) | Full (zsh, bash, fish, nu) |

## What CI verifies

| Check | Platforms |
|---|---|
| `dot version` exits 0 | windows-latest, ubuntu-latest, macos-latest, macos-15 |
| `dot help` exits 0 | windows-latest, ubuntu-latest, macos-latest, macos-15 |
| `dot agent context check` exits 0 | windows-latest (native), ubuntu-latest, macos-latest, macos-15 |
| Native module import, agent-body sync, harness inventory, doctor baseline, and chezmoi diff | windows-latest |
| Native dispatcher version, help, and agent context check | windows-latest |
| Every command `bin/dot.ps1` answers itself, with no bash on `PATH` (`tools/ci/windows-native-commands.ps1`) | windows-latest |
| Every read command's `--help` and `--json` fields, and unknown words and options, answer as on Linux (`tools/ci/diff-cli-transcripts.py`) | windows-latest (PowerShell 7.6 and Git Bash), PowerShell 7.5.0, macos-latest, `alpine:3.22`, `ubuntu:22.04` |
| The profile starts without an error, finds programs, and keeps each session's `PATH` with mise active (`tools/ci/powershell-profile-start.ps1`) | windows-latest (PowerShell 7.6 and Windows PowerShell 5.1) |
| PowerShell ≥ 7.5 | windows-latest (smoke test at `tools/ci/windows-smoke-test.ps1`) |
| PSScriptAnalyzer Error-level findings | windows-latest |
| `chezmoi --version` exits 0 | windows-latest (via scoop), all Unix matrices |
| `bash tools/ci/dot-cli-startup-bench.sh` fastest of 11 < 200ms | macos-latest |
| `bash tools/ci/dot-cli-startup-bench.sh` fastest of 11 < 150ms | ubuntu-latest |

## Known parity gaps

These do not work on Windows without WSL or Git Bash:

1. **Registry and fleet mutation.** Verified registry installation and multi-node fleet application still use the explicit bash bridge.
2. **Wallpaper-driven theming.** Native Windows wallpaper extraction and application are not implemented.
3. **Windows config locking.** There is no ACL/EFS equivalent of the Unix immutable-file operation.
4. **Authenticode signing.** Release provenance covers the archive, but `bin/dot.ps1` (and the `dot.cmd` shim the Scoop package adds) are not Authenticode-signed for enterprise execution policies.

## Source-of-truth files

- `.github/workflows/ci.yml` — `test-windows` job (pwsh + scoop + chezmoi + smoke)
- `tools/ci/windows-smoke-test.ps1` — the actual gate
- `bin/dot.ps1` and `scripts/dot/powershell/Dot.psm1` — native dispatcher and cmdlets
- `defaults/dot_config/powershell/Microsoft.PowerShell_profile.ps1.tmpl` — deployed profile
- `lib/dot/platform.sh` — the dot_path_to_unix/native bridge (H9 audit fix)

## Why this matters

The 2026 trend brief flagged Windows-as-first-class as the highest-leverage move post-Codex-Windows-GA (launched 2026-03-04 with 500k waitlist → 2M WAU in 4 weeks). PowerShell 7.4 LTS reaches end of support on 2026-11-10; the gate already requires 7.5+.

Generated 2026-05-16 alongside the round-2 hard audit. Maintained: when adding a `dot` subcommand, update this matrix in the same PR.
