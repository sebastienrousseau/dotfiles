---
render_with_liquid: false
---
{% raw %}

# Reference: Feature Flags

Feature flags toggle optional subsystems. Defaults live in `defaults/.chezmoidata.toml`; override them per host under `[data.features]` in `~/.config/chezmoi/chezmoi.toml`. Hardware presets in `.chezmoidata/hardware.toml` carry no flags.

## Global Flags (`.chezmoidata.toml`)

```toml
[features]
alias_wrapper = false
dms = true
zellij = false
rust_dev_tools = false
extra_runtimes = false
go_dev_tools = false
infra_tools = false
maintainer = false
static_sites = false
dot_ai = true
gui_apps = false
ai_theme_sync = true
linux_desktop = false
niri = false
fuzzel = false
foot = false
kanshi = false
corral_gitea_mirror = false

[features.ai_theme_providers]
codex = true
claude = true
gemini = true
agy = true
qwen = true
opencode = true
```

## Per-Host Overrides (`~/.config/chezmoi/chezmoi.toml`)

```toml
[data.features]
niri = true
linux_desktop = true
corral_gitea_mirror = true
```

Values here replace the defaults for that host at render time.

## Flag Catalogue

### `linux_desktop` — Linux Desktop Configs

When `true`:

- Deploys `~/.config/environment.d`, the systemd user units in `~/.config/systemd` and `~/.config/mako` (left out by `.chezmoiignore.tmpl` when `false`)
- Ghostty uses top GTK tabs and copy-on-select; Kitty sets `linux_display_server wayland`
- fontconfig turns off subpixel (rgb) rendering

The Ghostty, Kitty and fontconfig changes also follow `niri`. On macOS the Linux desktop paths stay ignored whatever the flag says.

### `niri` — Niri Window Manager

When `true`:

- Deploys `~/.config/niri/config.kdl`, `~/.local/bin/start-niri` and the Wayland session files
- The Niri config reads the hardware defaults or the `.machine` preset (output, scale, refresh rate)
- Turns on the same Ghostty, Kitty and fontconfig changes as `linux_desktop`

Requires: Niri installed.

### `zellij` — Zellij Terminal Multiplexer

When `true`:

- Deploys `~/.config/zellij/config.kdl` (its theme is set in that file, not derived from the active palette)
- Adds Zellij to the Linux package provisioning

Requires: Zellij installed (or the Linux provisioning step).

### `gui_apps`: macOS GUI Apps

When `true`, `install.sh --provision` (and the next `chezmoi apply`) on macOS also runs `brew bundle` on `~/.config/shell/Brewfile.cask`: 32 casks, among them terminals, editors, utilities and mactex (about 5 GB). The downloads took 6 to 17 minutes on a CI runner, so a fresh install leaves them out. `Brewfile.cli` is installed either way. Turning the flag on changes the provisioning script, so the next apply runs it; turning it off removes nothing.

Requires: macOS and Homebrew, which `--provision` installs.

### `rust_dev_tools`: Rust Development Tools

When `true`, `install.sh --provision` (and the next `chezmoi apply`) also builds cargo-edit, cargo-watch, cargo-audit, cargo-outdated, cargo-expand, cargo-nextest and cargo-deny with `cargo install --locked` at the versions pinned in `[rust_tools]`. They compile from source, about 16 minutes on a CI runner, so a fresh install leaves them out. No other Rust tool is compiled. Turning the flag on changes the provisioning script, so the next apply runs it; turning it off removes nothing.

Requires: rustup, which `--provision` installs.

### `extra_runtimes`: Runtimes the Dotfiles Do Not Use

When `true`, chezmoi deploys `~/.config/mise/conf.d/20-runtimes.toml`, which has Java, Ruby, Zig, Deno, Bun, PowerShell, Python 3.15 and pandoc; the next `mise install` installs them. They took about a fifth of a fresh setup, so it leaves them out. A host that already has them (Java in mise) keeps the file whatever the flag says.

### `go_dev_tools`: Go Development Tools

When `true`, `install.sh --provision` (and the next `chezmoi apply`) builds gopls, dlv, gofumpt, goimports, gomodifytags, impl, gotests and goplay at the versions pinned in `[go_tools]`, and chezmoi deploys `~/.config/mise/conf.d/21-go-tools.toml`, which has govulncheck. They compile from source, up to four minutes on a small machine, so a fresh install leaves them out. A host that already has them keeps them.

### `infra_tools`: Containers and Infrastructure

When `true`, `install.sh --provision` also installs podman, terraform, terraform-docs, tflint, trivy, packer, vagrant, ansible and sccache on Linux, those the distribution has, and ansible-lint, checkov and molecule on Linux and macOS. On Ubuntu they were 85 of the 119 MB of packages. Turning the flag off removes nothing.

### `static_sites`: Static-Site Toolchain

When `true`, chezmoi deploys `~/.config/mise/conf.d/10-static-sites.toml`, which pins ssg (the Static Site Generator) for the hosts that build the static websites; the next `mise install` builds it from crates.io, about 8 minutes, so a fresh install leaves it out. Turning the flag off stops deploying the file; mise keeps an ssg it already installed.

