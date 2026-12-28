---
render_with_liquid: false
---

# MCP Policy

MCP is treated as a controlled execution boundary.

## Default posture

The tracked default is `strict-local`.

Properties:

- local-first
- least privilege
- no broad filesystem roots
- no wildcard or unsafe flags
- no network-facing MCP servers enabled by default
- machine-readable validation output

## Policy artifact

The source of truth lives in [mcp-policy.json](https://github.com/sebastienrousseau/dotfiles/blob/main/defaults/dot_config/dotfiles/mcp-policy.json).
Approved package pins live in [mcp-lock.json](https://github.com/sebastienrousseau/dotfiles/blob/main/defaults/dot_config/dotfiles/mcp-lock.json).
Tracked server registry entries live in [mcp-registry.json](https://github.com/sebastienrousseau/dotfiles/blob/main/defaults/dot_config/dotfiles/mcp-registry.json).

Current defaults:

- Allowed launchers: `npx`, `node`, `uvx`, and binaries under `${HOME}/.local/share/dot-mcp/`; inline code (`node -e`, `sh -c`) is flagged
- Trusted transports: `stdio`, `http`, read from Claude's `type` key (or the older `transport`)
- Blocked filesystem roots: `/`, `/home`, `/Users`, checked on every server's
  arguments after normalising `..`, `//`, `~` and `${HOME}` (an error)
- Blocked argument patterns: `^--allow-.*`, `^--unsafe$`, `^\\*$`
- Servers disabled by default: the network-facing `github`, `brave-search`, `fetch` and `puppeteer`, plus `filesystem` (broad local file access),
  matched by server key and by the package a server runs
- Approved packages must resolve through the tracked MCP lock manifest
- Every active server must match the tracked MCP registry
- `http`, `sse` and `streamable-http` transports must use `https://` (an error) and registry-declared OAuth2

Besides the managed `mcp_servers.json`, `dot mcp check` checks the configs Claude Code
reads: `~/.claude.json` (user and project scopes), the `.mcp.json` of every
project listed there, and the working directory's `.mcp.json`.

## What the servers tell the model

A model reads a tool's name, description and schema as instructions, so a
server that changes them changes what the model does.
[mcp-tools.json](https://github.com/sebastienrousseau/dotfiles/blob/main/defaults/dot_config/dotfiles/mcp-tools.json)
records what was approved for `dot`'s own server, `git` and `memory`: the
instructions, and every tool in full, so a review shows the words that changed.

`dot mcp check --tools` starts `dot`'s own server and those of the managed
`mcp_servers.json`, asks each for its tools, and fails on:

- a tool that is new, gone or changed, or changed instructions;
- hidden or bidirectional Unicode characters;
- text aimed at the model behind your back: HTML comments, prompt-like tags,
  orders to ignore instructions or to keep something from the user, and long
  gaps that push text out of view.

A server that is not on record is scanned, with a warning. One that cannot be
started is a warning too. Remote servers and those of a project's `.mcp.json`
are not started. The scan finds known tricks, not every one: the record, read
by a person, is the real control.

CI builds and asks `dot`'s own server. It never runs third-party servers: it
checks that each one's tools were recorded for the exact package the lock
names, and scans the record. So moving a server to a new version fails until
its tools have been read again:

```bash
# after `chezmoi apply` installed the new version, print its entry, read it,
# and put it in mcp-tools.json with the new "package"
python3 scripts/diagnostics/mcp-tools.py record --server git -- \
  ~/.local/share/dot-mcp/python/git/venv/bin/mcp-server-git
```

## Validation

Run:

```bash
dot mcp check --strict
dot mcp check --tools
dot mcp check -s -j
dot mcp list
```

The JSON form is the audit artifact for CI, release validation, and workstation attestation.

## Change control

Any change to MCP policy requires:

1. A signed commit
2. A matching test update
3. A release note if the effective trust boundary changes
4. A policy bundle review when enterprise defaults change

## Supply-chain controls

The default servers are installed at `chezmoi apply` time from committed,
hash-pinned manifests, and `mcp_servers.json` runs the installed binaries
under `~/.local/share/dot-mcp/`. Nothing is fetched by `npx -y` or `uvx` when
Claude starts a server.

| Server | Package | Manifest | Install |
|---|---|---|---|
| `git` | `mcp-server-git==2026.8.18` (PyPI) | `python/git/requirements.txt` | `uv pip install --require-hashes` into its own venv |
| `memory` | `@modelcontextprotocol/server-memory@2026.8.31` (npm) | `node/package-lock.json` | `npm ci --ignore-scripts` |

`sqlite` (`mcp-server-sqlite`) was removed in 0.2.548. It is Anthropic's
archived reference server: its last release is 2025.4.25, the repository
was archived in May 2025, and the SQL injection reported against it
(builds SQL from unsanitised input) will not be fixed upstream. chezmoi
removes its deployed venv (`.chezmoiremove`). No maintained official
replacement exists; add a vetted one through the registry when needed.

`git` runs without `--repository`. That flag takes one repository and, from
mcp-server-git 2025.12.18 on (CVE-2025-68145), confines every tool's
`repo_path` to it; this file is one static, user-wide config with no way to
name the session's repository, so a fixed value would break every other
repository. Scope it per project instead, in that project's `.mcp.json`:
`"args": ["--repository", "/path/to/repo"]`.

`uvx --with-requirements` does not enforce the hashes in a requirements file,
so the Python servers get a venv each instead. The npm name `mcp-server-git`
is not the official server (it is an npm security placeholder); the official
one ships on PyPI.

`dot mcp check --strict` and `dot mcp check -s` now verify that:

- package refs are version-pinned
- the pinned refs match the tracked lock manifest
- each lock entry's integrity hash is the one its committed manifest pins
  for that exact package, and the server runs the approved binary
- non-approved package refs are rejected in strict mode
- active servers match the tracked registry entries
- remote HTTP transports are HTTPS and OAuth-backed

Policy bundle baselines live in [policy-bundles.json](https://github.com/sebastienrousseau/dotfiles/blob/main/defaults/dot_config/dotfiles/policy-bundles.json).
