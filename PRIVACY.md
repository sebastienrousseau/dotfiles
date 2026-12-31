<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Privacy Policy

`dotfiles` is strictly local-first and free and open-source software (Decision D11).

## Zero Telemetry

- `dotfiles`, the `dot` CLI, and its bundled helpers send **zero telemetry**, analytics, crash reports, or usage pings.
- Network calls occur only when you explicitly invoke a command that fetches a release, package, or tool (such as `install.sh`, `dot system update`, or `dot ai update`), or when you invoke an AI CLI provider that connects to its own API.
- The hosts `dot ai` contacts itself are [listed](docs/AI.md#what-dot-ai-contacts), and a test in CI fails when it tries any other.

## Local Data and Retention (Decision D22)

All operational state stays on your machine, under `$XDG_STATE_HOME/dot` (`~/.local/state/dot`) and `$XDG_CACHE_HOME/dot`. It holds metadata only, never a prompt or an answer, and is never uploaded:

| Store | Purpose | Kept |
| --- | --- | --- |
| `<domain>/log.jsonl` | Commands run and diagnostics (secrets redacted) | 30 days (`DOT_LOG_RETENTION_DAYS`) |
| `ai/serve/usage*.jsonl` | What each request to the AI gateway used and cost | 90 days (`DOT_AUDIT_RETENTION_DAYS`) |
| `security/*.log` | The security audit, and pushes that skipped it | 90 days |
| `fleet/drift-history.jsonl` | The result of each drift check | 90 days |
| `agent/checkpoints/` | The command, folder and settings of an agent run | 90 days |
| `~/.local/share/dotfiles/backups/` | The files an apply changed, for `dot doctor rollback` | the last 10 (`DOTFILES_MAX_BACKUPS`) |
| `~/Library/Logs/dot-theme-auto.log`, `~/Library/Logs/ollama.launchd.log` | What these two background jobs print (macOS) | the last 1 MB at most |

`dot config apply` and `dot sync` drop what is past its time once a day, and so do `dot system clean --logs` and the maintenance job (`dot system schedule`). To delete everything now, delete those folders. `dot` makes no recordings of your sessions.

## Transcripts and Secrets

- `dot-ai-tui` reads local agent transcripts on disk solely to report cost and sessions, and keeps your threads in `~/.local/state/dot/ai`. It sends nothing itself: the agents you talk to contact their own services.
- Secrets managed through `dot secret` are encrypted locally (macOS Keychain, `pass`, or `age`) and redacted from `dot` logs and shell history filters.
