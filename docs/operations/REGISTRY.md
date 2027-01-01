---
render_with_liquid: false
title: "Dot Module Registry"
description: "How to publish and consume reusable dotfile modules."
---

# Dot Module Registry

The `dot cli` command discovers reusable dotfile modules from a JSON index published over HTTPS. The default registry is hosted by this repo at:

```
https://doc.dotfiles.io/registry.json
```

This page documents the JSON contract and the contribution flow. It is the §3 / Months 12-18 deliverable from [HARD_AUDIT_2026.md](./HARD_AUDIT_2026.md) — the registry is the network-effect feature that turns the framework into a category, not just one person's setup.

## Quick start (consumer side)

The published index carries this repository's own modules, built from
`registry/modules/`:

| Module | What it installs |
|---|---|
| `ai-policy-pack` | Three AI policy presets in `~/.config/dotfiles/ai-policy.d/`: `standard`, `strict` and `regulated`. None is enforced until you copy one to `~/.config/dotfiles/ai-policy.toml` and run `dot ai policy check` ([docs/AI.md](../AI.md#enforced-policy)). |
| `claude-statusline` | `~/.local/bin/dot-claude-statusline`, a Claude Code status line with the model, the folder, dot's agent mode and the session's cost against the policy's `session_usd` budget (yellow from 80%, red at 100%, where the next prompt is blocked). Wire it in `~/.claude/settings.json`: `"statusLine": {"type": "command", "command": "~/.local/bin/dot-claude-statusline"}`. It needs `jq`. |

```sh
dot cli list --available                   # list every published module
dot cli show ai-policy-pack                # full metadata for one module
dot cli install ai-policy-pack             # verify and preview changes
dot cli install ai-policy-pack --yes       # verify, persist, and apply
dot cli update                             # preview newer versions of what is installed
dot cli update ai-policy-pack --yes        # update one module
dot cli remove ai-policy-pack              # preview what a removal deletes
dot cli remove ai-policy-pack --yes        # remove it
dot cli list                               # list locally installed modules
dot cli registry show                      # show active registry URL
dot cli registry set <url>                 # point at a different registry
```

The registry index is cached locally under `${XDG_CACHE_HOME:-~/.cache}/dotfiles/registry/` with a 6 hour TTL, in a file named for the URL it was fetched from (`index-v2-<digest>.json`) so changing the registry URL never serves the previous registry's index. When a fetch fails, a cached index is used only while it is younger than 7 days. When the default registry does not answer, `dot` takes the same file from this repository on GitHub, and checks the same signature and SHA-256; another registry has no second address. Override the URL one-off via `DOTFILES_REGISTRY_URL=<url> dot cli list --available`.

Every fetched index must carry a minisign signature at `<url>.minisig` that verifies against `security/registry.pub` in this repository; an index without one is refused. `DOTFILES_REGISTRY_PUBKEY=<file>` verifies against another key (a private registry). For local development only, `DOTFILES_REGISTRY_UNSIGNED=1` lets a `file://` index skip verification, with a warning; it never applies to `https://`.

## JSON contract

A registry index is a single JSON document:

```json
{
  "version": 1,
  "updated": "2026-05-15T16:30:00Z",
  "registry": "sebastienrousseau/dotfiles",
  "modules": [
    {
      "name": "rust-dev-setup",
      "description": "Rust toolchain + cargo plugins + Helix/Neovim editor config",
      "repo": "https://github.com/example/rust-dev-setup",
      "version": "1.2.0",
      "tags": ["rust", "language", "dev"],
      "maintainer": "alice@example.com",
      "archive_url": "https://example.com/rust-dev-setup-1.2.0.tar.gz",
      "sha256": "f9a2c1b0a8d27c41b99c8c93641a0d476a0e54b23161847c47c780025ac7c4a1",
      "license": "MIT"
    }
  ]
}
```

Required keys: `name` (kebab-case, no more than 32 characters), `description` (no more than 200 characters), `version` (semver), `archive_url` (immutable HTTPS archive), and `sha256` (64 lowercase hexadecimal characters).

Optional keys: `repo` (HTTPS project URL), `tags` (lower-case array), `maintainer`, and `license` (SPDX identifier). The machine-readable contract is [`docs/schema/dot-registry-v1.json`](../schema/dot-registry-v1.json).

## Contributing a module

1. Build a gzip-compressed tar archive containing a chezmoi-source-compatible directory of plain files, under one top-level directory (`<name>-<version>/`): the installer takes a single top-level directory as the module root, so a module whose files all sit under, say, `dot_local/` would otherwise install to `~/bin`. Templates (`*.tmpl`), scripts (`run_*`), `.chezmoi*` files and the `exact_`, `remove_`, `create_`, `modify_`, `symlink_`, `encrypted_` and `external_` attributes are refused anywhere in the tree, as are links and absolute or `..` paths. Publish it at an immutable HTTPS URL, such as a versioned GitHub release asset.
2. Open a PR against `sebastienrousseau/dotfiles` adding one entry to `docs/registry.json` (alphabetical by `name`).
3. The PR runs CI checks for:
   - Runtime contract validity and unique, sorted module names.
   - Valid JSON for both the index and its published JSON Schema.
   - A pinned SHA-256 digest for every archive.
4. The maintainer re-signs the index offline (`minisign -Sm docs/registry.json -s <offline key>`) and commits `docs/registry.json.minisig`. CI (`tools/ci/check-registry.sh`) fails when the committed signature does not match the index.
5. Once merged, the GitHub Pages workflow re-deploys the registry; `dot cli list --available` picks it up within 6 hours (or immediately if the consumer purges the cache).

### Adding a command

A module that installs `~/.local/bin/dot-<word>` (in the archive, `dot_local/bin/executable_dot-<word>`) adds `dot <word>`. Nothing in this repository changes for it. The program gets the words after its own, and its exit status is `dot`'s. It can be a script or a compiled program, in any language, and can read files the module puts elsewhere, such as `~/.local/share/<word>/`. A word is lower-case letters, digits, `-` and `_`; a word `dot` already has always stays `dot`'s.

To try one before it is published, name it in an index of your own and set `DOTFILES_REGISTRY_URL=file:///path/index.json` and `DOTFILES_REGISTRY_UNSIGNED=1`, both to install it and to run it. `dot` warns each time.

### This repository's modules

A module of this repository's own is a directory `registry/modules/<name>/` with a `module.json` (`name`, `version`, `description`, and optionally `repo`, `tags`, `maintainer`, `license`) and a `files/` tree. `tools/registry/build_modules.py` builds each into `docs/registry/modules/<name>-<version>.tar.gz`, reproducibly (sorted entries, fixed times, owners and modes, no gzip timestamp), and writes its entry into `docs/registry.json`, pinned to that digest. The site serves the archives beside the index, at `https://doc.dotfiles.io/registry/modules/`, so they go live with it. `--check` fails when the index or a committed archive is not what a build writes, and `tools/ci/check-registry.sh` runs it. A change to a module's files therefore needs a new `version`, a build, and the index re-signed (step 4); keep the older archives, since a cached index may still name them.

## Install pipeline

`dot cli install <name>` is preview-first and does not mutate the workstation. Pass `--yes` only after reviewing the preview. The installer:

1. Verify the index signature, schema and freshness, then resolve the module entry.
2. Download the versioned archive using HTTPS and TLS 1.2 or newer (an `https://` index may only name `https://` archives).
3. Verify the archive against the registry's SHA-256 digest.
4. Reject absolute paths, parent traversal, symbolic links, hard links and every chezmoi-active name before extraction.
5. Preview without chezmoi: the archive listing, then `diff -u` against each file that already exists in `$HOME`.
6. With `--yes`, persist it at `${XDG_DATA_HOME:-~/.local/share}/dotfiles/modules/<name>/<version>` and apply that exact verified source with `chezmoi apply --config /dev/null --config-format toml` and a throwaway persistent state and cache, so your chezmoi config, hooks, data and script history are never involved. `installed.json` records every target path the module wrote, and `proof/` keeps the archive, the index and its signature, which the module's commands are checked against.

`dot cli verify [<name>]` checks what is installed, one module or all: it fetches the archive the signed index names, checks its SHA-256, and compares it with the kept copy and with the files in `$HOME`. It names every file that differs and exits 1. For a version the index no longer lists, it checks against `installed.json`, which is not signed, and says so.

## Update and remove

`dot cli update [<name>]` and `dot cli remove <name>` preview too, and change something only with `--yes`. Both act only on modules `dot cli install` put here.

An update goes to the version the signed index names, through the same checks as an install. It first checks the installed version against its kept archive and signature, and refuses a module whose files changed, or one whose new version adds a file you already have with other content. A file you edited in `~/.config` is kept as you left it; a file the new version no longer has is deleted. If any step fails or is interrupted, the old files, record and proof are put back and the command exits 1. An older version in the index is never installed.

A removal deletes the files the module installed that are still as it installed them, then its record. It names and keeps every file you changed and every file another installed module has too. Folders stay, even when empty.

## Security model

- Installing runs nothing: only plain files are accepted, and they are written with your user privileges. Review the preview and publisher before passing `--yes`.
- A module's command runs when you type it, never by itself. Before every run, without the network, `dot` checks the index's signature, the archive's SHA-256 against that index, and that the module's files (but for `~/.config`, which is yours to edit) are still the archive's. If anything differs it does not run, and `dot` says what.
- The SHA-256 pin binds installation to the reviewed archive bytes, even if the hosting release later changes.
- The index is signed with an offline minisign key; its public half is `security/registry.pub`. HTTPS adds transport confidentiality, not trust.
- Rollback: the newest `updated` timestamp ever accepted per registry URL is kept under `${XDG_STATE_HOME:-~/.local/state}/dot/cli/registry/`, and an older (or undated) index is refused.
- Registry text (descriptions, maintainers, tags) is stripped of control characters before it is printed.

## Why this lives in this repo (for now)

A vendor-neutral registry would be ideal but adds operations cost. Hosting `registry.json` under this repo's `docs/` directory and serving it via GitHub Pages keeps the maintenance burden near zero while the registry is small. If/when the registry outgrows GitHub Pages, the JSON contract is stable and the index can move to a dedicated subdomain.
