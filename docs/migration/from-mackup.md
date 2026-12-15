---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Mackup

Mackup syncs application settings by symlinking files from `$HOME` into
iCloud Drive or Dropbox. On modern macOS releases, iCloud Drive symlinks
for application preferences routinely break atomic `NSUserDefaults`
writes or leave evicted placeholders at login. This framework renders
real files into `$HOME` via chezmoi, encrypts secrets with `age` and
`sops`, and manages safe iCloud home-folder links separately via
`dot system icloud`.

## Concept mapping

| Mackup | Here |
| --- | --- |
| `mackup backup` | `dot doctor snapshot new` + `dot config save` |
| `mackup restore` | `dot sync` (`dot config apply`) |
| `mackup uninstall` | `dot doctor rollback` |
| `[applications_to_sync]` in `.mackup.cfg` | `defaults/dot_config/` + `.chezmoiignore.tmpl` |
| Plaintext credentials in cloud storage | `age` / `sops` encrypted secrets (`dot secret init`, `dot secret set`) |
| Manual iCloud folder symlinks | `dot system icloud status` / `dot system icloud apply` |

## 1. Restore real files from Mackup symlinks

Copy your synced files back into `$HOME` as real files before running
the installer so chezmoi sees concrete files rather than cloud symlinks:

```sh
cp -a ~/.mackup.cfg ~/mackup.cfg.bak 2>/dev/null || true
mackup uninstall
tar -czf ~/mackup-post-uninstall-$(date +%F).tar.gz -C "$HOME" \
  .bashrc .zshrc .gitconfig .config 2>/dev/null || true
```

## 2. Install and move secrets out of cloud storage

Run the verified release installer (`docs/guides/INSTALL.md`), bring
your custom app configs under management, and encrypt tokens instead of
leaving them in iCloud Drive or Dropbox:

```sh
bash "$installer_dir/dotfiles-install.sh"
dot config add ~/.config/nvim
dot secret init
```

## 3. Verify health and iCloud folder links

```sh
dot diff
dot sync
dot system icloud status
dot doctor --json
```

## Rolling back

Remove the framework, restore your `.mackup.cfg`, and re-link via
Mackup:

```sh
dot config uninstall --force
cp -a ~/mackup.cfg.bak ~/.mackup.cfg 2>/dev/null || true
mackup restore
```

## What you gain, what you lose

**Gain:** real files in `$HOME` (compatible with macOS Sonoma+
preference daemons), Git history and per-host templates instead of
unversioned cloud overwrites, `age`/`sops` secret encryption, and
verified iCloud folder symlinking (`dot system icloud`).

**Lose:** zero-Git automatic file syncing through Dropbox/iCloud Drive.
Changes propagate explicitly through Git (`dot config save` and
`dot config update`) rather than background cloud file watchers.
