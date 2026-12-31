---
render_with_liquid: false
---

# Migration and Upgrade Guide

## How to Upgrade

```bash
dot update   # the newest release, its tools and, after asking, your packages
dot doctor   # check the result
```

`dot update` prints one line for each part and says which one failed. To move
only the configuration, run `dot config update`.

Do not run `git pull` in `~/.dotfiles`. The installer leaves a release there,
not a branch: `git pull` answers "Already up to date", exits 0 and changes
nothing. It also checks no signature; both commands above
[do](../security/UPDATE_VERIFICATION.md).

## Upgrading to 0.2.581

Releases before 0.2.581 put files on your computer that were meant for the maintainer of this project alone: their rules for AI agents, which let an agent merge pull requests and sign off commits in your name, their coding standards, and on macOS a job that copied their repositories to `~/Code` each night.

0.2.581 stops the job and removes its script, `~/.local/bin/corralctl-sync.sh`. It names the rule files that are still there and leaves them, because you may have written in them since. Look at each, and delete those that are not yours:

```bash
head -5 ~/.claude/CLAUDE.md ~/.codex/AGENTS.md ~/.perplexity/AGENTS.md ~/.gemini/GEMINI.md ~/Code/*.md
```

The maintainer's `~/.claude/CLAUDE.md` says "Personal, cross-project Claude Code preferences" in its first lines, and `~/Code/AGENTS.md` "Code Repositories Standard". A repository you did not clone yourself in `~/Code` may come from the nightly job.

## Version History

This history stops at v0.2.501. [`CHANGELOG.md`](../../CHANGELOG.md)
records every later release and its breaking changes.

### v0.2.501

- **Wallpaper-driven theme engine** — themes auto-generated from wallpapers via K-Means in CIELAB color space (no hand-crafted themes)
- **Dynamic HEIC support** — custom wallpapers ship as Apple-compatible single-file dynamic HEIC; macOS auto-switches dark/light
- **System wallpaper discovery** — pulls themes from `/System/Library/Desktop Pictures/` (macOS) and `/usr/share/backgrounds/` (Linux)
- **`dot theme rebuild`** — parallel K-Means generation (4 jobs), mtime-based caching, orphan cleanup
- **WCAG AAA enforcement** — all generated themes pass 7:1 contrast for fg/bg, accent_text/accent, c15/bg
- **macOS accent from wallpaper hue** — `dot-theme-sync` reads `macos_accent` from themes.toml and forces UI refresh
- **HEIC → PNG auto-conversion** on Linux for non-HEIC-aware desktops
- **Build artifact redirection** — Cargo, Go, pip, uv, Zig caches → `/tmp/builds/` (cleared on reboot)
- **CI dedup** — `ci-enforced.yml` reuses `reusable-shell-lint.yml` and `reusable-test-suite.yml`

### v0.2.500

- Added AI CLIs: Autohand Code, Mistral Vibe, Qwen Code, ZAI
- Removed Cline CLI (broken upstream dependency)
- Interactive mise installer for missing AI providers
- Mise-first provisioning for all AI tools
- User extension points: rc.d.local, modules.d, custom dot commands
- SSH config hardening template
- Ghostty and WezTerm terminal configs
- Modern CLI tools: delta, fd, dust, bottom, lazygit, lazydocker, tldr
- Auto-prewarm after dot apply
- Expanded Atuin history filters

### v0.2.497

- Theme system with Catppuccin integration
- Linux desktop parity (Niri, Waybar, Fuzzel)
- AI tooling expansion (Kiro, OpenCode)
- Coverage contracts and QA docs

### v0.2.496

- Verified chezmoi installer
- Shell startup optimization
- Property-based tests

## Breaking Changes

If you are upgrading from v0.2.500 or earlier, note these changes:

1. **`themes.toml` is now generated** — do not hand-edit. `dot theme rebuild` makes themes from your own wallpapers, in a file of their own
2. **Theme names changed** — old hand-crafted names (e.g. `catppuccin-mocha`, `macos-tahoe-dark` with hardcoded palettes) are replaced by wallpaper-derived names. The picker only shows paired wallpaper themes.
3. **Wallpaper format** — custom wallpapers should be dynamic HEIC (single file, both appearances). Use `bash plugins/theme/libexec/merge-wallpaper.sh` to merge separate dark/light pairs.
4. **Build caches relocated** — Cargo/Go/pip/uv/Zig now write to `/tmp/builds/`. Restart your shell after upgrade so `mise [env]` picks up the new paths.

If you are upgrading from v0.2.497 or earlier:

1. **Cline CLI removed** — if you used `dot cline`, switch to a different AI CLI
2. **AI tools now install through mise** — run `mise install` to set up AI providers
3. **SSH config hardening** — check `~/.ssh/config` after apply, as it may change your current settings

## Rollback

If something goes wrong after an upgrade:

```bash
# Put back the files the upgrade changed
dot doctor rollback

# Or go back to an earlier backup
dot doctor rollback status         # List the backups
dot doctor rollback rollback-to 3  # Go back to backup #3

# Then stop the next apply from bringing the change back:
# reset the source to its last tag and apply that
dot doctor rollback git-reset
```

## Before You Upgrade

- [ ] Run `dot doctor` — make sure everything is healthy
- [ ] Run `dot diff` — review any pending changes
- [ ] Copy anything a rollback does not cover: it restores the files an apply
      changes, not packages or data ([what it covers](../manual/01-concepts/05-self-healing.md#rollback))
- [ ] Read CHANGELOG.md for breaking changes

## After You Upgrade

- [ ] Run `dot doctor` — make sure the upgrade worked
- [ ] Run `dot shell update --prewarm` — rebuild shell caches
- [ ] Restart your shell: `exec zsh`
- [ ] Test AI tools: `dot ai`
