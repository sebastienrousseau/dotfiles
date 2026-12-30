---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from a bare git repo

The `git --git-dir=$HOME/.dotfiles --work-tree=$HOME` pattern, usually
behind a `config` alias. No dependencies, no symlinks, no templating —
and `$HOME` is the work tree, which is the part that has to change.

## Concept mapping

| Bare repo | Here |
|---|---|
| `config add ~/.bashrc` | `dot config add ~/.bashrc` |
| `config commit` / `config push` | ordinary `git` inside `$(dot cd)` |
| `config status` | `dot status` |
| `config checkout` on a new machine | `dot config init <user>` |
| `.gitignore` with `*` at `$HOME` | not needed — `$HOME` is not a work tree |
| `showUntrackedFiles = no` | not needed, same reason |
| Per-host: branches | `.tmpl` files with `{{ if }}` |
| Nothing | `dot doctor`, `dot doctor fix`, `dot doctor rollback`, secrets, provisioning |

## 1. Inventory and back up

```sh
alias config='git --git-dir=$HOME/.dotfiles --work-tree=$HOME'

config ls-files > ~/bare-inventory.txt
wc -l ~/bare-inventory.txt
tar -czf ~/bare-backup-$(date +%F).tar.gz -C "$HOME" -T ~/bare-inventory.txt
```

Push first if the repo has a remote — the safest rollback is a clone:

```sh
config status
config push
```

## 2. Note your branch layout

Per-host branches are the one thing that needs a design decision. List
them before you start:

```sh
config branch -a
config log --oneline --graph --all | head -20
```

Every branch becomes conditional blocks in one file. Diff two branches
now, while the context is fresh:

```sh
config diff main work-laptop -- .bashrc
```

## 3. Install

The bare repo is at `$HOME/.dotfiles`, which is also this project's
default clone location. The installer does not recognise a bare repo
as a source: it tries to clone into `$HOME/.dotfiles`, the clone fails
because the directory is not empty, and the install stops. Move it
first:

```sh
mv "$HOME/.dotfiles" "$HOME/.dotfiles.bare.bak"
alias config='git --git-dir=$HOME/.dotfiles.bare.bak --work-tree=$HOME'

# In this terminal, do step 1 (download and check) of docs/guides/INSTALL.md first.
bash "$installer_dir/dotfiles-install.sh"
```

Your files in `$HOME` are untouched by the move — only the git
metadata directory changed name. The install itself then applies this
repo's defaults over them, after copying the files it overwrites to
`~/.dotfiles.bak.<timestamp>`; step 4 puts your committed versions back.

## 4. Import

```sh
(cd "$HOME" && config checkout -- .)   # your committed versions, over the defaults
while read -r f; do
  [ -e "$HOME/$f" ] && dot config add "$HOME/$f"
done < ~/bare-inventory.txt

dot status
```

Where the framework ships a path as a template (`~/.config/starship.toml`
is `defaults/dot_config/starship.toml.tmpl`), `dot config add` asks whether
to remove the template attribute; yes replaces the framework's template
with your plain file, no keeps the template for you to merge into.
`~/.gitconfig` is replaced without a question: to keep the framework's
`defaults/modify_dot_gitconfig`, leave that file out of the loop.

## 5. Collapse branches into templates

Take the differences you diffed in step 2 and express them as
conditions in a single `.tmpl`:

```text
export EDITOR=nvim
{{ if eq .chezmoi.hostname "work-laptop" }}
export HTTP_PROXY=http://proxy.corp:3128
export NPM_CONFIG_REGISTRY=https://nexus.corp/repository/npm/
{{ end }}
{{ if eq .chezmoi.os "darwin" }}
export HOMEBREW_NO_ANALYTICS=1
{{ end }}
```

`chezmoi chattr +template` turns the added `defaults/dot_bashrc` into
`defaults/dot_bashrc.tmpl`. Rendering is testable without applying:

```sh
chezmoi chattr +template ~/.bashrc
chezmoi execute-template < ~/.dotfiles/defaults/dot_bashrc.tmpl
```

## 6. Apply and verify

```sh
dot diff
dot sync
dot doctor

while read -r f; do
  [ -e "$HOME/$f" ] || echo "MISSING: $f"
done < ~/bare-inventory.txt
```

## 7. Clean up

```sh
# Only if you had the $HOME/.gitignore containing '*' trick:
grep -q '^\*$' "$HOME/.gitignore" 2>/dev/null && $EDITOR "$HOME/.gitignore"

# Remove the alias from your shell rc, then, once confident:
rm -rf "$HOME/.dotfiles.bare.bak"
```

Do not remove the backup until you have pushed the new source tree
somewhere and used it for a while.

## Rolling back

```sh
bash ~/.dotfiles/scripts/uninstall.sh --force
rm -f ~/.zshenv    # the framework's: it points zsh at ~/.config/zsh, not ~/.zshrc
[ ! -e "$HOME/.dotfiles" ] || mv "$HOME/.dotfiles" "$HOME/.dotfiles.imported"
mv "$HOME/.dotfiles.bare.bak" "$HOME/.dotfiles"
git --git-dir=$HOME/.dotfiles --work-tree=$HOME checkout -- .
```

The uninstaller keeps this project's checkout when it holds edits of yours,
as after step 4. The third line moves it aside: delete
`~/.dotfiles.imported` once nothing in it is needed.

Or, if you pushed in step 1, clone the remote bare again — which is
why step 1 says to push.

## What you gain, what you lose

**Gain:** templating instead of branch-per-host (the bare-repo
pattern's real weakness: merging a change across five host branches);
a CLI with diagnostics and repair; secrets; provisioning hooks;
multi-shell parity; signed releases.

**Lose:** zero dependencies. The bare-repo trick needs nothing but
git, and that is a genuine virtue — especially on a locked-down host.
You also lose `$HOME` as a work tree, so `git status` there no longer
tells you what changed; `dot status` does. And the setup no longer
fits in a three-line shell alias you can retype from memory.
