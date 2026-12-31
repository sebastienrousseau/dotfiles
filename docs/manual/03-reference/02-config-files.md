---
render_with_liquid: false
---
{% raw %}

# Reference: Configuration Files

Every config file read or written by `.dotfiles`, with its schema and purpose.

## Source Repository

`.chezmoiroot` is `defaults`, so chezmoi's source state (data, templates, ignore rules) lives under `~/.dotfiles/defaults/`. Repo tooling (`mise.toml`, `scripts/`, `lib/`) stays at the root.

The pages of this manual write `~/.dotfiles` for the source. After an install with mise or a package manager it is the installed release instead, which the next update replaces: `dot config path show` prints the folder you have, and your own changes belong in a checkout (see [install methods](../02-tutorials/07-install-methods.md)).

| File | Purpose |
|:---|:---|
| `~/.dotfiles/defaults/.chezmoidata.toml` | Global defaults: theme, profile, version, features, install pins |
| `~/.dotfiles/defaults/.chezmoidata/hardware.toml` | `[hardware]` defaults and `[machines.<name>]` presets (macbook-t2, surface-pro, geekom-a9) |
| `~/.dotfiles/defaults/.chezmoidata/keybinds.toml` | Modifier hierarchy matrix |
| `~/.dotfiles/defaults/.chezmoidata/apple.toml` | **Generated** colours of the tmux bars (`make colours`, from `lib/dot/colour/colours.toml`) |
| `~/.dotfiles/defaults/.chezmoidata/secrets-patterns.toml` | Atuin `history_filter` patterns |
| `~/.dotfiles/defaults/.theme-manifest/themes.toml` | **Generated** theme palettes, do not edit |
| `~/.dotfiles/defaults/.chezmoiignore.tmpl` | Paths excluded from `chezmoi apply`, per OS and feature flag |
| `~/.dotfiles/defaults/.chezmoitemplates/` | Reusable template partials, alias and function sources |
| `~/.dotfiles/mise.toml` | Pinned runtime versions for the dotfiles repo |

## User-Owned Configuration

| File | Purpose | Git-tracked? |
|:---|:---|:---:|
| `~/.config/chezmoi/chezmoi.toml` | Per-host overrides (machine, theme, shell) | No |
| `~/.config/chezmoi/key.txt` | Age private key chezmoi decrypts with (the `age_identity` default) | No |
| `~/.config/sops/age/keys.txt` | Age private key sops reads | No |
| `~/.config/mise/config.toml` | Your own tool pins (`mise use -g`, `mise upgrade`) | No |
| `~/.config/mise/conf.d/00-dotfiles.toml` | Base tool list and settings (managed by this repo) | Via chezmoi |
| `~/.config/dotfiles/fleet.toml` | Fleet host list (optional) | No |
| `~/.config/git/allowed_signers` | SSH public keys trusted for commit verification | Via chezmoi (template) |

## `.chezmoidata.toml` Schema

An excerpt of `defaults/.chezmoidata.toml`:

```toml
dotfiles_version = "0.2.582"
profile = "laptop"

machine = ""

# Visual theme: family + mode, and the resolved palette name
theme = "maui-dark"
theme_family = "maui"
theme_mode = "auto" # auto, dark, or light

# Terminal settings
terminal_font_family = "JetBrainsMono Nerd Font"
terminal_font_size = 20
default_shell = "fish" # zsh, fish, or nu

# Git identity (should be set via chezmoi init prompts or local overrides)
name = ""
email = ""
signingkey = ""

# Feature flags (see 05-feature-flags.md)
[features]
alias_wrapper = false
dms = true
zellij = false
ai_theme_sync = true
linux_desktop = false
niri = false
# ... fuzzel, foot, kanshi, corral_gitea_mirror

[features.ai_theme_providers]
codex = true
claude = true
# ... gemini, agy, qwen, opencode
```

`dotfiles_version` is bumped by `version-sync.sh` at release time. The file also carries the install pins (`[tools]`, `[go_tools]`, `[rust_tools]`, `[tmux_plugins]`, `[ai_tools]`) and the alias settings (`[aliases.buckets]`, `[aliases.policy]`). There is no `[profiles]` table: `profile` is a name that templates read as `.profile`.

