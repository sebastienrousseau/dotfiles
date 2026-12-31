<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# ADR-019: Family Repository Split Supersedes Single-Repository Framing

Status: Accepted (2026-12-13; records Decisions D10 and D4).
Since 2026-12-31 (Decision D42) four programs move to repositories of their own:
`dot-ai`, `dot-ui`, `dot-mcp` and `dot-policy`. The shell plugins stay, as point 2 says.

## Context

Earlier documentation (`docs/ECOSYSTEM.md`) stated that `dotfiles` was "a single repository, deliberately". Since then, the project has adopted a multi-repository product family releasing in lockstep (ADR-021): `dotfiles` (lead workstation distro and `dot` CLI), `dot-top` (system and agent monitor), and `dotfiles.github.io` (public site and installer). Decision D10 sets the long-term target of separate repositories per plugin (`dot-X` provides `dot X`), while Decision D4 gates further extraction (Wave 1 onwards) on the family release driver (`P2.3`) and plugin template (`P2.2`) passing their dry runs.

## Decision

1. `dotfiles` is the **lead repository of a lockstep product family** (`dotfiles`, `dot-top`, `dotfiles.github.io`), not a single-repository project.
2. Bundled plugins under `plugins/<domain>/` stay in-tree with strict manifest and SDK boundaries until the family release driver (`P2.3`) and plugin template (`P2.2`) are proven in CI (Decision D4, option B: extract Wave 1 only, then reassess).
3. `docs/ECOSYSTEM.md` and `docs/ecosystem.toml` are the canonical family inventory and drop the superseded "single repository, deliberately" framing.

## Consequences

- `docs/ECOSYSTEM.md` points to this ADR instead of claiming a single-repository design.
- ADR-013 (single mutation authority) and ADR-016 (plugin trust sandbox) apply across both bundled and extracted family repositories.
- No plugin is extracted until `P2.2` and `P2.3` pass their CI dry runs, keeping single-maintainer release toil bounded.

Related: [ADR-013](ADR-013-single-mutation-authority.md), [ADR-016](ADR-016-plugin-trust-sandbox.md), [ADR-020](ADR-020-command-naming-system.md), [ADR-021](ADR-021-family-lockstep-version.md).
