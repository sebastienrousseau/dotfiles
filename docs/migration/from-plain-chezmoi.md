---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from plain chezmoi

The shortest migration here, because there is no engine change: this
framework *is* chezmoi, plus a source-tree layout, a CLI, and the
tooling around them. Your templates, your `.chezmoidata`, and your
muscle memory all carry over.

You can also stop after step 2 and keep using `chezmoi` commands
directly forever. Nothing here replaces chezmoi; `dot` shells out to it.

## What actually changes

| Plain chezmoi | Here |
|---|---|
| Source at `~/.local/share/chezmoi` | Source at `~/.dotfiles`, with `.chezmoiroot` pointing chezmoi at `defaults/` |
| Everything at the source root | `defaults/` = your files; `bin/`, `lib/`, `scripts/`, `docs/`, `tests/` = the framework |
| `chezmoi apply` | `dot sync` (which runs `chezmoi apply` with sensible exclusions) |
| `chezmoi diff` / `status` | `dot diff` / `dot status` — same thing, prettier |
| — | `dot doctor`, `dot doctor status`, `dot doctor fix`, `dot doctor rollback`, `dot attest` |
| `chezmoi secret` | `dot secret` (age + sops) |
| `run_onchange_` scripts | same (under `defaults/`, run on apply), plus `install/provision/`, which apply never runs: only `install.sh --provision` (or `DOTFILES_PROVISION=1`) does |

**`.chezmoiroot` is the key idea.** It contains `defaults`, so chezmoi
treats `~/.dotfiles/defaults/` as the source root. Framework code sits
outside that directory and is therefore never deployed to `$HOME`.

## 1. Back up and record

```sh
chezmoi source-path
chezmoi managed > ~/chezmoi-managed.txt
wc -l ~/chezmoi-managed.txt

cp -a "$(chezmoi source-path)" ~/chezmoi-source-backup-$(date +%F)
tar -czf ~/chezmoi-backup-$(date +%F).tar.gz -C "$HOME" -T ~/chezmoi-managed.txt
```

Commit and push your existing source repo if it has a remote. That is
the real backup.

## 2. Know what the installer does with your source

`install.sh` looks for an existing source before it clones anything:

- If `~/.dotfiles` is a git checkout, it applies that.
- Otherwise, if `~/.local/share/chezmoi` (chezmoi's default source) is
  a git checkout, it **moves** that directory to `~/.dotfiles`, sets
  `sourceDir` in `~/.config/chezmoi/chezmoi.toml`, and applies *your*
  repo. It does not clone this framework at all.
- Otherwise it clones the framework into `~/.dotfiles`, sets
  `sourceDir` to it, and applies the framework's defaults over your
  files.

So to get the framework, move your source aside first. That leaves
two paths:

**A. Keep your own repo** (you have a dotfiles repo you want to keep
as the source of truth): install the framework, then move your files
into `defaults/`.

**B. Adopt this repo's defaults** and layer your changes on top: move
your source aside as below, run the installer, and stop there.

Path A continues below.

## 3. Install and relocate your source tree

```sh
old_source="$(chezmoi source-path)"
mv "$old_source" ~/chezmoi-source-old

# In this terminal, do step 1 (download and check) of docs/guides/INSTALL.md first.
bash "$installer_dir/dotfiles-install.sh"

# chezmoi refuses two sources for one file (dot_gitconfig beside
# modify_dot_gitconfig), so drop the framework's copy of each file you bring.
while read -r f; do
  shipped="$(chezmoi source-path "$HOME/$f" 2>/dev/null)" || continue
  if [ -f "$shipped" ]; then rm "${shipped:?}"; fi
done < ~/chezmoi-managed.txt

# Copy your source files under defaults/, preserving chezmoi's naming.
# The metadata files are left out here and merged by hand below.
rsync -av --exclude '.git' --include '.chezmoiscripts' --exclude '.chezmoi*' \
  ~/chezmoi-source-old/ ~/.dotfiles/defaults/
```

Then reconcile the chezmoi-metadata files, which exist in both
`~/chezmoi-source-old/` and `~/.dotfiles/defaults/`: merge yours into
the framework's rather than overwriting:

| File | What to do |
|---|---|
| `.chezmoidata.toml` | **Merge.** The framework's carries `dotfiles_version`, `profile`, and `features`; keep those and add your keys. |
| `.chezmoiignore` | Merge into `.chezmoiignore.tmpl`; the framework's entries are feature-flag-gated. |
| `.chezmoiexternal.*` | Merge into `.chezmoiexternal.toml.tmpl`. |
| `.chezmoi.toml.tmpl` | Merge your prompts into the framework's. |
| `.chezmoitemplates/` | Merge; name collisions are the only risk. |
| `.chezmoiscripts/`, `run_*` | Already copied as they are. |
| A folder under another name, such as `private_dot_config/` beside `dot_config/` | Rename yours to the framework's, or chezmoi stops with "inconsistent state". |

Sanity-check the merge before applying anything:

```sh
cd ~/.dotfiles
chezmoi --source "$PWD" data | head -40
chezmoi --source "$PWD" managed | head
```

## 4. Preview, then apply

```sh
dot diff              # or: chezmoi diff — identical underneath
dot sync --check      # dry run
dot sync
dot doctor
```

Confirm nothing was dropped:

```sh
while read -r f; do
  [ -e "$HOME/$f" ] || echo "MISSING: $f"
done < ~/chezmoi-managed.txt
```

## 5. Optional: adopt the extras

None of these are required; adopt them when you want them.

```sh
dot secret init      # age-based secrets
dot theme list        # wallpaper-driven theming
dot config profile show      # profiles and feature flags
dot cli completion show fish > ~/.config/fish/completions/dot.fish
```

## Rolling back

The gentlest rollback of any of these guides, because chezmoi is still
the engine. `uninstall.sh` removes `~/.local/share/chezmoi` and
`chezmoi.toml`, so your source goes back after it, and `chezmoi init`
writes the config again from your own `.chezmoi.toml.tmpl`, if you have
one. When it says that it kept `~/.local/share/chezmoi`, move that folder
away before the `mv` below:

```sh
bash ~/.dotfiles/scripts/uninstall.sh --force
rm -f ~/.zshenv    # the framework's: it points zsh at ~/.config/zsh, not ~/.zshrc
mv ~/chezmoi-source-old ~/.local/share/chezmoi
chezmoi init --apply
```

Or simply point chezmoi back at your old source and carry on:

```sh
chezmoi init --source "$(ls -dt ~/chezmoi-source-backup-* | head -n 1)"
```

## What you gain, what you lose

**Gain:** the `dot` CLI (diagnostics, repair, rollback, attestation,
fleet); a curated multi-shell configuration with parity across bash,
zsh, fish, nushell and PowerShell; secrets, theming and provisioning
already wired; a test suite and CI you can run against your own
changes; signed, attested releases.

**Lose:** simplicity. Plain chezmoi is one binary and your files;
this adds a source-tree convention, a CLI layer, and opinions about
shell configuration you may not share. If you already have a chezmoi
setup you are happy with, "it works and I understand every line" is a
perfectly good reason to stay.
