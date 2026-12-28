<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Privacy Policy

`dotfiles` is strictly local-first and free and open-source software (Decision D11).

## Zero Telemetry

- `dotfiles`, the `dot` CLI, and its bundled helpers send **zero telemetry**, analytics, crash reports, or usage pings.
- Network calls occur only when you explicitly invoke a command that fetches a release, package, or tool (such as `install.sh`, `dot system update`, or `dot ai update`), or when you invoke an AI CLI provider that connects to its own API.
- The hosts `dot ai` contacts itself are [listed](docs/AI.md#what-dot-ai-contacts), and a test in CI fails when it tries any other.

## Local Data and Retention (Decision D22)

All operational state stays on your machine under `$XDG_STATE_HOME/dot` and `$XDG_CACHE_HOME/dot` (metadata only, never uploaded):

| Store | Purpose | Default Retention |
| --- | --- | --- |
| Session recordings | Local diagnostic replays | 14 days |
| `dot` operational logs (`log.v1`) | Command execution and diagnostics (secrets redacted) | 30 days |
| AI cost and audit logs | Local spend tracking and policy decisions | 90 days |

## Transcripts and Secrets

- `dot-ai-tui` reads local agent transcripts on disk solely to render your local dashboard; nothing is transmitted off-host.
- Secrets managed through `dot secret` are encrypted locally (macOS Keychain, `pass`, or `age`) and redacted from `dot` logs and shell history filters.