### Every key

To change a key for one machine, put it under `[data]` in the per-host file below: `features.niri` goes under `[data.features]`. Then run `dot sync`.

<!-- BEGIN GENERATED: tools/docs/gen_settings.py -->
<!-- Do not edit: change docs/settings.toml or the code, then run `make generate`. -->

| Key | Default | What it does |
|:---|:---|:---|
| `dotfiles_version` | `0.2.582` | Version of these dotfiles. A release sets it; do not change it. |
| `previous_dotfiles_version` | `0.2.581` | The version before it. A release sets it; do not change it. |
| `profile` | `laptop` | Kind of machine: `laptop`, `desktop`, `server` or `minimal`. See [Profiles](../../reference/PROFILES.md). |
| `machine` | empty | Name of a hardware preset in `defaults/.chezmoidata/hardware.toml`, for the screen settings of Niri and Kanshi. |
| `theme` | `maui-dark` | The palette in use. `dot theme set` writes it. |
| `theme_family` | `maui` | The wallpaper and palette family. `dot theme set` writes it. |
| `theme_mode` | `auto` | `auto` follows the light or dark setting of the system. `dark` and `light` stay. |
| `terminal_font_family` | `JetBrainsMono Nerd Font` | Font of every terminal and of VS Code. Install it with `dot theme font install`. |
| `terminal_font_size` | `20` | Its size in points. |
| `default_shell` | `fish` | Shell that Ghostty and Zellij start: `zsh`, `fish` or `nu`. |
| `name` | empty | Your name in Git commits. The installer asks for it. |
| `email` | empty | Your email address in Git commits. The installer asks for it. |
| `signingkey` | empty | Key that signs your Git commits. |
| `features.alias_wrapper` | `false` | In zsh, `alias` prints its list as a table. |
| `features.maintainer` | `false` | Only for the maintainer of dotfiles: installs their own rules for AI agents, the shared standards in `~/Code` and, on macOS, a nightly copy of their repositories. |
| `features.dms` | `true` | Linux desktop: installs the settings of Dank Material Shell and matugen. |
| `features.zellij` | `false` | Installs Zellij's settings, and Zellij on Linux. |
| `features.rust_dev_tools` | `false` | Also builds the Rust development tools. About 16 minutes. |
| `features.dot_ai` | `true` | The screen of `dot ai`: many agents side by side. `false` removes it and keeps your threads. |
| `features.static_sites` | `false` | Also installs the tool that builds the static websites. About 8 minutes. |
| `features.extra_runtimes` | `false` | Also installs Java, Ruby, Zig, Deno, Bun, PowerShell, Python 3.15 and pandoc. |
| `features.go_dev_tools` | `false` | Also builds the Go development tools. Up to 4 minutes. |
| `features.infra_tools` | `false` | Also installs podman, terraform, ansible and their scanners. |
| `features.gui_apps` | `false` | macOS: also installs the desktop apps of `Brewfile.cask`. Several GB. |
| `features.ai_theme_sync` | `true` | Gives the AI tools the colours of the theme. |
| `features.linux_desktop` | `false` | Installs the settings of a Linux desktop: Wayland, Mako and the systemd user services. |
| `features.niri` | `false` | Installs the settings and the session of the Niri window manager. |
| `features.fuzzel` | `false` | Linux: installs Fuzzel's settings. |
| `features.foot` | `false` | Linux: installs foot's settings. |
| `features.kanshi` | `false` | Linux: installs Kanshi's settings. |
| `features.corral_gitea_mirror` | `false` | Linux: copies your GitHub repositories to a Gitea server every night. For one machine. |
| `features.ai_theme_providers` | one for each | Which AI tools get those colours, one key for each tool. |
| `ollama.server` | `true` | macOS: keeps the Ollama server running. |
| `ollama.flash_attention` | `true` | Turns flash attention on, which needs less memory. |
| `ollama.kv_cache_type` | `q8_0` | Size of the numbers in the model's cache. |
| `ollama.max_loaded_models` | `1` | Models kept in memory together. |
| `ollama.num_parallel` | `1` | Requests one model answers together. |
| `ollama.context_length` | `32768` | Longest text, in tokens, that a model reads. |
| `ollama.keep_alive` | `30m` | How long a model stays in memory after its last answer. |
| `ollama.low_memory_gb` | `8` | A Mac with this much memory, in GB, or less gets the two values below. |
| `ollama.low_memory_context_length` | `8192` | The longest text on such a Mac. |
| `ollama.low_memory_keep_alive` | `2m` | How long a model stays in memory on such a Mac. |
| `tools.node_manager` | `mise` | Program that manages Node.js: `mise`, `fnm` or `nvm`. |
| `tmux_plugins.tpm_commit` | `7bdb7ca33c9cc6440a600202b50142f401b6fe21` | Exact version of the tmux plugin manager. |
| `aliases.buckets.system` | `true` | `false` leaves out the aliases for the system. |
| `aliases.buckets.svn` | `true` | `false` leaves out the aliases for Subversion. |
| `aliases.policy.strict_mode` | `false` | `true` asks before a dangerous alias runs. |
| `go_tools` | one for each | Exact versions of the Go tools. |
| `rust_tools` | one for each | Exact versions of the Rust tools. |
| `ai_tools` | one for each | Exact versions of the AI tools. |

