---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Ecosystem

**`dotfiles` is the lead repository of a family that is released together,
with one version** ([ADR-019](adr/ADR-019-family-repository-split.md),
[ADR-021](adr/ADR-021-family-lockstep-version.md)). This page says what each
member does and where it lives; CI checks the tables.

## What lives where

| Component | Where it lives | Why there |
|---|---|---|
| `dot` CLI | `bin/dot` + `plugins/<domain>/` + `lib/dot/` (plus the remaining `scripts/dot/commands/` routes) | It is the product. Splitting it from the configuration it manages would create a version-skew problem between the CLI and the config schema it reads (`defaults/.chezmoidata.toml`). |
| Configuration tree | `defaults/` (chezmoi source, rebased via `.chezmoiroot`) | Same reason, inverted: the config depends on the CLI's template data. |
| **MCP governance surface and server** | `plugins/mcp/` → `dot mcp`, server in `defaults/dot_local/share/dot-mcp/` (Go), discovery card at `.well-known/mcp/server-card.json` | See below. |
| **A2A agent card** | `.well-known/agent-card.json`, shown by `dot agent card show --a2a` and checked by `dot agent card check` | A static discovery document plus a subcommand. Nothing to host separately. |
| The screen of `dot ai` | `defaults/dot_local/share/dot-ai/` (Rust: [ADR-026](adr/ADR-026-terminal-programs-in-rust.md)) | Developed in [`dot-ai`](https://github.com/sebastienrousseau/dot-ai); a copy is here, for an apply that compiles it. |
| `dot-ui` widgets | `defaults/dot_local/share/dot-ui/` (Rust) | Developed in [`dot-ui`](https://github.com/sebastienrousseau/dot-ui); a copy is here for the same reason. |
| **WASM verifier** | `lib/wasm-tools/` (Rust, crate `dot-sys`), built for `wasm32-wasip1` and run under `wasmtime` by `dot attest verify` | See below. |
| Module registry | `docs/registry.json` + schema in `docs/schema/`, served over Pages, validated by `tools/ci/check-registry.sh` | A JSON document, not a service. |
| Packaging recipes | `pkg/` (brew, scoop, aur, nix, docker) | The *published* taps are separate repos and have to be — see the next table. |
| Documentation site | `docs/` → `tools/docs/build-site.sh` → `doc.dotfiles.io` via `pages.yml` | Built from the same tree it documents; a docs repo would drift by construction. |

## Every component and its repository

Each component has a repository of its own, or gets one: the least coupled
went first. For now the folders named below ship with the dotfiles too.
This table and the one in the README of every repository come from
[`ecosystem.toml`](ecosystem.toml), and CI compares them.

<!-- BEGIN GENERATED: docs/ecosystem.toml -->
<!-- Do not edit: run `make generate` after changing docs/ecosystem.toml. -->

| Repository | Command | Kind | What it does | Folders here | Its repository |
|---|---|---|---|---|---|
| [`dotfiles`](https://github.com/sebastienrousseau/dotfiles) | `chezmoi apply` | distro | The configuration of your shells, editor, terminal and tools, and the release that holds all the others together | `defaults` | its own |
| `dot` | `dot` | cli | The command that every part below belongs to, and the library that they use | `bin/dot`, `lib/dot`, `plugins` | this one |
| [`dot-ai`](https://github.com/sebastienrousseau/dot-ai) | `dot ai` | program | One screen for all your AI coding agents, with the same keys for each | `plugins/ai`, `defaults/dot_local/share/dot-ai` | its own |
| [`dot-ui`](https://github.com/sebastienrousseau/dot-ui) | `dot-ui` | program | The tables, lists, menus and steps that `dot` draws | `plugins/ui`, `defaults/dot_local/share/dot-ui` | its own |
| [`dot-top`](https://github.com/sebastienrousseau/dot-top) | `dot top` | program | What the computer and its AI agents are doing | `plugins/top` | its own |
| [`dot-mcp`](https://github.com/sebastienrousseau/dot-mcp) | `dot mcp` | program | A read-only MCP server about your setup, and the audit of the others | `plugins/mcp`, `defaults/dot_local/share/dot-mcp` | its own |
| [`dot-policy`](https://github.com/sebastienrousseau/dot-policy) | `dot-policy` | program | Decides what an AI agent may run, above a floor that no setting lowers | `defaults/dot_local/share/dot-policy` | its own |
| [`dot-agent`](https://github.com/sebastienrousseau/dot-agent) | `dot agent` | part | The modes, checkpoints and the log of AI agents | `plugins/agent` | its own |
| [`dot-fleet`](https://github.com/sebastienrousseau/dot-fleet) | `dot fleet` | part | The state, updates and signed reports of many computers, by your own SSH | `plugins/fleet` | its own |
| [`dot-secret`](https://github.com/sebastienrousseau/dot-secret) | `dot secret` | part | Secrets in the keychain or encrypted with age, and short-lived SSH certificates | `plugins/secret` | its own |
| [`dot-security`](https://github.com/sebastienrousseau/dot-security) | `dot security` | part | Firewall, disk encryption, screen lock, DNS, telemetry and USB | `plugins/security` | its own |
| [`dot-attest`](https://github.com/sebastienrousseau/dot-attest) | `dot attest` | part | A record of what is installed and how it is set up | `plugins/attest` | its own |
| [`dot-tool`](https://github.com/sebastienrousseau/dot-tool) | `dot tool` | part | The tools on a computer, with pinned versions, by mise | `plugins/tool` | its own |
| [`dot-session`](https://github.com/sebastienrousseau/dot-session) | `dot session` | part | Named tmux sessions that survive a restart | `plugins/session` | its own |
| `dot-theme` | `dot theme` | part | One palette for every program, from a wallpaper, for light and dark | `plugins/theme` | this one |
| `dot-doctor` | `dot doctor` | part | Health checks, repair, backup and rollback | `plugins/doctor` | this one |
| `dot-shell` | `dot shell` | part | The aliases, history and startup caches of your shells | `plugins/shell` | this one |
| `dot-system` | `dot system` | part | Updates, cleanup and scheduled maintenance | `plugins/system` | this one |
| [`dotfiles.github.io`](https://github.com/sebastienrousseau/dotfiles.github.io) |  | site | The website [dotfiles.io](https://dotfiles.io) |  | its own |
| [`homebrew-tap`](https://github.com/sebastienrousseau/homebrew-tap) | `brew install` | index | The formula that Homebrew reads | `pkg/brew` | its own |
| [`scoop-bucket`](https://github.com/sebastienrousseau/scoop-bucket) | `scoop install` | index | The manifest that Scoop reads | `pkg/scoop` | its own |

<!-- END GENERATED -->

## Repositories for package managers

Three, which the package managers ask for:

| Repo | Why it must be separate | Kept in sync by |
|---|---|---|
| `sebastienrousseau/homebrew-tap` | Homebrew requires a tap repository named `homebrew-*` | `release-distribute-homebrew.yml` opens a PR per release from `pkg/brew/dot.rb` |
| `sebastienrousseau/scoop-bucket` | Scoop requires a bucket repository | `release-distribute-scoop.yml`, from `pkg/scoop/dot.json` |
| `aur.archlinux.org/dot-cli-git` | AUR is its own git host | `release-distribute-aur.yml`, from `pkg/aur/PKGBUILD` |

None of these holds source. Each is a generated artefact of a release
and is never edited by hand.

## Which repository has which file

What a contributor, a packager or an auditor looks for first. Every week
`tools/release/check-family-files.py` compares this table with the
repositories, and every pull request compares its first column with the
checkout: a file missing without a reason fails, and so does a reason for a
file that is there.

<!-- BEGIN GENERATED: docs/family-files.toml -->
<!-- Do not edit: run `make generate` after changing docs/family-files.toml. -->

| File | `dotfiles` | `dot-top` | `dot-ai` | `dot-ui` | `dot-mcp` | `dot-policy` | `dotfiles.github.io` |
|---|---|---|---|---|---|---|---|
| Licence texts | yes | yes | yes | yes | yes | yes | yes |
| SECURITY.md | yes | yes | yes | yes | yes | yes | yes |
| CONTRIBUTING.md | yes | yes | yes | yes | yes | yes | yes |
| CODE_OF_CONDUCT.md | yes | yes | yes | yes | yes | yes | yes |
| GOVERNANCE.md | yes | yes | yes | yes | yes | yes | governed by dotfiles |
| SUPPORT.md | yes | yes | yes | yes | yes | yes | yes |
| AGENTS.md | yes | yes | yes | yes | yes | yes | the rules of dotfiles apply |
| CHANGELOG.md | yes | yes | yes | yes | yes | yes | its releases follow those of dotfiles |
| DEVELOPMENT.md | yes | yes | yes | yes | yes | yes | one build command, in the README |
| CITATION.cff | yes | cite dotfiles, which ships it | cite dotfiles, which ships it | cite dotfiles, which ships it | cite dotfiles, which ships it | cite dotfiles, which ships it | cite dotfiles, which it presents |
| Issue forms | yes | yes | yes | yes | yes | yes | yes |
| Pull request template | yes | yes | yes | yes | yes | yes | yes |
| Dependabot | yes | yes | yes | yes | yes | yes | yes |
| .editorconfig | yes | yes | yes | yes | yes | yes | yes |
| Pre-commit hooks | yes | its CI runs the checks | its CI runs the checks | its CI runs the checks | its CI runs the checks | its CI runs the checks | its CI runs the checks |
| Release keys | yes | signed with the keys in dotfiles' KEYS.asc | signed with the keys in dotfiles' KEYS.asc | signed with the keys in dotfiles' KEYS.asc | signed with the keys in dotfiles' KEYS.asc | signed with the keys in dotfiles' KEYS.asc | signed with the keys in dotfiles' KEYS.asc |
| PRIVACY.md | yes | stores nothing | in that of dotfiles | in that of dotfiles | in that of dotfiles | in that of dotfiles | a page of the site: dotfiles.io/privacy |

<!-- END GENERATED -->

## The three satellites the checklist asks about

### MCP — a server in its own repository, the audit here

`dot mcp` has two faces.

The **governance surface** is the older one: `dot mcp check` validates
MCP policy and audits the supply chain of the MCP servers *you* have
configured, and `dot mcp list` prints the tracked registry.

The **protocol surface** is `dot mcp serve`: a stdio MCP server speaking
JSON-RPC 2.0 over newline-delimited frames on stdin/stdout. It
implements `initialize`, `notifications/initialized`, `ping`,
`tools/list`, `tools/call`, `resources/list`, `resources/read`,
`resources/templates/list` and `logging/setLevel`, and shuts down
cleanly on EOF. It is a Go module, developed in
[`dot-mcp`](https://github.com/sebastienrousseau/dot-mcp) and
deployed to `~/.local/bin/dot-mcp` alongside `dot-ui` and `dot-ai`.

Four tools are served, all read-only, each a fixed `dot` argument vector
run without a shell: `mcp-doctor`, `agent-mode`, `workstation-attestation`
and `fleet-status`. Mutating paths (`dot agent mode set`, `dot attest export`)
are deliberately not exposed, so a client cannot change this workstation
through the server. Five resources expose the MCP policy, the MCP
registry, the agent profiles and both discovery cards.

`.well-known/mcp/server-card.json` now describes exactly that. It
previously advertised a transport of `dot mcp --strict --json` — a
one-shot audit report — together with `capabilities.tools`,
`capabilities.resources`, `capabilities.logging` and a four-entry
`tools[]` array, none of which existed. A client that followed the card
would have connected, sent `initialize`, and received a report it could
not parse. Rather than narrow the card, the protocol was implemented and
the card was corrected to match:

- `transport.stdio` is `dot mcp serve`, not `dot mcp --strict --json`
  — the flags kept their original meaning (strict audit, JSON output)
  instead of being overloaded into a mode switch;
- the four declared tools are the four served tools, and the check runs
  in both directions (`TestServerCardMatchesRegistry`);
- `capabilities.resources` and `capabilities.logging` stayed true
  because both are implemented; `prompts` stays false because no
  `prompts/*` handler exists, and a test fails if it is ever flipped
  without one.

The A2A card's `entrypoints.mcp` was updated from `dot mcp --strict
--json` to `dot mcp serve` for the same reason.

### LSP — does not exist, and should not

There is no language server here, and none is planned.

The one file that might suggest otherwise is
`defaults/dot_config/nvim/.../lsp.lua`, and it is the opposite: that
configures Neovim as an LSP **client**, wiring up third-party servers
(`bash-language-server`, `taplo`, `marksman`) that this repo does not
author or ship. Consuming a protocol is not providing it.

An LSP satellite serves a language. This project's "language" surfaces
are shell scripts, Go templates and TOML, all three of which already
have mature servers. Writing another would mean competing with them
for the sake of completions this repo already generates natively from
the command registry via `dot cli completion show` — a shell-completion
problem, not a language-server one.

**When that would change:** if `.chezmoidata.toml` grew a schema
complex enough that hover and go-to-definition over feature flags had
real value, an LSP over that schema would be defensible. Today
`config/chezmoidata.schema.json` plus `taplo` covers it.

### WASM — in-repo, and now actually WebAssembly

An earlier revision of this page said `lib/wasm-tools/` was "not
actually WebAssembly", and it was right: the crate had no `wasm32`
target, built an ordinary host binary, printed a hardcoded
`"engine": "wasm"` field, and nothing in the repository invoked it.
`wasmtime` was pinned in `mise.toml` for a runtime nothing used.

That is fixed. The crate now:

- builds for **`wasm32-wasip1`** (`cargo build --release --target
  wasm32-wasip1`), producing `dot-sys.wasm`;
- has a consumer — `dot attest verify`
  (`plugins/attest/libexec/attest-verify.sh`) runs the module under
  `wasmtime` and hands it the evidence record on stdin;
- reports `"engine": "wasm"` **only when it really ran as
  WebAssembly**. The constant is `cfg`-selected: the host build of the
  same source says `"engine": "native"`. `lib/wasm-tools/tests/wasm.rs`
  asserts both halves, and `rust.yml`'s `wasm` job executes the module
  rather than merely building it.

Why the sandbox is the point rather than decoration: the evidence
record is produced by the machine under review. A reviewer who checks
it with `jq` on that machine is trusting tools the machine controls.
The module has no filesystem, no network and no environment — it reads
bytes on stdin, applies a fixed policy, and writes a verdict, with the
same bytes producing the same verdict on any platform that has a
WebAssembly runtime. This is the first slice of the "TrustMee-Wasm"
direction recorded in
[`operations/HARD_AUDIT_2026.md` §8.7](operations/HARD_AUDIT_2026.md);
the remaining slice is bundling the module *with* the evidence so a
reviewer needs no checkout at all.

**When a satellite repo would be right:** if the verifier gained a
consumer outside this repo, it would belong on crates.io as its own
crate, and a satellite would then be the right home because Rust
crates version independently. Today its only consumer is `dot attest`,
which releases with it.

## The rule

A component gets a repository of its own when somebody can want it, read it
or leave it out **without the rest**: one agent screen, one policy checker,
one part of `dot`. It keeps the version of the family, so there is no table
of which version fits which ([ADR-019](adr/ADR-019-family-repository-split.md),
[ADR-021](adr/ADR-021-family-lockstep-version.md)).

What only another component uses stays with it: `lib/wasm-tools` has one
caller, `dot attest verify`, and is released with it.

## Corrections made while auditing this page

Two statements in the published discovery cards were factually wrong
and are fixed:

| File | Was | Now |
|---|---|---|
| `.well-known/agent-card.json` | `"url": "https://github.com/sebastienvermeille/dotfiles"` | `sebastienrousseau` — the card pointed at a different person's GitHub account |
| `.well-known/mcp/server-card.json` | `"policyRef": "dot_config/dotfiles/mcp-policy.json"` | `defaults/dot_config/...` — the path moved in the [`.chezmoiroot` reorg](operations/RFC_v0_2_503_reorganization.md) |

Both cards were also 18 releases stale at `0.2.501` while the project
shipped `0.2.519`. They are now checked by
`scripts/verify-release-versions` on every push and rewritten by
`scripts/version-sync.sh` at release time, so neither can drift again.

The larger discrepancy — the MCP card advertising a server that did
not exist — was resolved by implementing the protocol rather than
narrowing the card. `dot mcp serve` now serves every tool, resource and
capability the card declares, and the card and the registry are pinned
to each other by tests that fail in both directions.

## Keeping this page honest

The claims above are checkable rather than aspirational:

| Claim | Verify with |
|---|---|
| `dot mcp` exists and is routed | `dot mcp --help`; manifest in `plugins/mcp/dot-plugin.toml` |
| `dot mcp serve` **is** an MCP server | `printf '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}\n' \| dot mcp serve` returns an `initialize` result |
| The card and the server agree | `cd defaults/dot_local/share/dot-mcp && go test -run TestServerCard ./...` |
| The MCP card points at the server | `jq .transport .well-known/mcp/server-card.json` → `dot mcp serve` |
| `lib/wasm-tools` really builds and runs as wasm | `cargo build --release --target wasm32-wasip1 --manifest-path lib/wasm-tools/Cargo.toml && wasmtime run lib/wasm-tools/target/wasm32-wasip1/release/dot-sys.wasm` → a record whose `engine` is `wasm` |
| The host build of the same source says so | `cargo run --manifest-path lib/wasm-tools/Cargo.toml` → `"engine": "native"` |
| The verifier has a caller | `dot attest verify`; `rg -l attest-verify scripts/` |
| The A2A card is valid | `dot agent card check` |
| Card versions match the manifest | `bash scripts/verify-release-versions` (both cards are checked surfaces) |
| The three taps are generated, not authored | `pkg/README.md` and the `release-distribute-*.yml` workflows |
| The registry document is schema-valid | `bash tools/ci/check-registry.sh` |

If this page and the repository disagree, the repository wins and this
page is the bug.

## Installing the pieces

```bash
# The framework (everything, chezmoi-managed)
bash "$installer_dir/dotfiles-install.sh"  # after step 1 of docs/guides/INSTALL.md

# Only the dot CLI, from the attested release archive
gh release download --repo sebastienrousseau/dotfiles --pattern 'dot-*.tar.gz'  # the latest release

# The compiled helpers: apply installs the release's attested binaries, and
# compiles them only when it cannot, or is told to (DOT_BUILD_FROM_SOURCE=1)
#   defaults/run_onchange_24-build-dot-ui.sh.tmpl
#   defaults/run_onchange_25-build-dot-ai.sh.tmpl
#   defaults/run_onchange_26-build-dot-mcp.sh.tmpl

# A registry module
dot cli list --available && dot cli install <module> --yes
```

## Per-host quick links

| If you use… | Drop-in config |
|---|---|
| **Claude Code** | the shipped [`dotfiles-bootstrap` skill](https://github.com/sebastienrousseau/dotfiles/blob/main/defaults/dot_claude/skills/dotfiles-bootstrap/SKILL.md) — `/skills` discovers it and runs `dot config init` with profile-aware safety defaults |
| **Cursor / Codex / Windsurf / Zed / Roo / Cline / Aider / Continue / Jules / Antigravity** | `dot agent context apply` regenerates every harness stub from [`CLAUDE.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/CLAUDE.md); `dot agent context check` fails when they drift |
| **A2A-capable agents** | the agent card at [`.well-known/agent.json`](https://github.com/sebastienrousseau/dotfiles/blob/main/.well-known/agent.json), shown by `dot agent card show` and checked by `dot agent card check` ([`docs/interop/A2A.md`](interop/A2A.md)) |
| **Ghostty / Alacritty / Kitty / WezTerm / Warp / iTerm2 / tmux / Neovim / VS Code** | themed on every `dot theme` switch — see [Wallpaper-driven themes](manual/01-concepts/03-theme-engine.md#wallpaper-driven-themes) |
