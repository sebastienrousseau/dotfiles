<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<p align="center">
  <img src="https://cloudcdn.pro/dotfiles/v2/images/logos/dotfiles.svg" alt=".dotfiles logo" width="128" />
</p>

<h1 align="center">.dotfiles</h1>

<p align="center">
  Declarative dotfiles for macOS, Linux, WSL, and Windows-native PowerShell 7.5+. Multi-shell by default. Sub-100ms <code>dot</code> cold-start. Wallpaper-driven themes. Signed and attested releases. Fleet apply over SSH.
</p>

<p align="center">
  <a href="https://github.com/sebastienrousseau/dotfiles/actions"><img src="https://img.shields.io/github/actions/workflow/status/sebastienrousseau/dotfiles/ci.yml?style=for-the-badge&logo=github" alt="Build" height="28" /></a>
  <a href="https://www.npmjs.com/package/@sebastienrousseau/dotfiles"><img src="https://img.shields.io/npm/v/@sebastienrousseau/dotfiles?style=for-the-badge&color=fc8d62&logo=npm" alt="Registry" height="28" /></a>
  <a href="https://doc.dotfiles.io/"><img src="https://img.shields.io/badge/docs-manual-blue?style=for-the-badge&labelColor=555555&logo=readthedocs" alt="Docs" height="28" /></a>
  <a href="https://scorecard.dev/viewer/?uri=github.com/sebastienrousseau/dotfiles"><img src="https://img.shields.io/ossf-scorecard/github.com/sebastienrousseau/dotfiles?style=for-the-badge&label=OpenSSF%20Scorecard&logo=openssf" alt="OpenSSF Scorecard" height="28" /></a>
  <a href="#license"><img src="https://img.shields.io/badge/license-Apache--2.0%20OR%20MIT-blue.svg?style=for-the-badge" alt="License: Apache-2.0 OR MIT" height="28" /></a>
  <a href="https://github.com/sebastienrousseau/dotfiles/blob/main/docs/POLICIES.md"><img src="https://img.shields.io/badge/toolchain-bash%205.0%20%C2%B7%20chezmoi%202.75.0-93450a.svg?style=for-the-badge&logo=gnubash" alt="Minimum toolchain: bash 5.0, chezmoi 2.75.0" height="28" /></a>
</p>

<p align="center">
  <img src="https://cloudcdn.pro/dotfiles/v2/images/demo-0.2.567.gif" alt="dot run from a checkout in a scratch home: dot help lists the command domains, dot theme show and dot theme list show the current wallpaper theme and the first themes, and dot agent mode lists the four agent profiles" width="100%" />
</p>

---

## Contents

<!-- markdownlint-disable MD051 -->

**Getting started**