<!-- END GENERATED -->

## `.chezmoidata/hardware.toml` Schema

```toml
# Defaults, used when no machine preset is selected
[hardware]
profile = "laptop"
scale = 1.0
hidpi = false
touchscreen = false
touchpad = true
max_refresh = 60
gpu = "integrated"
keyboard_layout = "us"
touchpad_accel = 0.0
touchpad_accel_profile = "adaptive"
output_name = ""
output_mode = ""

# Presets, selected by `machine = "<name>"`, with the same keys
[machines.macbook-t2]
scale = 2.0
hidpi = true
output_name = "eDP-1"
output_mode = "2560x1600@60"
# ...
```

Presets shipped: `macbook-t2`, `surface-pro`, `geekom-a9`. A preset replaces `[hardware]` as a whole (it is not merged key by key), and it carries no feature flags. Today only the Niri config template (`defaults/dot_config/niri/config.kdl.tmpl`) reads these values.

## `.theme-manifest/themes.toml` Schema

**Generated: the shipped set by a maintainer (`plugins/theme/libexec/rebuild-themes.sh --shipped`), and your own, `~/.local/share/dotfiles/themes.toml`, by `dot theme rebuild`. Both have this shape. Do not edit them by hand.**

```toml
[themes.<name>]
mode = "dark" | "light"
family = "<family-name>"
macos_accent = -1 .. 6     # -1=Graphite, 0=Red, 1=Orange, 2=Yellow, 3=Green, 4=Blue, 5=Purple, 6=Pink
wallpaper = "/absolute/path/to/wallpaper.heic"
source = "custom" | "system"

[themes.<name>.term]
bg, fg, cursor, cursor_text, sel_bg, sel_fg  # hex RGB
c0 .. c15                                    # 16 ANSI colors
grey0 .. grey11                              # grey ramp

[themes.<name>.ui]
accent, accent_text     # WCAG AAA enforced (7:1)
secondary, tertiary, text_muted
accent_on_surface, secondary_on_surface, tertiary_on_surface
error, warning, success, info
panel                   # 1.08-2.0 contrast vs bg
border
secondary_container, on_secondary_container, status_text

[themes.<name>.app]
nvim, nvim_style, lualine
gtk_theme, gtk_icon, gnome_shell, gnome_gtk
vscode, vscode_dark, vscode_light, vscode_icons
cat_wallpaper
starship_palette
```

The manifest is not chezmoi data: templates load it with `include ".theme-manifest/themes.toml" | fromToml` (see [Template Variables](04-templates.md)). See [Theme Engine concept](../01-concepts/03-theme-engine.md) for how values are derived.

## `~/.config/chezmoi/chezmoi.toml` (Per-Host)

