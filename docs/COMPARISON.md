---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Comparison

`chezmoi` is the engine; `.dotfiles` is a distribution on top of a stock
chezmoi source tree. The matrix compares it with chezmoi itself and with
two widely forked dotfiles repositories, on the pieces `.dotfiles` adds.

| Project | Multi-shell parity | Wallpaper-driven themes | Cryptographic attestation | Self-healing CLI | Fleet management |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **.dotfiles** | zsh, bash, fish, nushell, PowerShell | yes (K-Means) | yes | yes | yes |
| chezmoi | not applicable: an engine, not a shell config | no | no | no | no |
| holman/dotfiles | bash only | no | no | no | no |
| nikitabobko/dotfiles | zsh only | no | no | no | no |

## The evidence

- **Multi-shell parity:** the tiers are in
  [`reference/SUPPORT_MATRIX.md`](reference/SUPPORT_MATRIX.md), and
  [`tests/integration/test_shell_parity.sh`](https://github.com/sebastienrousseau/dotfiles/blob/main/tests/integration/test_shell_parity.sh)
  checks them; nushell is Tier 3
  ([ADR-011](adr/ADR-011-nushell-tier3-keep.md)).
- **Wallpaper-driven themes:** `dot theme rebuild` derives the palettes
  ([`manual/01-concepts/03-theme-engine.md`](manual/01-concepts/03-theme-engine.md)).
- **Cryptographic attestation:** `dot attest` and the release
  provenance ([`ASSURANCE.md`](ASSURANCE.md)).
- **Self-healing CLI:** `dot doctor fix` and `dot doctor rollback`.
- **Fleet management:** `dot fleet`
  ([`architecture/fleet-deployment.md`](architecture/fleet-deployment.md)).

The comparison with more tools and dimensions is the manual's
[Appendix F](manual/05-appendices/F-comparison.md).
