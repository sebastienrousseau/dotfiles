---
render_with_liquid: false
---

# Architecture Decision Records

This directory contains Architecture Decision Records (ADRs) that document
significant architectural decisions made in this project.

## Index

| ADR | Title | Status |
|-----|-------|--------|
| [ADR-001](ADR-001-ci-cd-pipeline.md) | Multi-stage CI/CD Pipeline Design | Accepted |
| [ADR-002](ADR-002-shell-performance.md) | Shell Performance Optimization Strategy | Accepted |
| [ADR-003](ADR-003-security-first.md) | Security-First Approach | Accepted |
| [ADR-004](ADR-004-cli-architecture.md) | Chezmoi + Custom CLI Wrapper Architecture | Accepted; command layout superseded by ADR-020 |
| [ADR-005](ADR-005-chezmoi-choice.md) | Chezmoi as Dotfiles Manager | Accepted |
| [ADR-006](ADR-006-shell-selection.md) | Zsh as Default Shell | Accepted; default shell now fish (status note) |
| [ADR-007](ADR-007-multi-shell-parity.md) | Multi-Shell Parity Strategy | Accepted |
| [ADR-008](ADR-008-alias-system-architecture.md) | Alias System Architecture | Accepted |
| [ADR-009](ADR-009-wallpaper-driven-theming.md) | Wallpaper-Driven Theming Engine | Accepted |
| [ADR-010](ADR-010-starship-transient-prompt.md) | Enable Starship Transient Prompt in Zsh and Fish | Accepted |
| [ADR-011](ADR-011-nushell-tier3-keep.md) | Keep Nushell as Tier-3 Reference with Minimum-Viable Caching | Accepted |
| [ADR-012](ADR-012-ai-fleet-local-proxy.md) | AI Fleet — Native Local Claude Proxy and Cockpit | Accepted; command spellings superseded by ADR-020 |
| [ADR-013](ADR-013-single-mutation-authority.md) | Single mutation authority | Accepted; migration pending |
| [ADR-014](ADR-014-dpp-v1.md) | DPP framing, profiles and sealing | Accepted; restricted hello profile |
| [ADR-015](ADR-015-transaction-recovery.md) | Durable transactions and conservative recovery | Accepted; Unix demonstration |
| [ADR-016](ADR-016-plugin-trust-sandbox.md) | Explicit plugin trust and honest containment levels | Accepted; audit plus experimental Linux process proof |
| [ADR-017](ADR-017-sensitive-data-boundary.md) | Secret references, not secret payloads | Accepted; secret broker pending |
| [ADR-018](ADR-018-read-only-mcp-isolation.md) | Read-only MCP build and transport boundary | Accepted; separate service pending |
| [ADR-019](ADR-019-family-repository-split.md) | Family repository split supersedes single-repository framing | Accepted (D10, D4) |
| [ADR-020](ADR-020-command-naming-system.md) | One command grammar for the dot family | Accepted; implemented in the monorepo (N0) |
| [ADR-021](ADR-021-family-lockstep-version.md) | One version for the whole dot family | Accepted; release driver pending |
| [ADR-022](ADR-022-family-language-go.md) | Go for the dot family's compiled code | Accepted; superseded in part by ADR-026; host and `dot top` still bash (status note) |
| [ADR-023](ADR-023-family-owner.md) | The personal account owns the dot family | Accepted |
| [ADR-024](ADR-024-agent-runtime-verbs.md) | `send` and `wait`, the verbs of a running agent | Accepted |
| [ADR-025](ADR-025-enforced-ai-policy.md) | The AI policy is enforced at the agent's pre-tool hook | Accepted |
| [ADR-026](ADR-026-terminal-programs-in-rust.md) | Terminal programs are written in Rust with petitcarnets | Accepted |
| [ADR-027](ADR-027-one-word-for-each-part.md) | One word gives a part all its names | Accepted; old names end by 0.2.585 |

## ADR Format

Each ADR follows this structure:

- **Status**: Proposed, Accepted, Deprecated, Superseded
- **Context**: The situation and forces at play
- **Decision**: The change being made
- **Consequences**: The resulting context after applying the decision

From ADR-013 the records are shorter: a one-line `Status:` that also
says what is implemented, then Decision, and Consequences or Acceptance
(Context only where it is needed). A "Status note" records where a later
change superseded part of an accepted decision; the decision text itself
is not rewritten.

## References

- [Documenting Architecture Decisions](https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions)
- [ADR Tools](https://github.com/npryce/adr-tools)