Written by `chezmoi init` from `defaults/.chezmoi.toml.tmpl` (on a terminal it prompts for the age identity and recipient, profile, theme and git identity), then edited by hand or by `dot theme`. An excerpt:

```toml
encryption = "age"
sourceDir = "~/.dotfiles"

[age]
    identity = "~/.config/chezmoi/key.txt"
    recipient = "age1..."

[data]
profile           = "laptop"
theme             = "maui-dark"
git_name          = "Your Name"
git_email         = "you@example.com"
git_signingkey    = "~/.ssh/id_ed25519"
git_signingformat = "ssh"
machine           = "surface-pro"   # added by hand: selects [machines.surface-pro]
```

Fields here override same-named fields in `.chezmoidata.toml` at render time. Per-host feature flags go under `[data.features]`.

## `~/.dotfiles/mise.toml` (Pinned Versions)

Strict versions for working on the repo itself, with checksums in
`mise.lock`. Where a tool is also in the managed conf.d below, the version
agrees with it (exactly, or inside a floating conf.d version such as node
`"26"`); `tests/unit/install/test_pin_parity.sh` fails on any drift. Rust is
deliberately absent: rustup and each project's `rust-toolchain.toml` decide.
An excerpt:

```toml
[settings]
lockfile = true

[tools]
node = "26.15.1"
go = "1.26.12"
bun = "1.4.5"
starship = "1.28.1"
sops = "3.13.3"
wasmtime = "51.0.2"
# ...
```

## `~/.config/mise/conf.d/00-dotfiles.toml` (Managed)

The base layer, deployed by chezmoi and loaded first, so it has the lowest
precedence. It is the source of every tool version: `heal-tools`, the repo's
`mise.toml`, CI's wasmtime and `[ai_tools]` follow it. To move a version,
edit `defaults/dot_config/mise/conf.d/00-dotfiles.toml` and run
`chezmoi apply`. `~/.config/mise/config.toml` is deliberately not managed:
`mise use -g` and `mise upgrade` write their version pins there, and those
pins override this file, so the dotfiles' own installers use `mise install`
for any tool conf.d declares.

A floating version (`"latest"`, `"26"`) resolves to the newest release at
least seven days old. An exact pin installs that release whatever its age;
npm, pipx and go packages and the trust tools (age, minisign, uv) are exact
pins for that reason. First-party `github:sebastienrousseau/*` tools opt out
of the gate per tool.

```toml
[settings]
minimum_release_age = "7d"  # floating versions wait seven days
auto_install = false        # missing tools install only through `mise install`
activate_aggressive = true
# mise's own GitHub API calls; the token is never exported
github.credential_command = "gh auth token"

[tools]
node = "26"
python = ["3.12", "3.14", "3.15"]
go = "latest"
"aqua:FiloSottile/age" = "1.4.0"
"github:sebastienrousseau/corralctl" = { version = "0.0.54", minimum_release_age = "0s" }
# ... more tools

[env]
MISE_EXPERIMENTAL = "1"
DOT_BUILD_ROOT = "{{ xdg_cache_home }}/dot/builds"
GOCACHE = "{{ env.DOT_BUILD_ROOT }}/go-cache"
PIP_CACHE_DIR = "{{ env.DOT_BUILD_ROOT }}/pip-cache"
UV_CACHE_DIR = "{{ env.DOT_BUILD_ROOT }}/uv-cache"
ZIG_LOCAL_CACHE_DIR = "{{ env.DOT_BUILD_ROOT }}/zig-cache"
ZIG_GLOBAL_CACHE_DIR = "{{ env.DOT_BUILD_ROOT }}/zig-global-cache"
```

`[env]` never holds a GitHub token: every process mise launches inherits
it, including untrusted build and test commands.

## `~/.cargo/config.toml` (Managed)

```toml
[build]
jobs = -1
incremental = true
# target-dir is deliberately not set: one shared target directory makes
# concurrent builds across projects wait on Cargo's lock
rustc-wrapper = "sccache"   # only when sccache is installed
```

## `~/.config/git/allowed_signers`

