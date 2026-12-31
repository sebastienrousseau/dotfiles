---
render_with_liquid: false
---

# Appendix A: Platform Support Matrix

## Supported Platforms

This appendix follows the [support matrix](../../reference/SUPPORT_MATRIX.md),
which is the source of truth; minimum versions and their reasons are in
[MINIMUM-TOOLCHAIN.md](../../MINIMUM-TOOLCHAIN.md).

| OS | Version | Architecture | Status |
|:---|:---|:---|:---|
| macOS | 15 (Sequoia) or later | aarch64 (Apple Silicon) | Supported, primary development platform. macOS 14 is no longer tested: GitHub retires its runner image on 2026-11-02 |
| macOS | 14 (Sonoma) or later | x86_64 (Intel) | Supported |
| Ubuntu | 22.04 or later | x86_64 | Supported |
| Ubuntu | 22.04 or later | aarch64 | Supported |
| Debian | 12 or later | x86_64 | Supported |
| WSL2 | Ubuntu 22.04 or later | x86_64 | Supported, with a clipboard bridge |
| NixOS | 23.11 or later | x86_64, aarch64 | Supported, via the Nix flake |
| Fedora | 41 or later | x86_64 | Community |
| Arch Linux | Rolling | x86_64 | Community; AUR package published |
| Windows | 10 / 11 | x86_64 | PowerShell 7.5+: managed profile, `dot` wrapper, aliases |

## Supported Shells

| Shell | Minimum | Coverage |
|:---|:---|:---|
| Fish | 4.0 | Core CLI; the shell Ghostty and Zellij start |
| Zsh | 5.8 | Full |
| Bash | 5.0 interactive; 3.2 for the `dot` CLI | Full |
| Nushell | 0.98 | Core CLI |
| PowerShell | 7.5+ | Core CLI |

## Supported Architectures

| Arch | Status |
|:---|:---|
| x86_64 | Supported; CI on Linux, macOS and Windows |
| aarch64 | Supported; CI on Linux, macOS and Windows |

## Required Binaries

| Binary | Purpose | Install |
|:---|:---|:---|
| `git` | Version control | System package manager |
| `curl` | Installer | System package manager |
| `chezmoi` | Template engine | Installer downloads verified binary |

## Optional Binaries

Runtimes and some CLI tools are pinned in `mise.toml` and `mise.lock`
(for example node, go, rust, starship, zoxide, sops, nushell and gum).
The rest come from the system package manager during provisioning: the
Homebrew Brewfiles on macOS and the package script on Linux (for example
fzf, atuin, delta, lazygit, neovim, shellcheck and age). `pandoc` and
`shfmt` are only needed to build the manual or lint the repository.

## Where CI runs

Every system a GitHub Actions job runs on. A job that runs the tests runs
all or part of the suite; a job that installs a release installs it there and
asks it for its version. NixOS has no runner of its own: the Nix flake is built
and checked on Ubuntu.

<!-- BEGIN GENERATED: tools/docs/gen_ci_systems.py -->

| System | Architecture | Runs the tests | Installs or starts a release |
|---|---|---|---|
| AlmaLinux 10 | x86_64 | None | `install-routes.yml` |
| AlmaLinux 9 | x86_64 | None | `install-routes.yml` |
| Alpine 3.22 | x86_64 | `cross-platform-test.yml` | `install-routes.yml`, `release-install-smoke.yml` |
| Arch Linux | x86_64 | None | `install-routes.yml` |
| Debian 12 | x86_64 | None | `install-routes.yml` |
| Debian 13 | x86_64 | None | `install-routes.yml` |
| Fedora 45 | x86_64 | None | `install-routes.yml` |
| Ubuntu 22.04 | x86_64 | `cross-platform-test.yml` | `install-routes.yml` |
| Ubuntu 24.04 | aarch64 | `core-contracts.yml`, `devcontainer-prebuild.yml` | `release-build.yml` |
| Ubuntu 24.04 | x86_64 | `ci.yml`, `ci-enforced.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `core-contracts.yml`, `nightly.yml`, `devcontainer-prebuild.yml` | `install-routes.yml`, `drill-newcomer.yml`, `release-build.yml`, `release-install-smoke.yml` |
| WSL2 (Ubuntu 24.04) | x86_64 | `cross-platform-test.yml` | None |
| Windows 11 | aarch64 | None | `release-build.yml` |
| Windows Server | x86_64 | `ci.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `core-contracts.yml` | `install-routes.yml`, `release-build.yml` |
| macOS 15 | aarch64 | `ci-enforced.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `nightly.yml` | `release-install-smoke.yml` |
| macOS 15 | x86_64 | `nightly.yml` | `release-build.yml` |
| macOS 26 | aarch64 | `ci.yml`, `ci-enforced.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `core-contracts.yml`, `nightly.yml` | `install-routes.yml`, `drill-newcomer.yml`, `release-build.yml` |

<!-- END GENERATED -->

## Feature Matrix

| Feature | macOS | Linux | WSL2 |
|:---|:---:|:---:|:---:|
| Shell configs (zsh/fish/bash/nu) | ✓ | ✓ | ✓ |
| Terminal emulator configs | ✓ | ✓ | ✗ (host handles) |
| Theme engine (K-Means) | ✓ | ✓ | ✓ |
| Dynamic HEIC dark/light | ✓ native | ⚠ PNG frames from `plugins/theme/libexec/extract-heic-frames.sh` | ✗ |
| Neovim + LSP | ✓ | ✓ | ✓ |
| AI tools (Claude, Codex, etc.) | ✓ | ✓ | ✓ |
| MCP policy and registry inspection (`dot mcp`) | ✓ | ✓ | ✓ |
| Attestation | ✓ | ✓ | ✓ |
| Fleet (SSH-based) | ✓ | ✓ | ⚠ |
| Niri (WM) | ✗ | ✓ | ✗ |
| GNOME gsettings | ✗ | ✓ | ⚠ |
| Build artifact redirect (`DOT_BUILD_ROOT`) | ✓ | ✓ | ✓ |
| Self-healing (`dot doctor fix`) | ✓ | ✓ | ✓ |
