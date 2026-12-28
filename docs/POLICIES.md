---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Policies and stability

## Versioning

Releases follow [SemVer](https://semver.org), with
`defaults/.chezmoidata.toml` as the source of truth: during the `0.2.x`
series every release is a patch bump, made from the single
`feat/v<version>` pull request and tagged as a signed `v<version>` tag on
`main`. `scripts/version-sync.sh` mirrors the version to every surface, and
`scripts/verify-release-versions` checks them in CI. A change that breaks
an existing machine is named in its `CHANGELOG.md` entry and, where
relevant, in [`operations/MIGRATION.md`](operations/MIGRATION.md).

## Minimum toolchain

The floors are bash 5.0 for the interactive configuration (3.2 for `dot`
and the installer), zsh 5.8, git 2.34, chezmoi 2.75.0 and PowerShell 7.5,
each one what CI runs. A floor rises only in a release whose
changelog says why. The table, the version axis and the history are in
[`MINIMUM-TOOLCHAIN.md`](MINIMUM-TOOLCHAIN.md).

## Deprecations

A deprecated alias or command is announced with its removal release
named up front: [`reference/ALIASES_DEPRECATIONS.md`](reference/ALIASES_DEPRECATIONS.md)
records each one, its replacement and its `Remove In` version, and a
renamed command keeps its old name for one family release
([ADR-020](adr/ADR-020-command-naming-system.md)).

Each pull request is compared with the last release by
`tools/ci/check-breakage.py`: a command, flag, exit code, JSON field or
exported Go symbol that went away or changed fails it. A break made on
purpose is written down in `tools/ci/breakage-allowed.toml` with its
reason, and announced in the changelog.