Requires: rustup, which `--provision` installs.

### `dot_ai`: The Screen of `dot ai`

When `true` (the default), chezmoi deploys the source of the screen, and installs the program once `DOTFILES_AI=1` asks for the AI tools. When `false`, the next `dot apply` removes the program and its source. Your threads stay in `~/.local/state/dot/ai`, and `dot ai run`, `dot ai start` and the other commands work without it.

### `fuzzel`, `foot`, `kanshi`: Wayland Tools

When `true`, deploys `~/.config/fuzzel/`, `~/.config/foot/` or `~/.config/kanshi/` respectively. The Fuzzel and Foot configs take their colours from the active theme. No effect on macOS.

### `corral_gitea_mirror`: GitHub to Gitea Mirror

Linux only. When `true`, deploys `corralctl.service`, `corralctl.timer` and the `corralctl-*` scripts in `~/.local/bin`, and enables the timer with `systemctl --user enable --now corralctl.timer`. Meant for one machine; enable it per host.

### `maintainer`: The Maintainer's Own Rules and Jobs

For the maintainer of this project; leave it `false`. When `true`, deploys their rules for AI agents (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.perplexity/AGENTS.md`, and the Gemini CLI's link to `~/Code/GEMINI.md`), the standards in `~/Code` with `standards-sync` and its daily check, and on macOS a nightly `corralctl` copy of their repositories into `~/Code`.

Releases before 0.2.581 installed these for everybody. The rules let an agent merge pull requests and sign off commits, so nobody else should have them. The first apply of 0.2.581 stops the nightly job and removes its script; it names the rule files that are left and deletes none, as they may be yours by now. See [Upgrading to 0.2.581](../../operations/MIGRATION.md#upgrading-to-02581).

### `ai_theme_sync` and `ai_theme_providers`: AI CLI Appearance

When `ai_theme_sync` is `true`, a theme switch (`dot-theme-sync`) also aligns the installed AI CLIs' themes with the active palette, for each provider set to `true` under `ai_theme_providers` (`codex`, `claude`, `gemini`, `agy`, `qwen`, `opencode`). Provider configs stay user-owned: malformed or concurrently changed files are never overwritten.

### `alias_wrapper`

When `true`, `alias` on its own draws a table of all aliases in zsh, when `gum` is installed (`rc.d/99-alias-wrapper.zsh`). In a pipe, or with arguments, it is zsh's own `alias`, as it is when the flag is `false`.

### `dms`: Dank Material Shell and Matugen

On Linux, when both `linux_desktop` and `dms` are `true`, chezmoi deploys `~/.config/dms/` and `~/.config/matugen/`, and `niri/config.kdl` includes the DMS layout/keybind fragments. Headless Linux and WSL hosts (`linux_desktop = false`) skip both directories.

### Flags That Are Gone

`waybar`, `mako`, `touch`, `t2` and `surface` were removed in 0.2.581: nothing read them, so setting them changed nothing. If your `chezmoi.toml` still has one, nothing breaks, and you can delete the line. Waybar's settings are always installed on Linux, Mako's come with `linux_desktop`, and the hardware settings come from your [machine preset](../02-tutorials/03-create-profile.md). <!-- version-sync:keep -->

## Using a Flag in a Template

```go
{{ if .features.niri }}
# Niri-specific config
{{ end }}
```

## Checking Active Flags

```sh
chezmoi execute-template '{{ .features | toToml }}'
```

On a host with no overrides this prints the defaults:

```
ai_theme_sync = true
alias_wrapper = false
corral_gitea_mirror = false
dms = true
foot = false
fuzzel = false
gui_apps = false
kanshi = false
linux_desktop = false
niri = false
rust_dev_tools = false
extra_runtimes = false
go_dev_tools = false
infra_tools = false
maintainer = false
static_sites = false
dot_ai = true
zellij = false

[ai_theme_providers]
  agy = true
  claude = true
  codex = true
  gemini = true
  opencode = true
  qwen = true
```

`dot config profile show` lists the `[features]` defaults from the source, without per-host overrides.

## Adding a New Flag

1. Add to `defaults/.chezmoidata.toml`:

   ```toml
   [features]
   my_new_flag = false
   ```

2. (Optional) Turn it on for one host in `~/.config/chezmoi/chezmoi.toml`:

   ```toml
   [data.features]
   my_new_flag = true
   ```

3. Use in templates:

   ```go
   {{ if .features.my_new_flag }}
   # conditional config
   {{ end }}
   ```

4. Document here with the flag's purpose and requirements

## Flag Deprecation

Flags can be deprecated without breaking existing hosts. The deprecation process:

1. Mark the flag as deprecated in this document
2. Leave the flag evaluation in place for one release
3. In the subsequent release, remove the template branches and the flag definition
4. Users who had the flag set will see it ignored — no errors

## See Also

- [Configuration Files](02-config-files.md)
- [Create a Profile](../02-tutorials/03-create-profile.md)
{% endraw %}