Template: `defaults/dot_config/git/allowed_signers.tmpl`

Lists SSH public keys git trusts for signed commits, one per line (`principal keytype key`):

```
jane.doe@example.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI...
```

## `dot_config/dotfiles/mcp-policy.json` and `mcp-registry.json`

MCP policy and registry, both under `defaults/dot_config/dotfiles/`. See [MCP Policy reference](../../security/MCP_POLICY.md). Excerpts:

```json
{
  "policyVersion": "2026.03",
  "defaultProfile": "strict-local",
  "profiles": {
    "strict-local": {
      "allowedLaunchers": ["npx", "node", "uvx"],
      "trustedTransports": ["stdio", "http"],
      "requireRegistryEntry": true
    },
    "enterprise-remote": {}
  }
}
```

```json
{
  "registryVersion": "2026.03",
  "servers": {
    "git": {
      "transport": "stdio",
      "launcher": "${HOME}/.local/share/dot-mcp/python/git/venv/bin/mcp-server-git",
      "package": "mcp-server-git==2026.8.18",
      "verification": "hash-pinned-package"
    }
  }
}
```

`dot mcp list` prints the registry; `dot mcp check` checks the setup against the policy.

## `dot_config/dotfiles/agent-card.json`

Agent Card (A2A). An excerpt of `defaults/dot_config/dotfiles/agent-card.json` as shipped:

```json
{
  "specVersion": "0.3",
  "name": "dotfiles-agent",
  "defaultProfile": "ask",
  "protocols": ["mcp", "a2a"],
  "profiles": ["ask", "plan", "apply", "audit"]
}
```

The card's `version` field follows the release (version-sync updates it), and its `entrypoints` name the ADR-020 commands: `dot agent card show --json` prints the card and `dot agent card check --strict --json` checks it.

## Log Files

| Path | Content | Rotation |
|:---|:---|:---|
| `~/.local/state/dot/<domain>/log.jsonl` | The domain's log.v1 events (`schemas/cli/log.v1.schema.json`): every `dot` command's log lines, metrics (`dot doctor metric list`), agent sessions (`dot agent log show`, in `agent`) and fleet events (`dot fleet log show`, in `fleet`). Mode 0600; the value of a key that names a secret (token, secret, password, api key, credential, auth) is written as `***`, so a secret under any other key name is not caught | Records older than `DOT_LOG_RETENTION_DAYS` (30) are pruned by the maintenance job |
| `~/.local/state/dot/doctor/heal.log` | Heal attempts | Append-only |
| `~/.local/state/dot/doctor/rollback.log` | Rollback activity | Append-only |
| `~/.local/state/dot/attest/attestations/workstation-attestation.json` | Latest attestation | Overwritten each run |
| `~/.local/state/dot/config/snapshots/*.json` | `dot doctor snapshot new` snapshots | Kept until removed |
| `~/.local/share/dotfiles/backups/` | The files each apply changed, for `dot doctor rollback` (0700) | The newest 10 (`DOTFILES_MAX_BACKUPS`) |

## Cache Files

| Path | Content | Invalidation |
|:---|:---|:---|
| `~/.cache/zsh/<label>.zsh`, `~/.cache/bash/<label>.bash` | `_cached_eval` tool init output | Binary mtime |
| `~/.cache/dotfiles/themes/*.toml` | Per-wallpaper theme cache | Wallpaper mtime |
| `~/.cache/dotfiles/manual/*` | Downloaded manual files | Older than 7 days |
| `~/.cache/dotfiles/registry/index-v2-*.json` | `dot cli` registry index | 6 hours |

## Ignored Files

Untracked files in the source directory (e.g. editor swap files) are ignored via `defaults/.chezmoiignore.tmpl`, for example:

```
.DS_Store
**/.DS_Store
*.swp
**/*.swp
_build
_build/**
```

## See Also

- [Environment Reference](03-environment.md)
- [Template Variables](04-templates.md)
- [Feature Flags](05-feature-flags.md)
- [First Install Tutorial](../02-tutorials/01-first-install.md)
{% endraw %}