- [Install](#install): the pinned installer, Homebrew, AUR, Scoop, Nix, npm, from source
- [Requirements](#requirements): toolchain floor, platforms
- [Quick Start](#quick-start): `dot doctor`, themes and `dot sync` on a fresh install

**The .dotfiles ecosystem**

- [The .dotfiles ecosystem](#the-dotfiles-ecosystem): every program, part and repository of the family

**Library reference**

- [Capabilities at a glance](#capabilities-at-a-glance): the current surface by theme
- [Ecosystem comparison](#ecosystem-comparison): short matrix; full table at [`docs/COMPARISON.md`](docs/COMPARISON.md)
- [Benchmarks](#benchmarks): headline numbers; full table at [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md)
- [Features](#features): module-level capability list
- [Configuration](#configuration): core options
- [Examples](#examples): runnable example index

**Operational**

- [When not to use .dotfiles](#when-not-to-use-dotfiles): limitations
- [Development](#development): make targets, fuzzing, CI
- [Security](#security): guarantees and compliance
- [Documentation](#documentation): all reference docs
- [Stability guarantees](#stability-guarantees): SemVer axis, output stability, minimum toolchain discipline
- [License](#license)

<!-- markdownlint-enable MD051 -->

---

## Install

### On macOS, Linux and WSL

These two lines download the installer of one release, refuse it unless its SHA-256 matches ([why](docs/security/INSTALL_VERIFICATION.md)), and run it. What to have ready on your system, and the steps for Windows, are in [the install guide](docs/guides/INSTALL.md):

```bash
installer_dir="$(mktemp -d)" && curl -fsSLo "$installer_dir/dotfiles-install.sh" https://github.com/sebastienrousseau/dotfiles/releases/download/v0.2.584/dotfiles-install-0.2.584.sh
echo "411171eb52678f8ff2b926a57ed064e7d352ff6c7050cbc40e7a6cb3d656075e  $installer_dir/dotfiles-install.sh" | $(command -v sha256sum || echo shasum -a 256) -c - && bash "$installer_dir/dotfiles-install.sh" --provision
```

It needs `git` and `curl`, clones the release to `~/.dotfiles`, applies it and puts `dot` in `~/.local/bin`; `--provision` also installs the toolchain (packages, fonts, the tools `dot doctor` checks), asks for your password once, and installs Homebrew on a Mac without it. The shell is ready in about five minutes; what a slow connection has not brought by then is installed in the background. mise (`mise use -g github:sebastienrousseau/dotfiles`, then the release's own `install.sh`; `dot system update` moves the pin), Homebrew (`brew install sebastienrousseau/tap/dot`), AUR (`paru -S dot-cli-git`), Scoop, Nix, npm (`npx -p @sebastienrousseau/dotfiles dotfiles-install`) and from-source installs each have a section in the manual's [install methods](docs/manual/02-tutorials/07-install-methods.md).

---

## Requirements

| Requirement | Floor |
| :--- | :--- |
| Shells | bash 5.0+ and zsh 5.8+ (Tier 1); fish, nushell and PowerShell 7.5+ at lower tiers |
| chezmoi | 2.75.0+ (the installer fetches it, checksum-verified) |
| git | 2.34+ (and any current `curl`) |
| Policy | Each floor is what CI runs, and it rises only in a release whose changelog says why: [`docs/MINIMUM-TOOLCHAIN.md`](docs/MINIMUM-TOOLCHAIN.md) |
| Platforms | macOS 15+, Ubuntu 22.04+, Debian 12+, WSL2; Fedora and Arch community-supported; Windows through the native `dot.ps1` on PowerShell 7.5+ for the daily workflow |

---

## Quick Start

```bash
export PATH="$HOME/.local/bin:$PATH"  # or open a new terminal
dot doctor            # audit tools, paths, portability, security
dot theme list        # the shipped themes, and those from your wallpapers
dot theme set maui    # switch every app to one palette, following the OS appearance
dot sync              # apply the source tree; the next shell hydrates its caches
```

`dot help tour` walks through shells, secrets, themes and performance.
Per-machine settings live in `~/.config/chezmoi/chezmoi.toml`
([profiles](docs/reference/PROFILES.md)), features are flags in
`.chezmoidata.toml` ([feature flags](docs/reference/FEATURES.md)), and
upgrades between versions are in
[`docs/operations/MIGRATION.md`](docs/operations/MIGRATION.md).

---

## The .dotfiles ecosystem

One family, one release: every program and part below has the same version
and is released together, so any two that carry one version fit. You install
`dotfiles`, and it brings the others. A name without a link has no repository of its own yet and is in
this one.

<!-- BEGIN GENERATED: docs/ecosystem.toml -->

| Component | Purpose | Use case |
| :--- | :--- | :--- |
| [`dotfiles`](https://github.com/sebastienrousseau/dotfiles) (`chezmoi apply`) | The configuration of your shells, editor, terminal and tools, and the release that holds all the others together | Set up a computer, and keep several the same |
| `dot` | The command that every part below belongs to, and the library that they use | Run, check and repair the setup by one name |
| [`dot-ai`](https://github.com/sebastienrousseau/dot-ai) (`dot ai`) | One screen for all your AI coding agents, with the same keys for each | Work with Claude Code, Codex and others, also from a phone |
| [`dot-ui`](https://github.com/sebastienrousseau/dot-ui) | The tables, lists, menus and steps that `dot` draws | Give a shell script a readable screen |
| [`dot-top`](https://github.com/sebastienrousseau/dot-top) (`dot top`) | What the computer and its AI agents are doing | See which agent takes the processor, the memory or the money |
| [`dot-mcp`](https://github.com/sebastienrousseau/dot-mcp) (`dot mcp`) | A read-only MCP server about your setup, and the audit of the others | Let an agent look at this computer without changing it |
| [`dot-policy`](https://github.com/sebastienrousseau/dot-policy) | Decides what an AI agent may run, above a floor that no setting lowers | Stop an agent before it does harm |
| [`dot-agent`](https://github.com/sebastienrousseau/dot-agent) (`dot agent`) | The modes, checkpoints and the log of AI agents | Say what agents may do, pause and resume them |
| [`dot-fleet`](https://github.com/sebastienrousseau/dot-fleet) (`dot fleet`) | The state, updates and signed reports of many computers, by your own SSH | Manage several computers from one |
| [`dot-secret`](https://github.com/sebastienrousseau/dot-secret) (`dot secret`) | Secrets in the keychain or encrypted with age, and short-lived SSH certificates | Keep keys out of files and of git |
| [`dot-security`](https://github.com/sebastienrousseau/dot-security) (`dot security`) | Firewall, disk encryption, screen lock, DNS, telemetry and USB | Look at and harden a computer |
| [`dot-attest`](https://github.com/sebastienrousseau/dot-attest) (`dot attest`) | A record of what is installed and how it is set up | Prove the state of a computer, and check it later |
| [`dot-tool`](https://github.com/sebastienrousseau/dot-tool) (`dot tool`) | The tools on a computer, with pinned versions, by mise | Install, pin, update and remove them |
| [`dot-session`](https://github.com/sebastienrousseau/dot-session) (`dot session`) | Named tmux sessions that survive a restart | Come back to the work where you left it |
| `dot-theme` (`dot theme`) | One palette for every program, from a wallpaper, for light and dark | Change all colours at one time |
| `dot-doctor` (`dot doctor`) | Health checks, repair, backup and rollback | Find out what is wrong, and put it right |
| `dot-shell` (`dot shell`) | The aliases, history and startup caches of your shells | Keep a shell quick, and find where an alias comes from |
| `dot-system` (`dot system`) | Updates, cleanup and scheduled maintenance | Keep a computer up to date |
| [`dotfiles.github.io`](https://github.com/sebastienrousseau/dotfiles.github.io) | The website [dotfiles.io](https://dotfiles.io) | Read what it is, before you install it |
| [`homebrew-tap`](https://github.com/sebastienrousseau/homebrew-tap) (`brew install`) | The formula that Homebrew reads | Install `dot` with Homebrew |
| [`scoop-bucket`](https://github.com/sebastienrousseau/scoop-bucket) (`scoop install`) | The manifest that Scoop reads | Install `dot` with Scoop on Windows |

<!-- END GENERATED -->

Two more are only here: [`dot-sys`](lib/wasm-tools/README.md), which checks
a record of `dot attest verify` in a sandbox without files or network, and the
[module registry](docs/operations/REGISTRY.md), from which `dot cli install`
takes reusable modules by their SHA-256.

Installing each piece on its own and the drop-in configuration per agent
host and terminal are in [`docs/ECOSYSTEM.md`](docs/ECOSYSTEM.md); what
the repository can show about its own quality, each claim next to the
command that produced it, is in [`docs/ASSURANCE.md`](docs/ASSURANCE.md).

---

## Capabilities at a glance

| Area | Capability | Status |
| :--- | :--- | :--- |
| Wallpaper-driven themes | K-Means clustering in CIELAB extracts terminal palettes from any wallpaper; [WCAG AAA](docs/security/COMPLIANCE.md) contrast enforced; Apple-compatible dynamic HEIC dark/light; 296 shipped themes; `dot theme rebuild` adds your own | Stable |
| AI and MCP native | Agent profiles (`dot agent mode`), MCP policy and registry audit (`dot mcp`), agent card, checkpoints and conformance (`dot agent`), AI commit messages (`dot config save`), the `dot ai` cockpit and local gateway | Stable |
| Cryptographic attestation | Signed commits and tags, machine-readable workstation evidence (`dot attest`), policy-bundle releases, the signing check in `dot doctor`, `dot secret check` | Stable |
| Fleet management | Multi-node status, drift, events, namespaces and RBAC enforcement mode (`dot fleet`); `dot fleet apply` over SSH; `dot fleet push` to bring up a remote host | Stable |
| Self-healing | `dot doctor fix`, `dot doctor rollback`, `dot config export`; chezmoi drift, broken symlinks, missing files, checksum-verified tool recovery | Stable |
| Sub-second startup | Lazy loading, `_cached_eval`, mtime-based cache invalidation, realpath sidecar pins; `dot doctor perf show`, `dot doctor perf measure`, `dot doctor status` | Stable |
| Multi-shell parity | Tier 1 (full): zsh, bash. Tier 2 (bridged): fish. Tier 3 (compatible): nushell. PowerShell as a contract-tested parity target ([`tests/integration/test_shell_parity.sh`](tests/integration/test_shell_parity.sh)) | Tier 1 and 2 stable; nushell Tier 3 |
| Private build caches | Go, pip, uv, and Zig caches live under `~/.cache/dot/builds` via `mise [env]`; Cargo keeps a per-project `./target` (no shared lock), with sccache sharing dependencies and `rust-target-tmp` moving `./target` out of the repository | Stable |
| Encrypted secrets | age and SOPS at rest; macOS Keychain, `pass`, or age-encrypted store selected by policy; `dot secret`, `dot secret check`, `dot secret key new`, `dot secret cert` | Stable |
| Portable runtimes | mise for managed toolchains with a cross-platform `mise.lock`; Nix flake for strict reproducibility; `dot tool`, `dot system update` | Stable |
| Schema-validated config | `.chezmoidata.toml` checked against a JSON Schema in CI; `dot tool export` writes a v1-schema environment manifest; the registry index has its own schema | Stable |
| Supply chain | SHA-pinned actions, Harden Runner, SLSA build provenance, Cosign keyless signing, SPDX SBOM, OpenSSF Scorecard and Best Practices ([evidence for each](docs/security/COMPLIANCE.md)), gitleaks + detect-secrets + TruffleHog, dependency review, CodeQL, Checkov | Stable |

---

## Ecosystem comparison

`chezmoi` is the engine; `.dotfiles` is a distribution on top of a stock
chezmoi source tree, and the only one in this comparison with these
pieces:

| Project | Multi-shell parity | Wallpaper-driven themes | Cryptographic attestation |
| :--- | :---: | :---: | :---: |
| **.dotfiles** | zsh, bash, fish, nushell, PowerShell | yes | yes |
| chezmoi | not applicable: an engine | no | no |
| holman/dotfiles | bash only | no | no |
| nikitabobko/dotfiles | zsh only | no | no |

See [`docs/COMPARISON.md`](docs/COMPARISON.md) for the evidence and complete matrix.

---

## Benchmarks

Two budgets are enforced in CI, each with its method: the `dot` cold
start (`tools/ci/dot-cli-startup-bench.sh`, the fastest of eleven `dot version`
runs after two warm-ups, under a clean `env -i` shell, gated by `dot-cli-bench.yml`) and
interactive shell startup (`dot doctor perf show`, recorded weekly by
`perf-baseline.yml`).

| Scenario | Result | Environment |
| :--- | ---: | :--- |
| `dot version` cold start, fastest of 11 | ≤ 150 ms, or the build fails | Linux, `ubuntu-latest` |
| `dot version` cold start, fastest of 11 | ≤ 200 ms, or the build fails | macOS CI runner |
| `dot version` cold start, fastest of 11 | 23-24 ms (2026-12-18) | local macOS (MacBook Neo), bash 5.3 |
| zsh interactive startup, median | ≤ 250 ms target | `dot doctor perf show` |
| bash interactive startup, median | ≤ 60 ms target | `dot doctor perf show` |

See [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) for methodology and full results.

---

## Features

| | |
| :--- | :--- |
| **Shells and navigation** | Zsh loads in stages through small `rc.d` modules, not one startup script. Fish uses `_cached_eval` and deferred loading. Bash ships full parity with zsh for tooling and aliases. Nushell handles structured workflows (Tier 3). PowerShell keeps cross-platform and WSL sessions on the same baseline with a `pwsh` parity contract in CI. Starship, Zoxide, Atuin, and fzf for navigation and recall. Starship Transient Prompt collapses past prompts to a single glyph on fish; the zsh hook is in place for when upstream lands the matching function ([ADR-010](docs/adr/ADR-010-starship-transient-prompt.md)). |
| **Development and runtimes** | mise manages language versions in user space with a cross-platform `mise.lock` (Linux, macOS, Windows, exact URLs and SHA-256s). Nix Flakes for strict reproducibility when speed is not the priority. Pueue queues long-running tasks instead of extra tabs. Neovim ships as a full Lua editor, not a starter template. Lazygit for terminal git. Build caches (Go, pip, uv, Zig) live under a private `~/.cache/dot/builds`; Cargo keeps a per-project `./target`. `_cached_eval` caches expensive `tool init` output with mtime and realpath invalidation; `EVALCACHE_DISABLE=true` bypasses it. |
| **AI, agents, and MCP** | Agent profiles (`dot agent mode`): ask, plan, apply, audit. Pattern library (`dot ai pattern`): architect, hardener, refactor, bundled in `dot_config/ai/patterns/`. MCP policy enforcement (`dot mcp`). AI commit messages (`dot config save`). `dot ai` keeps threads with Claude, Codex, Copilot, Antigravity, Aider, OpenCode and friends on one screen, and `dot ai install` installs them; `dot ai gateway serve` gives any Anthropic- or OpenAI-protocol tool a local Claude endpoint on your Anthropic API key (subscription routing is an explicit opt-in; see Anthropic's terms in `docs/AI.md`) ([ADR-012](docs/adr/ADR-012-ai-fleet-local-proxy.md), [`docs/AI.md`](docs/AI.md)). Every agent session is logged with a policy hash and an outcome. |
| **Security, trust, governance** | age and SOPS keep secrets encrypted at rest and out of history. SSH ed25519 signing plus trust metadata back every commit. Gitleaks, detect-secrets, TruffleHog, policy checks, and compliance workflows. `dot attest` records machine state, policy, prompt, and model metadata in tracked JSON. No telemetry ([PRIVACY.md](PRIVACY.md)), and [a CI test](tests/unit/qa/test_ai_egress.sh) of the hosts `dot ai` contacts. Telemetry controls and local-first defaults (`dot security telemetry apply`, `dot security dns apply`, `dot security firewall apply`, `dot security usb apply`, `dot security lock apply`, `dot security disk show`). SPDX SBOM and Grype CVE scanning in CI. npm releases authenticate through OIDC trusted publishing with provenance, never a long-lived token. |
| **Themes** | 296 wallpaper-derived themes, dark and light paired; `dot theme`, `dot theme toggle`, `dot theme family`, `dot theme sync` with the OS appearance; `dot theme wallpaper set rotate` and `dot theme wallpaper set sync`. See [Wallpaper-driven themes](docs/manual/01-concepts/03-theme-engine.md#wallpaper-driven-themes). |
| **Fleet and remote** | `dot fleet` status, drift, events, namespace, RBAC enforce mode; `dot fleet apply` runs `dot config update && dot doctor` (or a custom `--cmd`) on every host in `fleet.toml`; `dot fleet push` deploys the environment to a fresh host over SSH; `dot config export` builds an offline archive. |
| **Diagnostics** | `dot doctor` (deep audit, `--ai` analysis), `dot doctor status` dashboard, `dot doctor score`, `dot security score show`, `dot fleet drift`, `dot doctor snapshot new`, `dot doctor metric list` (JSONL observability), `dot shell history list`, `dot tool list --packages`. |
| **Distribution** | Release archives with a `PREFIX` / `DESTDIR` Makefile, man pages generated at build and install time (`dot.1` and one `dot-<domain>.1dot` per domain), generated completions, Homebrew tap, Scoop bucket, AUR, npm, Nix; `dot config uninstall` removes the managed environment. |

---

## Configuration

Defaults live in `defaults/.chezmoidata.toml` (schema-checked by `Lint / Chezmoidata Schema` against [`config/chezmoidata.schema.json`](config/chezmoidata.schema.json)); per-machine overrides go in `~/.config/chezmoi/chezmoi.toml` (`profile = "laptop" | "desktop" | "server" | "minimal"`, `machine`, `default_shell`, `[data.features]`), followed by `dot sync`.

```toml
# defaults/.chezmoidata.toml — repo-wide defaults
dotfiles_version = "0.2.584"

[features]
alias_wrapper = false   # draw `alias` as a table in zsh
dms = true              # Dank Material Shell accents (when linux_desktop = true)
ai_theme_sync = true    # wallpaper-aware AI CLI appearance
linux_desktop = false   # mako, environment.d, dms/matugen, systemd user units
```

Key session variables: `DOTFILES_FAST=1` (skip heavy layers), `DOTFILES_ULTRA_FAST=1` (minimal shell), `DOTFILES_AI=0` (no AI shell helpers, no cockpit build), `DOTFILES_NONINTERACTIVE=1` (CI), `DOTFILES_DEBUG=1` (init timings). Full reference: [`docs/reference/FEATURES.md`](docs/reference/FEATURES.md), [`docs/reference/PROFILES.md`](docs/reference/PROFILES.md), [`docs/manual/03-reference/03-environment.md`](docs/manual/03-reference/03-environment.md), and [`docs/CONFIG_STRATEGY.md`](docs/CONFIG_STRATEGY.md).

---

## Examples

Run every runnable example (bounded by a 60 s timeout and executed in CI by `Examples Contract`):

```bash
make examples
```

The [`examples/`](examples/) directory includes runnable walkthroughs for every `dot` domain (`example-dot-commands`, `example-command-reference`, `example-theme`, `example-secrets`, `example-security`, `example-ai-patterns`, `example-fleet`, `example-platform-contract`, `example-ops`, `example-diagnostics`, `example-install-uninstall`, `example-test-suite`, `example-coverage-gate`, and `mise-plugin-dot/`).

---

## When not to use .dotfiles

- **You want a dependency-free shell config.** `install.sh --provision` installs chezmoi, mise, starship, zoxide, atuin, fzf, and Go for TUI satellites (`--minimal` and `DOTFILES_ULTRA_FAST=1` cut this down, but a single `.zshrc` is lighter).
- **You need full nushell parity.** Nushell is Tier 3 (<5% of the zsh feature set; [ADR-011](docs/adr/ADR-011-nushell-tier3-keep.md)).
- **You need native Windows without WSL to be first-class.** `dot.ps1` covers apply, status, doctor, mise, agents, and fleet; themes and most diagnostics need bash.
- **You need CI-backed Fedora or Arch support.** Both are community-supported: CI installs a release on them, and runs the tests on Ubuntu, Alpine, macOS and Windows ([`docs/reference/SUPPORT_MATRIX.md`](docs/reference/SUPPORT_MATRIX.md)).
- **You do not want `apply` to run scripts.** `chezmoi apply` runs idempotent `run_onchange_*` hooks (previewable with `dot sync --check`); package provisioning runs only with `install.sh --provision`.
- **You need a second human reviewer on every merge.** This is a single-maintainer project gated by CI, DCO, and signed commits.

---

## Development

```bash
make                    # reliability audit: syntax, unit, module coverage, examples, docs + traceability coverage
make test-quick         # the same, with only the tests of what you changed
make test-unit          # unit only
make test-integration   # with integration suites
make examples           # run every example under a timeout
make install            # stage the dot CLI under $(DESTDIR)$(PREFIX) (default /usr/local)
make uninstall

./tests/framework/test_runner.sh --jobs auto   # unit suite, parallel
bash tests/snapshots/test_snapshots.sh         # golden CLI output
bash fuzz/install/fuzz_install.sh                # install.sh under adversarial input
bash tools/docs/generate-command-index.sh --check
bash scripts/verify-release-versions
```

Toolchain setup, the task map, and how to reproduce every CI gate
locally are in [`DEVELOPMENT.md`](DEVELOPMENT.md) and
[`docs/operations/TESTING.md`](docs/operations/TESTING.md). Commit signing,
the DCO trailer, branch names, and the regression-test convention
are in [`CONTRIBUTING.md`](CONTRIBUTING.md). A
[devcontainer](.devcontainer/devcontainer.json) boots to a working
`make` for Codespaces.

Fuzzing (the Go harnesses, ClusterFuzzLite and the `install.sh` harness),
the hardening gates that stand in for Miri, and every workflow with its
trigger are described in [`DEVELOPMENT.md`](DEVELOPMENT.md).

---

## Security

**Reporting:** never open a public issue for a vulnerability — use
[GitHub Security Advisories](https://github.com/sebastienrousseau/dotfiles/security/advisories)
or <security@sebastienrousseau.com>; see
[`SECURITY.md`](SECURITY.md) for the response SLA (Critical: 24 h
initial response, 48 h target; High: 72 h / 7 days; Medium: 5 business days /
30 days; Low: 10 business days / 90 days), the supported-version table, and the
GPG key for encrypted reports
([`docs/security/DISCLOSURE.md`](docs/security/DISCLOSURE.md),
[`docs/security/KEY_ROTATION.md`](docs/security/KEY_ROTATION.md)).

A dotfiles framework is code that runs as you, on every login, on
every machine you own. The posture below closes the vectors that
matter for that shape — remote script execution, secrets at rest,
agents with shell access, and the pipeline that ships it — at the
architectural level, not behind opt-in flags. The full analysis is
[`docs/security/THREAT_MODEL.md`](docs/security/THREAT_MODEL.md), and the controls by surface
(installer, secrets, agents and MCP, supply chain) are in
[`docs/ASSURANCE.md`](docs/ASSURANCE.md).

The project holds the
[OpenSSF Best Practices passing badge](https://www.bestpractices.dev/projects/12840).

Report vulnerabilities according to [`SECURITY.md`](SECURITY.md).

---

## Documentation

**[User Manual](https://doc.dotfiles.io/) · [API reference](docs/manual/command-index.md) · [Development](DEVELOPMENT.md) · [Ecosystem map](docs/ECOSYSTEM.md)**

The same four links open the Documentation section of every repository
in the family. The manual is also on the command line (`dot help --manual`,
`--manual pdf`, `--manual text | less`, `--manual --offline` from the
bundled snapshot); the API reference lists every `dot` subcommand,
generated from the plugin manifests (`man dot` after install);
Development reproduces every CI gate locally; the map says which
component owns what.

The manual is published in nine formats (single- and multi-page
HTML, PDF, EPUB, ASCII text, compressed variants, Markdown source)
and rebuilds on every change from [`docs/manual/`](docs/manual/).

| Document | Covers |
| :--- | :--- |
| [`docs/STRUCTURE.md`](docs/STRUCTURE.md) | Every top-level path, the chezmoi naming contract, where to make which change. |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Startup strategies, `_cached_eval`, lazy hydration, artifact and ultra-fast modes. |
| [`docs/adr/`](docs/adr/README.md) | Decision records, from CI/CD, shell performance, the CLI architecture and multi-shell parity to plugin trust, read-only MCP isolation, the command naming system and the family's version lockstep. |
| [`docs/reference/`](docs/reference/) | Aliases, feature flags, fonts, PowerShell parity, profiles, scripts, support matrix, themes, tools, `dot` utilities. |
| [`docs/security/`](docs/security/README.md) | Threat model, install verification, fuzzing, secrets, encryption, MCP policy, commit signing, CI pinning, egress allowlist, key rotation, release verification, Scorecard, compliance, incident response. |
| [`docs/operations/`](docs/operations/OPERATIONS.md) | Release pipeline, version sync, performance, reliability, coverage, drift, registry, attestation, CI cadence, migration between versions. |
| [`docs/guides/`](docs/guides/INSTALL.md) | Install, theming, Neovim IDE, troubleshooting, WSL2 + Nix. |
| [`docs/ASSURANCE.md`](docs/ASSURANCE.md) | The quality evidence and the security controls by surface. |
| [`docs/COMPARISON.md`](docs/COMPARISON.md) · [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) | The full comparison matrix; benchmark methodology and results. |
| [`docs/POLICIES.md`](docs/POLICIES.md) | Versioning, minimum toolchain and deprecation policy. |
| [`docs/packaging.md`](docs/packaging.md) | For distro maintainers: licence grant, toolchain floors, dependency pin model, offline build/test, signature verification. |
| [`SECURITY.md`](SECURITY.md) · [`GOVERNANCE.md`](GOVERNANCE.md) · [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) | Reporting, decision model, contribution workflow, community expectations. |
| [`CHANGELOG.md`](CHANGELOG.md) | Per-release notes. **The complete record** — every release appears here. |
| [`AGENTS.md`](AGENTS.md) / [`CLAUDE.md`](CLAUDE.md) | Invariants for AI-assisted contributors; `CLAUDE.md` is canonical, `AGENTS.md` is rendered from it. |

---

## Stability guarantees

- **Versioning:** [SemVer](https://semver.org) driven from `defaults/.chezmoidata.toml` (synced by `scripts/version-sync.sh` and verified in CI). Breaking changes in `0.2.x` are called out in `CHANGELOG.md` and [`docs/operations/MIGRATION.md`](docs/operations/MIGRATION.md) with migration scripts under `install/migrate/` ([`GOVERNANCE.md`](GOVERNANCE.md)).
- **Output stability:** Machine-readable outputs carry a schema version ([`docs/schema/dot-env-v1.json`](docs/schema/dot-env-v1.json), [`docs/schema/dot-registry-v1.json`](docs/schema/dot-registry-v1.json), `schemas/cli/*.schema.json`) and are checked against the last release tag in CI; generated artefacts and human-facing CLI snapshots are diffed in CI.
- **CLI contract:** Command names, `--json` shapes, and exit codes (0 ok, 1 warning/fail, 2 critical, 64 usage, 75 transient, 127 unknown/removed, 130 interrupted) are API; renamed commands keep their old name for one release before exiting 127 with a hint ([ADR-020](docs/adr/ADR-020-command-naming-system.md)).
- **Minimum toolchain & deprecations:** Floors rise only with a recorded reason in [`docs/MINIMUM-TOOLCHAIN.md`](docs/MINIMUM-TOOLCHAIN.md) and `CHANGELOG.md`; deprecated aliases list their replacement and removal version in [`docs/reference/ALIASES_DEPRECATIONS.md`](docs/reference/ALIASES_DEPRECATIONS.md). Full policy: [`docs/POLICIES.md`](docs/POLICIES.md).

---

**THE ARCHITECT** ᛫ [Sebastien Rousseau](https://sebastienrousseau.com)
**THE ENGINE** ᛞ [EUXIS](https://github.com/sebastienrousseau/euxis) ᛫ Enterprise Unified Execution Intelligence System

---

## License

Dual-licensed under either:

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE) or <https://www.apache.org/licenses/LICENSE-2.0>)
- MIT License ([LICENSE-MIT](LICENSE-MIT) or <https://spdx.org/licenses/MIT.html>)

at your option.

Copyright &copy; 2015-2026 <a href="https://sebastienrousseau.com/" rel="author">Sebastien Rousseau</a>.
