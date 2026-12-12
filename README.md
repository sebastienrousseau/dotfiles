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
  <a href="https://github.com/sebastienrousseau/dotfiles/blob/main/docs/POLICIES.md"><img src="https://img.shields.io/badge/toolchain-bash%205.0%20%C2%B7%20chezmoi%202.74.1-93450a.svg?style=for-the-badge&logo=gnubash" alt="Minimum toolchain: bash 5.0, chezmoi 2.74.1" height="28" /></a>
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

- [The .dotfiles ecosystem](#the-dotfiles-ecosystem): `dot`, its satellites and the module registry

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

### As a Bash library

Not published on its own: `lib/dot`, the Bash library behind `dot`, is the SDK its plugins source. Install the framework with the installer, pinned to a release and refused unless its SHA-256 matches ([why](docs/security/INSTALL_VERIFICATION.md)):

```bash
installer_dir="$(mktemp -d)" && curl -fsSLo "$installer_dir/dotfiles-install.sh" https://github.com/sebastienrousseau/dotfiles/releases/download/v0.2.568/dotfiles-install-0.2.568.sh
echo "d4f21a72b2b4d3586d2163220e91e91bd9ad2a1be71f9b56296fdfcdef7a65bf  $installer_dir/dotfiles-install.sh" | $(command -v sha256sum || echo shasum -a 256) -c - && bash "$installer_dir/dotfiles-install.sh" --provision
```

It needs `git` and `curl`, clones the release to `~/.dotfiles`, applies it and puts `dot` in `~/.local/bin`; `--provision` also installs the toolchain (packages, fonts, the tools `dot doctor` checks). mise (`mise use -g github:sebastienrousseau/dotfiles`, then the release's own `install.sh`; `dot system update` moves the pin), Homebrew (`brew install sebastienrousseau/tap/dot`), AUR (`paru -S dot-cli-git`), Scoop, Nix, npm (`npx -p @sebastienrousseau/dotfiles dotfiles-install`) and from-source installs each have a section in the manual's [install methods](docs/manual/02-tutorials/07-install-methods.md).

---

## Requirements

| Requirement | Floor |
| :--- | :--- |
| Shells | bash 5.0+ and zsh 5.8+ (Tier 1); fish, nushell and PowerShell 7.5+ at lower tiers |
| chezmoi | 2.74.1+ (the installer fetches it, checksum-verified) |
| git | 2.34+ (and any current `curl`) |
| Policy | Each floor is what CI runs, and it rises only in a release whose changelog says why: [`docs/MINIMUM-TOOLCHAIN.md`](docs/MINIMUM-TOOLCHAIN.md) |
| Platforms | macOS 15+, Ubuntu 22.04+, Debian 12+, WSL2; Fedora and Arch community-supported; Windows through the native `dot.ps1` on PowerShell 7.5+ for the daily workflow |

---

## Quick Start

```bash
export PATH="$HOME/.local/bin:$PATH"  # or open a new terminal
dot doctor            # audit tools, paths, portability, security
dot theme list        # the themes generated from this machine's wallpapers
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

One repository, one release train: the `dot` framework plus five
satellites that ship inside it and version with it. The version
number in `defaults/.chezmoidata.toml` is the compatibility contract:
CI's `Generators / version-consistency` job checks it against every
human-visible version surface (among them `package.json`, `bin/dot`,
the `bento` banner, this README's badge, `CLAUDE.md`
and [`AGENTS.md`](AGENTS.md)) on every push to `main`.

| Component | Purpose | Use case |
| :--- | :--- | :--- |
| **`dot`** ([`bin/dot`](bin/dot) + [`lib/dot`](lib/dot/README.md)) | Bash dispatcher and shared library — lifecycle, diagnostics, themes, secrets, fleet, agents | Everything below; also shipped alone as the release archive. |
| **`dot-ui`** ([`defaults/dot_local/share/dot-ui`](defaults/dot_local/share/dot-ui)) | Go renderer for tables, pickers, and progress used by `dot` | Consistent terminal UI across every subcommand; built on apply by a `run_onchange` hook. |
| **`dot-ai-tui`** ([`defaults/dot_local/share/dot-ai-tui`](defaults/dot_local/share/dot-ai-tui)) | Go Bubble Tea cockpit behind `dot ai` | Install, run, chat with, and meter Claude, Codex, Copilot, Aider, OpenCode and friends from one screen. |
| **`dot mcp`** ([`docs/security/MCP_POLICY.md`](docs/security/MCP_POLICY.md)) | MCP policy, supply-chain, and registry audit over `mcp-policy.json` / `mcp-registry.json` | Keep Model Context Protocol servers inside an allowlist before an agent touches them. |
| **`dot-mcp`** ([`defaults/dot_local/share/dot-mcp`](defaults/dot_local/share/dot-mcp)) | Go stdio MCP server behind `dot mcp serve` — JSON-RPC 2.0, four read-only tools, five resources | Let an MCP client audit this workstation's policy, agent mode, attestation and drift without being able to change it. |
| **`dot-sys`** ([`lib/wasm-tools`](lib/wasm-tools/README.md)) | Rust crate built for `wasm32-wasip1` and run under `wasmtime` | `dot attest verify`: check a workstation evidence record in a sandbox with no filesystem, network or environment, so the verdict does not depend on the machine being reviewed. |
| **Module registry** ([`docs/operations/REGISTRY.md`](docs/operations/REGISTRY.md)) | JSON index of reusable dotfile modules, schema at [`docs/schema/dot-registry-v1.json`](docs/schema/dot-registry-v1.json) | `dot cli list --available` and `dot cli install` with SHA-256-verified archives and a chezmoi preview before apply. The published index carries this repository's own modules (`ai-policy-pack`, `claude-statusline`), and `--available` lists the whole index (a search term is ignored). |

Installing each piece on its own and the drop-in configuration per agent
host and terminal are in [`docs/ECOSYSTEM.md`](docs/ECOSYSTEM.md); what
the repository can show about its own quality, each claim next to the
command that produced it, is in [`docs/ASSURANCE.md`](docs/ASSURANCE.md).

---

## Capabilities at a glance

| Area | Capability | Status |
| :--- | :--- | :--- |
| Wallpaper-driven themes | K-Means clustering in CIELAB extracts terminal palettes from any wallpaper; WCAG AAA enforced; Apple-compatible dynamic HEIC dark/light; 296 generated themes; `dot theme rebuild` | Stable |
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
| Supply chain | SHA-pinned actions, Harden Runner, SLSA L3 provenance, Cosign keyless signing, SPDX SBOM, OpenSSF Scorecard and Best Practices, gitleaks + detect-secrets + TruffleHog, dependency review, CodeQL, Checkov | Stable |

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
start (`tools/ci/dot-cli-startup-bench.sh`, median of eleven `dot version`
runs under a clean `env -i` shell, gated by `dot-cli-bench.yml`) and
interactive shell startup (`dot doctor perf show`, recorded weekly by
`perf-baseline.yml`).

| Scenario | Result | Environment |
| :--- | ---: | :--- |
| `dot version` cold start, median of 11 | ≤ 150 ms budget, met on every green run | Linux, `ubuntu-latest` |
| `dot version` cold start, median of 11 | ≤ 200 ms budget, met on every green run | macOS CI runner |
| `dot version` cold start, median of 11 | ~47 ms | local macOS, bash 5.x |
| zsh interactive startup, mean | ≤ 250 ms target | `dot doctor perf show` |
| bash interactive startup, mean | ≤ 60 ms target | `dot doctor perf show` |

See [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) for methodology and full results.

---

## Features

| | |
| :--- | :--- |
| **Shells and navigation** | Zsh loads in stages through small `rc.d` modules, not one startup script. Fish uses `_cached_eval` and deferred loading. Bash ships full parity with zsh for tooling and aliases. Nushell handles structured workflows (Tier 3). PowerShell keeps cross-platform and WSL sessions on the same baseline with a `pwsh` parity contract in CI. Starship, Zoxide, Atuin, and fzf for navigation and recall. Starship Transient Prompt collapses past prompts to a single glyph on fish; the zsh hook is in place for when upstream lands the matching function ([ADR-010](docs/adr/ADR-010-starship-transient-prompt.md)). |
| **Development and runtimes** | mise manages language versions in user space with a cross-platform `mise.lock` (Linux, macOS, Windows, exact URLs and SHA-256s). Nix Flakes for strict reproducibility when speed is not the priority. Pueue queues long-running tasks instead of extra tabs. Neovim ships as a full Lua editor, not a starter template. Lazygit for terminal git. Build caches (Go, pip, uv, Zig) live under a private `~/.cache/dot/builds`; Cargo keeps a per-project `./target`. `_cached_eval` caches expensive `tool init` output with mtime and realpath invalidation; `EVALCACHE_DISABLE=true` bypasses it. |
| **AI, agents, and MCP** | Agent profiles (`dot agent mode`): ask, plan, apply, audit. Pattern library (`dot ai pattern`): architect, hardener, refactor, bundled in `dot_config/ai/patterns/`. MCP policy enforcement (`dot mcp`). AI commit messages (`dot config save`). The `dot ai` cockpit installs and runs Codex, Copilot, Antigravity, Aider, OpenCode and friends from one Bubble Tea TUI; `dot ai gateway serve` gives any Anthropic- or OpenAI-protocol tool a local Claude endpoint on your Anthropic API key (subscription routing is an explicit opt-in; see Anthropic's terms in `docs/AI.md`) ([ADR-012](docs/adr/ADR-012-ai-fleet-local-proxy.md), [`docs/AI.md`](docs/AI.md)). Every agent session is logged with a policy hash and an outcome. |
| **Security, trust, governance** | age and SOPS keep secrets encrypted at rest and out of history. SSH ed25519 signing plus trust metadata back every commit. Gitleaks, detect-secrets, TruffleHog, policy checks, and compliance workflows. `dot attest` records machine state, policy, prompt, and model metadata in tracked JSON. Telemetry controls and local-first defaults (`dot security telemetry apply`, `dot security dns apply`, `dot security firewall apply`, `dot security usb apply`, `dot security lock apply`, `dot security disk show`). SPDX SBOM and Grype CVE scanning in CI. npm releases authenticate through OIDC trusted publishing with provenance, never a long-lived token. |
| **Themes** | 296 wallpaper-derived themes, dark and light paired; `dot theme`, `dot theme toggle`, `dot theme family`, `dot theme sync` with the OS appearance; `dot theme wallpaper set rotate` and `dot theme wallpaper set sync`. See [Wallpaper-driven themes](docs/manual/01-concepts/03-theme-engine.md#wallpaper-driven-themes). |
| **Fleet and remote** | `dot fleet` status, drift, events, namespace, RBAC enforce mode; `dot fleet apply` runs `dot sync` (or a custom `--cmd`) on every host in `fleet.toml`; `dot fleet push` deploys the environment to a fresh host over SSH; `dot config export` builds an offline archive. |
| **Diagnostics** | `dot doctor` (deep audit, `--ai` analysis), `dot doctor status` dashboard, `dot doctor score`, `dot security score show`, `dot fleet drift`, `dot doctor snapshot new`, `dot doctor metric list` (JSONL observability), `dot shell history list`, `dot tool list --packages`. |
| **Distribution** | Release archives with a `PREFIX` / `DESTDIR` Makefile, man pages generated at build and install time (`dot.1` and one `dot-<domain>.1` per domain), generated completions, Homebrew tap, Scoop bucket, AUR, npm, Nix; `dot config uninstall` removes the managed environment. |

---

## Configuration

<details>
<summary><b>Machine data (<code>.chezmoidata.toml</code>)</b></summary>

```toml
# defaults/.chezmoidata.toml — repo-wide defaults, schema-checked in CI
dotfiles_version = "0.2.568"

[features]
alias_wrapper = false   # confirm destructive aliases
dms = true              # Dank Material Shell accents (niri borders, GTK) via dot-theme-sync
ai_theme_sync = true    # wallpaper-aware AI CLI appearance
zellij = false
linux_desktop = false   # mako, environment.d and systemd user units

[tools]
node_manager = "mise"   # mise | fnm | nvm
```

`dot secret` also reads an optional `[secrets.policy]` table
(`provider = "auto" | "macos-keychain" | "pass" | "plain-enc"`,
`auto_load`) from this file; a `[data.secrets.policy]` table in `~/.config/chezmoi/chezmoi.toml` (written by `scripts/ops/setup.sh`) overrides it for one host, and `DOTFILES_SECRETS_PROVIDER` overrides both.

The `Lint / Chezmoidata Schema` job fails a merge on a wrong type
(a non-boolean flag, an unknown `default_shell` or `node_manager`).
It does not catch a misspelt flag or profile name: unknown flags
and custom profiles are allowed
([`config/chezmoidata.schema.json`](config/chezmoidata.schema.json)).

</details>

<details>
<summary><b>Per-machine overrides (<code>~/.config/chezmoi/chezmoi.toml</code>)</b></summary>

```toml
[data]
profile = "laptop"        # laptop | minimal | server
machine = "work-macbook"
default_shell = "zsh"

[data.features]
linux_desktop = false
```

Hardware presets (`macbook-t2`, `surface-pro`, `geekom-a9`) live in
`defaults/.chezmoidata/hardware.toml` and are selected with
`machine = "<preset>"`. Run `dot sync` after editing.

</details>

<details>
<summary><b>Session flags</b></summary>

| Variable | Default | Effect |
|---|---|---|
| `DOTFILES_FAST=1` | 0 | Skip heavy layers (zinit, completions) |
| `DOTFILES_ULTRA_FAST=1` | 0 | Bare minimum shell (aliases + prompt) |
| `DOTFILES_AI=1` | 1 (exported by the shipped zsh, bash, fish, nu and pwsh profiles) | `1` loads the zsh AI helper scripts; `1` also lets apply build `dot-ai-tui` (`0` is off) |
| `DOTFILES_PROFILE` | the chezmoi `profile` | Read by the OS tuning scripts (`scripts/tuning/`); `.zshrc` re-exports it from the chezmoi profile on every start |
| `DOTFILES_NONINTERACTIVE=1` | unset | Skip prompts (CI) |
| `DOTFILES_SILENT=1` | unset | Suppress non-error output |
| `DOTFILES_SOURCE_DIR` | `~/.dotfiles` | Override the source directory |
| `DOTFILES_WALLPAPER_DIR` | `~/Pictures/Wallpapers` | Custom wallpaper directory |
| `DOTFILES_DEBUG=1` | unset | Print shell-init timing to stderr |

The complete list is
[`docs/manual/03-reference/03-environment.md`](docs/manual/03-reference/03-environment.md);
the strategy for choosing chezmoi data over Nix over runtime flags is
[`docs/CONFIG_STRATEGY.md`](docs/CONFIG_STRATEGY.md).

</details>

---

## Examples

Run all examples (each one is bounded by a 60 s timeout and executed
in CI by the `Examples Contract` job):

```bash
make examples
```

<details>
<summary><b>Selected examples</b></summary>

| Category | Example | Purpose |
| :--- | :--- | :--- |
| **CLI** | `example-dot-commands` | `dot` CLI command modules |
| | `example-command-reference` | Complete `dot` command reference, one usage line per public command |
| | `example-cli-utilities` | CLI utility scripts deployed to `~/.local/bin` |
| | `example-functions` | Shell function library categories |
| **Operations** | `example-install-uninstall` | Installation and uninstall scripts |
| | `example-ops` | Operations and maintenance scripts |
| | `example-diagnostics` | Diagnostics and health-check utilities |
| | `example-platform-contract` | `lib/dot/platform.sh`: platform id, host OS, the portability contract |
| | `example-fleet` | Fleet management (multi-machine dotfiles operations) |
| **Themes** | `example-theme` | Theme and wallpaper engine |
| **Security** | `example-secrets` | Encrypted secrets (age) management |
| | `example-security` | Security operations and hardening scripts |
| | `example-git-hooks` | The hook installer and the pre-push reliability gate |
| **AI** | `example-ai-patterns` | The `dot ai` fleet: command surface, steering styles, gateway |
| **Quality** | `example-test-suite` | Running the unit and integration suites |
| | `example-testing-framework` | Testing framework capabilities: assertions and mocks |
| | `example-coverage-gate` | The module coverage gate |
| | `example-qa` | Quality assurance and validation scripts |
| **Packaging** | `mise-plugin-dot/` | A mise plugin that installs `dot` |

The full set, including one `example-dot-*` script per `dot` area,
is in [`examples/`](examples/).

</details>

---

## When not to use .dotfiles

A few cases where another tool fits better, listed because the
short answer is "we don't do that" rather than because of a
disagreement on priorities.

- **You want a dependency-free shell config.** The full setup
  (`install.sh --provision`) brings chezmoi, mise, starship, zoxide,
  atuin, fzf, and a Go toolchain for the TUI satellites. Leaving out
  `--provision` (or passing `--minimal`) and `DOTFILES_ULTRA_FAST=1`
  cut that down, but the framework assumes it may install things. A
  single `.zshrc` is lighter.

- **You need full parity on nushell.** Nushell is Tier 3: simple
  aliases plus bash-delegated functions, under 5% of the zsh feature
  set, kept deliberately as a reference target
  ([ADR-011](docs/adr/ADR-011-nushell-tier3-keep.md)).

- **You need Windows without WSL to be first-class.** The native
  `dot.ps1` covers the daily workflow (apply, status, doctor, mise,
  agents, fleet status); themes, `dot doctor fix`, and most diagnostics still
  need bash. Windows CI verifies the PowerShell surface, not the
  whole CLI.

- **You are on Fedora or Arch and need CI-backed support.** Both
  are community-supported: the code is expected to work, but the
  matrix runs Ubuntu, macOS (Apple Silicon on every push, Intel in
  the weekly extended run), and Windows
  ([`docs/reference/SUPPORT_MATRIX.md`](docs/reference/SUPPORT_MATRIX.md)).

- **You do not want `apply` to run scripts.** `chezmoi apply` runs
  the `run_onchange_*` hooks under `defaults/` (the Go satellite
  builds, terminal profiles, fonts, completion caches) when their
  source changes. They are idempotent and previewable with
  `dot sync --check`, but they are scripts running as you. Package
  and toolchain provisioning under `install/provision/` runs only
  with `install.sh --provision`.

- **You need a second reviewer on every merge.** This is a
  single-maintainer project gated by CI, DCO, and signed commits,
  not by code review; the Scorecard `Code-Review` check says so.

If you hit a case that should be on this list, please open an issue;
that is how it gets fixed or moved into the supported set.

---

## Development

```bash
make                    # reliability audit: syntax, unit, module coverage, examples, docs + traceability coverage
make test-quick         # the same, quick mode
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
initial response, 48 h target; High: 72 h / 7 days; Medium: 5 / 30
business days; Low: 10 / 90), the supported-version table, and the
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

- **Versioning.** [SemVer](https://semver.org) with
  `defaults/.chezmoidata.toml` as the source of truth, mirrored to
  the non-template version surfaces by `scripts/version-sync.sh` and
  checked in CI.
  During the `0.2.x` series every release is a patch bump; a change
  that breaks an existing machine (a renamed command, a moved
  managed path, a changed flag default) is called out in its
  `CHANGELOG.md` entry and, where relevant, in
  [`docs/operations/MIGRATION.md`](docs/operations/MIGRATION.md)
  with a migration or rollback script under `install/migrate/`
  ([`GOVERNANCE.md`](GOVERNANCE.md)).

- **Output stability.** For a tool that generates files, output *is*
  API. Machine-readable outputs carry a schema version —
  `dot tool export` conforms to
  [`docs/schema/dot-env-v1.json`](docs/schema/dot-env-v1.json), the
  registry index to
  [`docs/schema/dot-registry-v1.json`](docs/schema/dot-registry-v1.json) —
  and a change to their shape is a new schema version, not an edit
  to `v1`. Generated artefacts that other tools consume
  (`themes.toml`, shell completions, [`AGENTS.md`](AGENTS.md) and the harness
  stubs, the command index) are produced by generators whose output
  is diffed in CI (the shell completions and man pages are generated at
  build and install time and checked in CI); a behavioural change to what a generator emits is
  treated as breaking and recorded in the changelog even when no
  command-line flag moves. The human-facing text of `dot --help`,
  `version`, `doctor`, `perf`, and `health` is pinned by golden
  snapshots and changes only with a deliberate snapshot update in
  the same commit.

- **Command-line contract.** Command names, `--json` output and exit
  codes (0 ok, 1 warning or check failed, 2 critical, 64 usage error,
  75 temporary failure, 127 unknown or removed command, 130
  interrupted) are API: a change to any of them is breaking even when no
  code signature moves, and is named in the `CHANGELOG.md` entry of
  the release that makes it. A renamed command keeps its old name for
  one family release, printing the new spelling once per shell
  session, then exits 127 with a hint
  ([ADR-020](docs/adr/ADR-020-command-naming-system.md)). In the
  `0.x` series any release may carry such a change; none carries one
  silently.

- **Minimum toolchain.** Raised only with the reason recorded in the
  `CHANGELOG.md` entry, never silently — policy, version axis, and
  history in
  [`docs/MINIMUM-TOOLCHAIN.md`](docs/MINIMUM-TOOLCHAIN.md).

- **Deprecations** are announced before removal with the removal
  release named up front:
  [`docs/reference/ALIASES_DEPRECATIONS.md`](docs/reference/ALIASES_DEPRECATIONS.md)
  records each deprecated alias, its replacement, and its `Remove In`
  version, and `dot shell alias show <alias>` reports the same from the
  CLI. The deprecation window is the span between the release that
  adds the row and the release named in `Remove In`.

---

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
