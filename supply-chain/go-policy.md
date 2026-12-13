<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Go Module Supply-Chain Policy

This repository contains six Go modules (`core`, `fuzz`, and four helpers under
`defaults/dot_local/share/dot-{ai-tui,mcp,policy,ui}`). Every module follows
these rules:

1. **Minimal direct dependencies (`AGENTS.md` §11):** `dot-mcp` and `core` stay
   stdlib-first; any new external module requires explicit maintainer approval
   and a recorded update to `supply-chain/dependency-baseline.tsv`.
2. **Exact toolchain pinning:** every `go.mod` carries a `toolchain goX.Y.Z`
   directive synchronized with `mise.toml` and `mise.lock`.
3. **Cryptographic integrity:** `go mod verify` runs in `govulncheck.yml` on
   every Go PR and weekly schedule, alongside reachability-aware `govulncheck`.
4. **No cgo:** every helper builds with `CGO_ENABLED=0` (ADR-022).
