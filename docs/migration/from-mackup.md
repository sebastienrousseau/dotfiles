---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Mackup

Mackup syncs application configs by symlinking files from `$HOME` into
iCloud Drive or Dropbox. On macOS Sonoma and later, iCloud Drive symlinks
can cause app preferences to silently break or duplicate. This framework
renders real files in `$HOME` via chezmoi, encrypts secrets with `age` /
`sops`, and manages iCloud folder links separately with explicit safety
checks.

## Concept mapping

| Mackup | Here |
| --- | --- |
| `mackup backup` | `dot system snapshot` + `git commit` in `~/.dotfiles` |
| `mackup restore` | `dot config apply` |
| `mackup uninstall` | `dot system rollback` |
| `[applications_to_sync]` in `.mackup.cfg` | `defaults/dot_config/` + `.chezmoiignore.tmpl` |
| Plaintext credentials in cloud drive | `age` / `sops` encrypted secrets (`dot secret`) |

## Safe migration sequence

1. First restore real files from Mackup symlinks before applying dotfiles:

```bash
mackup uninstall
dot config diff
```

2. Move any sensitive configs (SSH keys, tokens, `.env` files) into `dot secret` rather than plaintext cloud storage.
3. Run `dot config apply` and verify with `dot doctor --json`.
