---
render_with_liquid: false
---

# Documentation

Start here. Then go deeper.

## The Manual

The complete reference is the `.dotfiles` Manual — a multi-format book covering every concept, tutorial, reference, and recipe.

- Online: <https://doc.dotfiles.io/manual/> (single-page HTML, PDF, EPUB and ASCII editions are attached to each release)
- Locally: `dot help --manual` opens the HTML in your browser
- Sources: [`docs/manual/`](https://github.com/sebastienrousseau/dotfiles/tree/main/docs/manual) (published at [/manual/](https://doc.dotfiles.io/manual/))

Quick jumps into the Manual:

- [Introduction](https://doc.dotfiles.io/manual/00-introduction/) — who, what, how
- [Concepts](https://doc.dotfiles.io/manual/01-concepts/01-architecture/) — architecture, trust model, theme engine, fleet, self-healing
- [Tutorials](https://doc.dotfiles.io/manual/02-tutorials/01-first-install/) — first install, wallpaper→theme, profiles, secrets, fleet
- [Reference](https://doc.dotfiles.io/manual/03-reference/01-dot-cli/) — CLI, config files, environment, templates, feature flags
- [Cookbook](https://doc.dotfiles.io/manual/04-cookbook/01-recipes/) — recipes, troubleshooting, FAQ

## Start

- [Install](guides/INSTALL.md)
- [Troubleshooting](guides/TROUBLESHOOTING.md)
- [Support matrix](reference/SUPPORT_MATRIX.md)

## Daily use

- [Utilities and `dot` CLI](reference/UTILS.md)
- [Error ids](reference/ERRORS.md)
- [Operations](operations/OPERATIONS.md)
- [Trusted agent workstation](operations/TRUSTED_AGENT_WORKSTATION.md)
- [Workstation attestation](operations/ATTESTATION.md)
- [Interoperability](architecture/INTEROP.md)
- [Agent interoperability](interop/A2A.md)
- [AI integrations](AI.md)

## Security and trust

- [Security overview](security/SECURITY.md)
- [Security checklist](security/SECURITY_CHECKLIST.md)
- [Policy bundle releases](security/POLICY_RELEASES.md)
- [Secrets](security/SECRETS.md)
- [Compliance](security/COMPLIANCE.md)
- [Threat model](security/THREAT_MODEL.md)

## Build and maintain

- [Testing](operations/TESTING.md)
- [Reliability](operations/RELIABILITY.md)
- [Naming conventions](NAMING_CONVENTIONS.md)
- [Architecture](ARCHITECTURE.md)
- [Repository layout](architecture/REPO_LAYOUT.md)
- [AI cost optimization](architecture/AI_COST_OPTIMIZATION.md)
- [Release pipeline](operations/RELEASE_PIPELINE.md)
- [Architecture decisions](adr/README.md)

## Repository map

| Path | Purpose |
| :--- | :--- |
| `docs/` | Guides, reference, security, and architecture |
| `bin/`, `plugins/`, `lib/dot/` | The `dot` CLI: dispatcher, one plugin per domain, shared library |
| `scripts/` | Repo-only scripts and `dot` command internals |
| `install/` | Installer and provisioning helpers |
| `defaults/` | chezmoi source root: `defaults/dot_config/` (managed user configuration) and `defaults/dot_local/` (managed local executables) |
| `examples/` | Executable examples |
| `tests/` | Unit, integration, and framework coverage |

## Platform guides

- [WSL2 and Nix](guides/WSL2_NIX_TROUBLESHOOTING.md)
- [Neovim IDE](guides/NEOVIM_IDE_GUIDE.md)

## Reference

- [Features](reference/FEATURES.md)
- [Tools](reference/TOOLS.md)
- [Aliases](reference/ALIASES.md)
- [Roadmap](operations/ROADMAP.md)
- [Version sync](operations/VERSION_SYNC.md)
