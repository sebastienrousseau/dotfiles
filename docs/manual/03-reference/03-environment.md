---
render_with_liquid: false
---

# Reference: Environment Variables

The variables that change what dotfiles does, and what each one does.

Set a variable for one command by writing it in front:

```sh
DOTFILES_DEBUG=1 zsh -i -c exit
```

A value you set wins over the default.

## Settings

A default of `0` means off, and `1` means on.

<!-- BEGIN GENERATED: tools/docs/gen_settings.py -->
<!-- Do not edit: change docs/settings.toml or the code, then run `make generate`. -->

### Answers and output

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_YES` | `0` | `1` answers yes to the questions of `dot system update` and `dot ai install`, as `--yes` does. Without it and without a terminal, they install nothing extra. | `dot`, `dot system` |
| `DOTFILES_NONINTERACTIVE` | `0` | `1` never asks a question. The installer takes the safe answer. A `dot` command that has to ask before it changes something changes nothing, unless `--yes` or `--force` is given; `dot doctor fix` goes ahead. | `dot` and others |
| `DOTFILES_SILENT` | `0` | `1` makes `install.sh` print errors only, as `install.sh --silent` does. | installer |
| `DOT_QUIET` | `0` | `1` leaves out the banner, spinners and progress notes, as `--quiet` does. | `dot` |
| `DOTFILES_NO_TUI` | `0` | `1` prints plain tables instead of boxes and opens no screen or list, as `--plain` does. | `dot`, `dot ai`, `dot tool` |
| `DOTFILES_NO_MOTION` | `0` | `1` stops spinners and other moving parts, as `--no-motion` does. | `dot`, `dot-ai` |
| `DOTFILES_ACCESSIBILITY` | `0` | `1` prints plain ASCII: no symbols, boxes or menus. | `dot`, `dot-ai-proxy` |
| `DOTFILES_SHOW_LOGO` | `1` | `0` leaves out the `dot` logo above a command's output. | `dot` |
| `DOTFILES_ALIAS_WRAPPER` | the `features.alias_wrapper` key | `1` makes zsh print the list of `alias` as a table, `0` as zsh does. | shells |
| `DOTFILES_TABLE_BORDER_FG` | `240` | Colour number (0 to 255) of the lines of a table. | `dot` |
| `DOTFILES_TABLE_HEADER_FG` | `212` | Colour number (0 to 255) of the headings of a table. | `dot` |
| `DOT_UI_ACCENT` | built in | Accent colour of the `dot-ui` screens, as `#rrggbb`. | `dot-ui` |
| `DOT_UI_BG` | the terminal's | Background colour of the `dot-ui` screens, as `#rrggbb`. | `dot-ui` |
| `DOT_UI_BEONUX` | found | With `1`, the `dot-ui` screens have the colours of a Beonux where no theme is applied. `dot` sets it on a Beonux. | `dot-ui` |
| `DOT_UI_BORDER` | built in | Border colour of the `dot-ui` screens, as `#rrggbb`. | `dot-ui` |
| `DOT_UI_ERROR` | built in | Error colour of the `dot-ui` screens, as `#rrggbb`. | `dot-ui` |
| `DOT_UI_INFO` | built in | Information colour of the `dot-ui` screens, as `#rrggbb`. | `dot-ui` |
| `DOT_UI_SUCCESS` | built in | Success colour of the `dot-ui` screens, as `#rrggbb`. | `dot-ui` |
| `DOT_UI_WARNING` | built in | Warning colour of the `dot-ui` screens, as `#rrggbb`. | `dot-ui` |
| `DOT_OPENER` | the system's | Command that opens a file or a web page, for example `open -a Firefox`. | `dot`, `open` |
| `DOTFILES_MANUAL_URL` | `https://sebastienrousseau.github.io/dotfiles/manual` | Address of the manual that `dot help --manual` opens. | `dot` |

### Logs, locks and history

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOT_LOG_LEVEL` | `info` | The lowest level written to the logs in `$XDG_STATE_HOME/dot/<domain>/log.jsonl`: `debug`, `info`, `warn` or `error`. `dot -v` writes `debug` when this is not set. | `dot` |
| `DOT_LOG_RETENTION_DAYS` | `30` | Days those logs are kept. Older records go once a day, at the end of `dot config apply` or `dot sync`. | `dot` |
| `DOT_AUDIT_RETENTION_DAYS` | `90` | Days the AI gateway's usage log, the security logs, the drift history and agent checkpoints are kept ([PRIVACY.md](../../../PRIVACY.md)). | `dot system` |
| `DOT_LOCK_WAIT` | `0` | Seconds a command that changes something waits for another `dot` command of the same domain, before it stops with exit code 75. | `dot` |
| `DOTFILES_JSON_LOG` | `0` | `1` writes the messages of the provisioning scripts as JSON, one object per line. | `dot`, installer |
| `DOTFILES_HISTORY_DB` | `:memory:` | Where `dot shell history list` puts its database. By default it is kept in memory and gone when the command ends; a path keeps a copy of your shell history there. | `dot shell`, installer |

### Install and apply

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_DIR` | `~/.dotfiles` | Where the dotfiles checkout is. The shells set it to the real place when you have not. | `dot` and others |
| `DOTFILES_DEV_DIR` | none | Checkout in which `dot ai update` writes new pins, when chezmoi's source is not a Git checkout. Without it, no pin is written then. | `dot ai` |
| `DOTFILES_PROFILE` | `laptop` | Profile of this session. The shells take it from the `profile` key when you have not set it. | `dot system`, shells |
| `DOTFILES_MINIMAL` | `0` | `1` installs the minimal profile, as `install.sh --minimal` does. | installer |
| `DOTFILES_PROVISION` | `0` | `1` also installs the tools, as `install.sh --provision` does. | installer |
| `DOTFILES_READY_SECONDS` | `150` | Seconds `install.sh --provision` waits before it leaves the rest to the background. | installer |
| `DOTFILES_CONTAINER` | `0` | Set by a container image: `1` skips the Go and Rust tools. `0` tells `install.sh` that a container is an ordinary machine. | installer |
| `DOTFILES_GO_IN_CONTAINER` | `0` | `1` installs the Go tools even with `DOTFILES_CONTAINER=1`. | installer |
| `DOTFILES_RUST_IN_CONTAINER` | `0` | `1` installs the Rust tools even with `DOTFILES_CONTAINER=1`. | installer |
| `DOTFILES_RUST_CROSS` | `0` | `1` also installs `cross` and `cargo-zigbuild`. | installer |
| `DOTFILES_RUST_SCCACHE` | `0` | `1` also installs `sccache`. | installer |
| `DOTFILES_SET_ZSH` | `0` | `1` makes zsh your login shell during provisioning. It may ask for your password. | installer |
| `DOTFILES_SET_FISH` | `0` | `1` makes fish your login shell during provisioning. It may ask for your password. | installer |
| `DOT_MISE_FIRST_TRY_SECONDS` | `150` | Seconds the first `mise install` of the provisioning may take before it is started again. | installer |
| `DOTFILES_NO_DOT_UI` | `0` | `1` does not install the `dot-ui` program. `dot` then prints plain text. | installer |
| `DOT_BUILD_FROM_SOURCE` | `0` | `1` compiles `dot`'s helper programs during an apply, instead of installing the signed ones of the release. | installer, shells |
| `DOTFILES_INSECURE` | `0` | `1` takes an update, and the helper programs of a release, without [checking who signed them](../../security/UPDATE_VERIFICATION.md). It prints a warning. There is no option for it. | `dot`, installer |
| `DOTFILES_INTERACTIVE_APPLY` | `0` | `1` lets chezmoi ask before it overwrites a file you changed. Without it, `dot config apply` writes the version from the source. | `dot config` |
| `DOTFILES_BACKUP_ON_APPLY` | `1` | `0` applies without saving your files first, so there is no way back with `dot doctor rollback`. | `dot`, `dot config` |
| `DOTFILES_MAX_BACKUPS` | `10` | How many saved states `dot doctor rollback` keeps. | `dot`, `dot doctor` |
| `DOTFILES_SNAPSHOT_ON_APPLY` | `1` | `0` does not record the baseline snapshot on the first apply. | `dot config` |
| `DOTFILES_EXTERNALS` | `1` | `0` applies without the files that chezmoi downloads (`defaults/.chezmoiexternal.toml.tmpl`), for when one of them cannot be fetched. Files downloaded before stay. | shells |
| `DOTFILES_CHEZMOI_STATUS` | `1` | `0` leaves out the status at the end of an apply. | `dot config` |
| `DOTFILES_CHEZMOI_VERBOSE` | `0` | `1` passes `--verbose` to chezmoi. | `dot config` |
| `DOTFILES_CHEZMOI_KEEP_GOING` | `0` | `1` lets chezmoi continue after a file that fails. | `dot config` |
| `DOTFILES_CHEZMOI_APPLY_FLAGS` | unset | More options for chezmoi's apply, separated by spaces. | `dot config` |
| `DOTFILES_CHEZMOI_UPDATE_FLAGS` | unset | More options for chezmoi's update, separated by spaces. | `dot config` |
| `DOTFILES_CHEZMOI_DIFF_EXCLUDES` | scripts | Kinds of entries `dot config diff` leaves out, separated by commas. | `dot config` |
| `DOTFILES_ASYNC_UPDATE` | `0` | `1` updates in the background, as `dot sync --async` does. | `dot config` |
| `DOTFILES_POST_APPLY_REPAIR` | `1` | `0` skips the checks after an apply. | `dot config` |
| `DOTFILES_PREWARM_ON_APPLY` | `1` | `0` does not prepare the shell caches after an apply. | `dot config` |
| `DOTFILES_PREWARM_TIMEOUT` | `30` | Seconds each tool may take while the shell caches are prepared. | `dot shell` |
| `DOTFILES_SKIP_ZCOMPILE` | `0` | `1` does not compile the zsh completions during an apply. | installer |
| `DOTFILES_ZSH_BIN` | the first `zsh` on `PATH` | The zsh that the checks after an apply run. | `dot config` |
| `DOTFILES_ZWC_CACHE_DIRS` | `~/.config/shell ~/.config/zsh` | Folders, separated by spaces, in which an apply removes stale compiled zsh files. | `dot config` |
| `DOTFILES_ICLOUD_SYMLINKS` | `1` | macOS: `0` does not link folders of your home to iCloud Drive. | installer |
| `DOTFILES_ICLOUD_DRY_RUN` | `0` | macOS: `1` writes down what the iCloud step would do, and does nothing. | installer |
| `DOTFILES_BUNDLE_NIX` | `0` | `1` adds the Nix store to the offline bundle. It can be very large. | `dot config` |

### Updates and tools

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_APP_STORES` | `1` | `0` skips the App Store, Flatpak and Snap during `dot system update`. Use it when a store's command is installed but does not work. | `dot system` |
| `DOTFILES_FONTS` | `0` | `1` also updates the Nerd Fonts during `dot system update`. | `dot system` |
| `DOTFILES_PACKAGES_TIMEOUT` | `10` | Seconds each query of `dot tool list --packages` may take before it is reported as `timed out`. | `dot tool` |
| `DOTFILES_HEAL_MISE_INSTALL` | `0` | `1` makes `dot doctor fix` run `mise install` even when no tool is missing. | `dot doctor` |
| `DOT_BUILD_ROOT` | `~/.cache/dot/builds` | Folder of the shared build caches of Go, pip, uv and Zig. | `dot`, shells |
| `DOT_BUILD_CACHE_WARN_GB` | `10` | Size in GiB from which `dot` warns that the build caches are large. | `dot` |
| `DOTFILES_REGISTRY_URL` | the configured one | Address of the module registry, for one command. | `dot cli` |
| `DOTFILES_REGISTRY_PUBKEY` | `security/registry.pub` | File with the public key that must have signed the registry. | `dot cli` |
| `DOTFILES_REGISTRY_UNSIGNED` | `0` | `1` accepts an unsigned registry, only from a `file://` address. For testing your own. | `dot cli` |
| `DOT_ALLOW_PATH_PLUGINS` | `0` | `1` lets a word that `dot` does not know run `~/.config/dotfiles/commands/<word>.sh`, or `dot-<word>` on `PATH`. Deprecated: a module installed with `dot cli install` can [add a command](../../operations/REGISTRY.md#adding-a-command) with its signature checked. | `dot` |
| `DOTFILES_CMATRIX_COLOR` | `green` | Colour of the `cmatrix` function. | shells |
| `DOTFILES_CMATRIX_ASYNC` | `0` | `1` lets the columns of `cmatrix` scroll at different speeds. | shells |
| `DOTFILES_CMATRIX_RAINBOW` | `0` | `1` runs `cmatrix` in all colours. | shells |
| `DOTFILES_FIGLET_FONT` | `slant` | Font of the `banner` function. | shells |

### Shell start

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_STARTUP_MODE` | `full` | `fast` skips the slow parts of zsh's start. `ultra` starts with a plain prompt and nothing else. | shells |
| `DOTFILES_FAST` | `0` | `1` is the `fast` mode above. | shells |
| `DOTFILES_ULTRA_FAST` | `0` | `1` is the `ultra` mode above. | shells |
| `DOTFILES_ULTRA_FAST_PROMPT` | `1` | `0` leaves the prompt as it is in the `ultra` mode. | shells |
| `DOTFILES_DEBUG` | `0` | `1` prints how long each part of zsh's start takes. | shells |
| `DOTFILES_TRACE` | `0` | `1` writes every command of zsh's start to `$XDG_STATE_HOME/dot/shell/debug.log`. | shells |
| `DOTFILES_ENABLE_COMPINIT` | `1` on a laptop or desktop | `0` starts zsh without its completion system. | shells |
| `DOTFILES_DEFER_COMPINIT` | `1` | `0` loads the completion system at the start. | shells |
| `DOTFILES_DEFER_CARAPACE` | `1` | `0` loads the carapace completions at the start. | shells |
| `DOTFILES_DEFER_COLORS` | `1` | With `DOTFILES_ENABLE_COLORS=1`: `0` loads the colours at the start. | shells |
| `DOTFILES_DEFER_TOOLS` | `1` | `0` loads the shell tools at the start. | shells |
| `DOTFILES_DEFER_ZINIT` | `1` | `0` loads zinit at the start. | shells |
| `DOTFILES_DEFER_ZINIT_MODE` | `preexec` | `preexec` loads zinit at your first command. Any other value loads it at the first prompt. | shells |
| `DOTFILES_ENABLE_COLORS` | `0` | `1` loads zsh's `colors` function. | shells |
| `DOTFILES_LAYERS_LOAD` | `ondemand` | `background` loads the aliases and functions a second after the first prompt. `ondemand` loads them when you first use one. | shells |
| `DOTFILES_LAYERS_PREWARM` | `system,text,api` | Function groups that `background` loads, separated by commas. | shells |
| `DOTFILES_PROMPT_ASYNC` | `1` | `0` draws the whole prompt at once. The prompt can then wait for a large Git repository. | shells |
| `DOTFILES_ARTIFACT_MODE` | `0` | `1` shows a prompt with nothing but an arrow. | shells |
| `DOTFILES_AUTO_LS` | `1` | `0` does not list a folder when you enter it. | shells |
| `DOTFILES_BELL_SOUND` | `1` | `0` turns the terminal's bell off. | shells |
| `DOTFILES_BELL_VISUAL` | `1` | `0` turns the visual bell off. | shells |
| `DOTFILES_LOGIN_FORTUNE` | `1` | `0` shows no fortune in a login shell. | shells |
| `DOTFILES_STANDARDS_CHECK` | `1` | `0` does not compare the shared standards in the background. The check runs only where `standards-sync` is installed. | shells |
| `DOTFILES_USE_FLAKE` | `0` | `1` runs direnv when you change folder, for projects with `use flake`. | shells |

### Aliases and safety

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_ALIAS_PROFILE` | `standard` | At an apply, `minimal` installs only the main alias groups. | `dot shell`, shells |
| `DOTFILES_ALIAS_ECOSYSTEMS` | `all` | At an apply, installs only the tool aliases you name: `python`, `node`, `rust`, `network`, `legacy`, separated by commas. | `dot shell`, shells |
| `DOTFILES_ALIAS_BUCKETS` | `system,svn` | Groups that `dot shell alias status --tiers` shows as on. The `aliases.buckets` keys turn them on or off. | `dot shell` |
| `DOTFILES_ALIAS_POLICY` | `standard` | `strict` makes `dot shell alias check` stricter. CI always uses it. | `dot config`, `dot shell` |
| `DOTFILES_ALIAS_STRICT_MODE` | the `strict_mode` key | `1` asks before a dangerous alias runs. | `dot config`, `dot secret`, shells |
| `DOTFILES_ALIAS_SHIMS` | `1` | `0` does not load an alias when you first use it. | shells |
| `DOTFILES_FORCE_ALIAS_SHIMS` | `0` | `1` makes the aliases work in a shell that has aliases turned off. | shells |
| `DOTFILES_ENABLE_DANGEROUS_ALIASES` | `0` | `1` adds the aliases that delete or overwrite. | `dot shell`, shells |
| `DOTFILES_ENABLE_CD_ALIAS` | `0` | `1` replaces `cd` with the version that keeps a history. | shells |
| `DOTFILES_ENABLE_SHORT_SUDO` | `0` | `1` adds `s`, which starts a root shell (`sudo -i`). | shells |
| `DOTFILES_ENABLE_SU_ALIAS` | `0` | `1` makes `su` run `sudo su`. | shells |
| `DOTFILES_ENABLE_SUDO_ALIAS` | `0` | `1` makes `sudo` start a root shell (`sudo -i`). | shells |
| `DOTFILES_LEGACY_EDITOR_ALIASES` | `0` | `1` makes `vi` and `vim` start Neovim. | shells |
| `DOTFILES_SAFE_ALIASES` | `0` | `1` adds aliases that ask before they delete, such as `zap`. | shells |
| `DOT_SECURITY_MODE` | `standard` | `strict` adds the aliases that change the firewall. | `dot shell`, shells |
| `DOTFILES_FORCE_DESTRUCTIVE` | `0` | `1` lets a dangerous alias run in a script, where nobody can answer. Only with `DOTFILES_ALIAS_STRICT_MODE=1`. | shells |
| `DOTFILES_DESTRUCTIVE_LOG` | `~/.dotfiles_destruction.log` | File in which the confirmed ones are written down. | shells |

### Security and system settings

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_DOH` | `0` | Must be `1` before `dot security dns apply` turns encrypted DNS on. | `dot security` |
| `DOTFILES_FIREWALL` | `0` | Must be `1` before `dot security firewall apply` turns the firewall on. | `dot security` |
| `DOTFILES_LOCK` | `0` | Must be `1` before `dot security lock apply` changes the lock screen. | `dot security` |
| `DOTFILES_TELEMETRY` | `0` | Must be `1` before `dot security telemetry apply` turns the system's telemetry off. | `dot security` |
| `DOTFILES_USB_SAFETY` | `0` | Must be `1` before `dot security usb apply` turns automatic mounting off. | `dot security` |
| `DOTFILES_TUNING` | `0` | Must be `1` before `dot system settings apply` changes system settings. | `dot system` |
| `DOTFILES_BACKUP_DIR` | `~/.backups` | Folder in which `dot doctor backup` writes. | `dot doctor` |
| `DOTFILES_BACKUP_SRC` | `~` | Folder that `dot doctor backup` saves. | `dot doctor` |
| `DOTFILES_DRIFT_SHOW_DIFF` | `0` | `1` makes `dot doctor drift show` print the differences too, as `--diff` does. | `dot doctor` |
| `DOTFILES_POLICY_STRICT` | `0` | `1` makes `dot security policy show` fail when a tool it needs is missing. | `dot security` |
| `DOT_FLEET_HOSTS` | `~/.config/dotfiles/fleet.toml` | The list of machines for `dot fleet`. | `dot`, `dot fleet` |
| `DOT_FLEET_ID` | `default` | Name of the fleet in an attestation. | `dot attest` |
| `DOT_FLEET_STORE` | unset | Folder in which `dot attest` also puts this machine's attestation. | `dot attest` |
| `DOT_FLEET_CHECK_TIMEOUT` | `300` | Seconds that `dot fleet posture` gives each of its checks. One that takes longer is unknown. | `dot fleet` |
| `DOT_FLEET_CONNECT_TIMEOUT` | `10` | Seconds to wait for a machine to answer. The AI view of the fleet uses 5. | `dot`, `dot ai` |
| `DOT_SYS_WASM` | the built module | WebAssembly module that checks an attestation. | `dot attest` |

### Secrets

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOT_SECRET_PROVIDER` | `auto` | Where secrets are kept: `macos-keychain`, `pass`, `plain-enc` or `none`. `auto` takes the first one that works here. | `dot secret` |
| `DOT_SECRET_AUTO_LOAD` | `0` | `1` loads the secrets named below into every new shell. | `dot secret`, shells |
| `DOT_SECRET_BUCKET_NAMES` | unset | Names of the groups of secrets to load, separated by commas. | shells |
| `DOT_SECRET_STRICT_MODE` | `0` | `1` also looks in a commit for the values of your stored secrets. | `dot secret` |
| `DOT_SECRET_HOME` | `~/.config/dotfiles/secrets` | Folder of the `plain-enc` store. | `dot secret` |
| `DOT_SECRET_STORE_DIR` | `store` in that folder | Folder of the encrypted files. | `dot secret` |
| `DOT_SECRET_INDEX_FILE` | `index.txt` in that folder | List of the names of your secrets. It holds no values. | `dot secret` |
| `DOT_SECRET_AGE_KEY` | chezmoi's age key | The age key that opens the encrypted files. | `dot secret` |
| `DOT_SECRET_SERVICE_PREFIX` | `dotfiles.secret` | Start of the names in the macOS keychain. | `dot secret` |

### AI tools

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_AI` | `1` | `0` turns the AI helpers of the shells off, and does not install `dot-ai`. | `dot` and others |
| `DOT_AI_STATUS_TTL` | `300` | Seconds `dot ai list` remembers which tools are installed. | `dot ai` |
| `DOT_AI_PROBE_JOBS` | one per processor | How many tools `dot ai list` looks at together. | `dot ai` |
| `DOT_AI_PROBE_SECONDS` | `8` | Seconds that `dot ai list` waits for a tool to say its version. | `dot ai` |
| `DOTFILES_OLLAMA_MODEL` | `qwen3.5:4b` | Model that `dot ai run ollama` starts. | `dot ai` |
| `DOT_AI_TMUX` | `1` | `0` opens the screen of `dot ai` without tmux: its agents then end with the window. | `dot-ai` |
| `DOT_AI_RAW` | unset | Any value leaves out the banner of the `dot ai` commands. | `dot ai`, `dot-ai` |
| `DOT_AI_POLICY` | `~/.config/dotfiles/ai-policy.toml` | Policy file that says what agents may do. | `dot agent`, `dot ai`, `dot cli`, `dot fleet`, `dot-ai-serve`, `dot-policy` |
| `DOT_AGENT_PROFILE` | the mode you set last | Mode of an agent. It wins over what `dot agent mode set` kept. | `dot-policy` |
| `DOT_AGENT_SANDBOX` | on | `off` runs agents outside the sandbox. Any other value keeps it on. | `dot` |
| `DOT_AGENT_NO_TMUX` | `0` | `1` starts an agent in this terminal, not in tmux. | `dot-agent-session`, `dot-ai` |
| `DOT_AGENT_FORCE_TTY` | `0` | `1` uses tmux even when the output is not a terminal. | `dot-agent-session` |
| `DOT_AGENT_CONTINUUM_WAIT` | `1.3` | Seconds to wait for tmux-continuum to restore its sessions. `0` does not wait. | `dot-agent-session` |
| `DOT_AGENT_CHECKPOINT_ID` | the time and a number | Name of the next agent checkpoint. | `dot` |
| `DOT_HOOK_OSC7501` | `1` inside herdr | `1` tells the terminal what an agent is doing. `0` does not. | `dot cli` |
| `DOT_RUNTIME` | the first one found | Where `dot ai start` runs agents: `hc` (herdr-core) or `tmux`. | `dot` |
| `DOT_RT_READY` | `30` | Seconds `dot ai start` waits for an agent to be ready. | `dot ai` |
| `DOT_RT_POLL` | `1` | Seconds between two looks at an agent. | `dot` |

### AI gateway

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOT_AI_HOST` | `127.0.0.1` | Address the gateway listens on. An address that other machines can reach needs `DOT_AI_API_KEY`. | `dot ai`, `dot-ai-proxy`, `dot-ai-serve` |
| `DOT_AI_PORT` | `3456` | Port the gateway listens on. | `dot ai`, `dot-ai-proxy`, `dot-ai-serve` |
| `DOT_AI_API_KEY` | a new one, kept private | Key that every client must send. | `dot ai`, `dot-ai-proxy`, `dot-ai-serve` |
| `DOT_AI_ALLOWED_HOSTS` | unset | More host names a client may use, separated by commas. | `dot-ai-serve` |
| `DOT_AI_DEFAULT_MODEL` | `sonnet` | Model for a request that names none. | `dot-ai-proxy`, `dot-ai-serve` |
| `DOT_AI_MODEL_MAP` | unset | More model names, as JSON: `{"fast": "haiku"}`. | `dot-ai-serve` |
| `DOT_AI_PRICING` | unset | Prices in dollars per million tokens, in and out, as JSON: `{"sonnet": [2, 10]}`. | `dot-ai-serve` |
| `DOT_AI_DAILY_BUDGET` | `0` | Dollars the gateway may spend in a day. `0` sets no limit. | `dot-ai-serve` |
| `DOT_AI_TIMEOUT` | `600` | Seconds one answer may take. | `dot-ai-serve` |
| `DOT_AI_REQUEST_TIMEOUT` | `30` | Seconds a connection may be silent. | `dot-ai-serve` |
| `DOT_AI_GATEWAY_SUBSCRIPTION` | `0` | `1` uses your Claude subscription, not an API key. Read about it in [AI.md](../../AI.md) first. | `dot-ai-proxy`, `dot-ai-serve` |
| `DOT_AI_GATEWAY_SUBSCRIPTION_ACK` | `0` | `1` says that you have read the warning about it. Without it, the gateway does not start on a subscription. | `dot-ai-serve` |

### Themes and desktop

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_WALLPAPER_DIR` | `~/Pictures/Wallpapers` | Folder of the wallpapers that themes are made from. | `dot theme` |
| `DOTFILES_WALLPAPER_INTERVAL` | `300` | Seconds between two wallpapers when they rotate. | `dot theme` |
| `DOTFILES_THEME_SYSTEM` | `0` | `1` also makes themes from the wallpapers of the operating system. | `dot theme` |
| `DOTFILES_TERM_TINT` | `1` | `0` keeps terminal colours neutral, not tinted by the wallpaper. | `dot theme` |
| `DOTFILES_TERM_BG_DARK` | `#1c1c1e` | Terminal background of the dark themes. | `dot theme` |
| `DOTFILES_TERM_FG_DARK` | `#f5f5f7` | Terminal text of the dark themes. | `dot theme` |
| `DOTFILES_TERM_BG_LIGHT` | `#f2f2f7` | Terminal background of the light themes. | `dot theme` |
| `DOTFILES_TERM_FG_LIGHT` | `#1d1d1f` | Terminal text of the light themes. | `dot theme` |
| `DOT_TERMINALS_ALWAYS_DARK` | the desktop's setting | `1` keeps terminals dark when the desktop is light. | `dot theme` |
| `DOT_THEME_LOCATION` | unset | `latitude,longitude`, to find sunrise and sunset with `sunwait`. | `dot theme` |
| `DOT_THEME_SUNRISE` | unset | Time of sunrise, `HH:MM`, when the location is not known. | `dot theme` |
| `DOT_THEME_SUNSET` | unset | Time of sunset, `HH:MM`. | `dot theme` |
| `DOT_THEME_MONO_FONT` | unset | Linux: fixed-width font of the desktop, when the theme names none. | `dot theme` |
| `DOT_THEME_UI_FONT` | unset | Linux: font of menus and windows, when the theme names none. | `dot theme` |
| `DOT_THEME_DOC_FONT` | unset | Linux: font of documents, when the theme names none. | `dot theme` |
| `DOT_THEME_GNOME_SHELL` | unset | GNOME Shell theme, when the theme names none. | `dot theme` |
| `DOT_THEME_CURSOR_DARK` | `Bibata-Modern-Classic` | Linux: mouse pointer of the dark themes. | `dot theme` |
| `DOT_THEME_CURSOR_LIGHT` | `Bibata-Modern-Ice` | Linux: mouse pointer of the light themes. | `dot theme` |
| `DOT_THEME_SEQUENTIAL` | `0` | `1` reloads one program after the other when the theme changes. For finding a fault. | `dot theme` |
| `DOT_THEME_SKIP_WALLPAPER_AGENT` | `0` | macOS: `1` changes the theme faster. Other Spaces keep their old wallpaper until you log in again. | `dot theme` |
| `DOT_THEME_LOCK_TIMEOUT` | 120 | Seconds a theme change waits for another one. | `dot theme` |
| `DOT_THEME_CHEZMOI_WAIT` | `300` | Seconds a theme change waits for an update that is running. | `dot theme` |
| `DOT_THEME_TRANSACTION_RETENTION` | `20` | How many past theme changes are kept. | `dot theme` |
| `DOTFILES_CURSOR_THEME` | `Bibata-Modern-Ice` | Mouse pointer that `scripts/theme/install-cursors.sh` installs. | development |
| `DOTFILES_CURSOR_SIZE` | `24` | Its size in pixels. | development |
| `DOTFILES_ICON_THEME` | `Adwaita-Tray` | Icons that `scripts/theme/install-file-icons.sh` turns on. | development |
| `DOTFILES_LOCK_ICON` | `~/.config/dotfiles/lock/icon.png` | Picture for `scripts/theme/install-lock-icon.sh`. | development |
| `DOTFILES_BOOT_LOGO` | `~/.config/dotfiles/boot/logo.png` | Picture for `scripts/theme/install-boot-logo.sh`. | development |
| `DOTFILES_GRUB_THEME_DIR` | `~/.config/dotfiles/grub/theme` | Folder of the GRUB theme for `scripts/theme/install-grub-theme.sh`. | development |
| `DOTFILES_GRUB_THEME_NAME` | `dotfiles` | Name under which it is installed. | development |

### Speed limits

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_PERF_TARGET_MS` | `250` | Milliseconds a shell may take to start and still get full marks from `dot doctor perf show`. | `dot doctor` |
| `DOTFILES_PERF_MAX_MS` | `1000` | Milliseconds from which it gets none. | `dot doctor` |
| `DOTFILES_PERF_TARGET_ZSH_MS` | `DOTFILES_PERF_TARGET_MS` | The target for zsh. | `dot doctor` |
| `DOTFILES_PERF_TARGET_BASH_MS` | `60` | The target for bash. | `dot doctor` |
| `DOTFILES_PERF_TARGET_FISH_MS` | `200` | The target for fish. | `dot doctor` |
| `DOTFILES_PERF_TARGET_NU_MS` | `500` | The target for Nushell. | `dot doctor` |
| `DOTFILES_PERF_TARGET_PWSH_MS` | `600` | The target for PowerShell. | `dot doctor` |
| `DOTFILES_PERF_REGRESSION_PCT` | `10` | How much slower than its baseline, in percent, a shell may become without a warning. | `dot doctor` |

### For work on dotfiles itself

| Variable | Default | What it does | Read by |
|:---|:---|:---|:---|
| `DOTFILES_ALLOW_UNSKIPPED_PUSH` | `0` | `1` pushes once without the audit before a push. It is written down. | development |
| `DOTFILES_BYPASS_REASON` | `no reason given` | The reason that is written down with it. | development |
| `DOTFILES_STARTUP_THRESHOLD` | `500` | Milliseconds a shell may take in `benches/benchmark_runner.sh`. | development |
| `DOT_BENCH_RUNS` | `3` | How often `benches/dot_command_bench.sh` runs a command. `tools/ci/dot-cli-startup-bench.sh` uses 11. | development |
| `DOT_BENCH_WARMUP` | `2` | Runs before the measured ones. | development |
| `DOT_BENCH_BUDGET_MS` | `250` | Milliseconds a command may take. `0` sets no limit; `tools/ci/dot-cli-startup-bench.sh` uses 250. | development |
| `DOT_BENCH_CMD` | `version` | The `dot` command that is measured. | development |
| `DOT_BENCH_SLOWER` | `1` | How many times slower than a desktop the machine may be: `cargo bench` in `dot-ui` and `dot-ai` multiplies its limits by it. | `dot-ai`, `dot-ui` |
| `DOT_GO_COVERAGE` | none | Folder where commands that a Go test builds write which of their lines ran. `tools/ci/go-coverage.sh` sets it. | development |
| `DOT_BENCH_BASELINE` | in `~/.cache/dotfiles` | File with the times to compare with. | development |
| `DOT_HOOK_BENCH_RUNS` | `100` | How often `tools/ci/hook-bench.sh` runs the hook. | development |
| `DOT_HOOK_BENCH_BUDGET_MS` | `30` | Milliseconds the hook may take. | development |
| `DOT_CONTAINER` | docker, then podman | Program that `tools/release/build-release.sh` builds with. | development |
| `DOTFILES_RELEASE_REPO` | `sebastienrousseau/dotfiles` | Repository whose releases are used. For a fork. | development, installer |
| `DOTFILES_RELEASE_POLL` | `20` | Seconds between two looks at a run in `tools/release/publish-release.sh`. | development |
| `DOTFILES_RELEASE_TIMEOUT` | `3600` | Seconds after which it stops waiting for a run. | development |
| `DOT_MUTATION_UNSANDBOXED` | `0` | `1` runs the mutation tests outside their sandbox. | development |

### Not settings

The code also uses these names. Setting them yourself does nothing useful.

| Why | Names |
|:---|:---|
| The name up to 0.2.583 of a variable that is DOT_SECURITY_..., DOT_FLEET_... or DOT_SECRET_... now; read until 0.2.585 | `DOTFILES_SECURITY_MODE`, `DOTFILES_FLEET_HOSTS`, `DOTFILES_FLEET_ID`, `DOTFILES_FLEET_STORE`, `DOTFILES_SECRETS_PROVIDER`, `DOTFILES_SECRETS_AUTO_LOAD`, `DOTFILES_SECRETS_BUCKET_NAMES`, `DOTFILES_SECRETS_STRICT_MODE`, `DOT_SECRETS_HOME`, `DOT_SECRETS_STORE_DIR`, `DOT_SECRETS_INDEX_FILE`, `DOT_SECRETS_AGE_KEY`, `DOT_SECRETS_SERVICE_PREFIX` |
| The screen of `dot ai` gets it from the tmux that `dot ai` starts | `DOT_AI_STAYS` |
| Set by dot itself for the programs it starts | `DOTFILES_LOGO_PRINTED`, `DOTFILES_NVIM_UPGRADE`, `DOTFILES_PROVISION_BESIDE`, `DOTFILES_SOURCE_DIR`, `DOT_COMMAND`, `DOT_DOMAIN`, `DOT_GENERATION`, `DOT_HOOK_INTERACTIVE`, `DOT_LOCKED`, `DOT_LOG_DOMAIN`, `DOT_MCP_DOT_BIN`, `DOT_MCP_REPO_ROOT`, `DOT_REPO_ROOT`, `DOT_SDK`, `DOT_STAGE_ROOT`, `DOT_THEME_OPERATION_ID`, `DOT_TRACE_ID`, `DOT_UPGRADE_GLOBALS`, `DOT_UPGRADE_HOOKS`, `DOT_UPGRADE_SYSTEM`, `DOT_VERBOSE` |
| Set by the shells at their start, for you to read | `DOTFILES_OS`, `DOTFILES_THEME`, `DOTFILES_VERSION` |
| A variable inside one script or function | `DOTFILES_ALLOWED_SIGNERS`, `DOTFILES_APPLY_UMASK`, `DOTFILES_DEFAULT_EXPECT_STATUS`, `DOTFILES_DEFAULT_METHOD`, `DOTFILES_DEFAULT_TIMEOUT`, `DOTFILES_HEADERS`, `DOTFILES_HYDRATED`, `DOTFILES_INIT_DONE`, `DOTFILES_LAST_UPDATED`, `DOTFILES_LAYERS_LOADED`, `DOTFILES_LAYERS_LOAD_STATE`, `DOTFILES_SOURCE`, `DOT_AI_WATCH_LABEL`, `DOT_AI_WATCH_UNIT`, `DOT_ARGV`, `DOT_ARGV_RAW`, `DOT_BIN`, `DOT_GEN_KEPT`, `DOT_GEN_SAFETY`, `DOT_HELPER_LIB`, `DOT_HELPER_REPO`, `DOT_MISE_SOURCE_SPEC`, `DOT_MISE_SOURCE_TOOL`, `DOT_SANDBOX`, `DOT_SYSTEM_LABEL`, `DOT_SYSTEM_LOG`, `DOT_SYSTEM_UNIT`, `DOT_VERSION` |
| A stand-in for the system, so that a test needs no real one | `DOTFILES_INSTALLER_MANIFEST`, `DOTFILES_POST_APPLY_TESTING`, `DOTFILES_RELEASE_BASE_URL`, `DOTFILES_THEME_SYSTEM_ROOT`, `DOT_AI_CLAUDE_BIN`, `DOT_AI_LOG_FORCE_PYTHON`, `DOT_AI_POLICY_FLOOR`, `DOT_AI_SERVE_BIN`, `DOT_AI_BIN`, `DOT_BASH`, `DOT_CHEZMOI_CONFIG_FILE`, `DOT_CLI`, `DOT_DOCTOR_ICLOUD`, `DOT_DOCTOR_OS`, `DOT_DOCTOR_OS_RELEASE`, `DOT_DOCTOR_PROC_ROOT`, `DOT_DOCTOR_SYS_ROOT`, `DOT_ETC`, `DOT_FONTS`, `DOT_HC`, `DOT_LAUNCHCTL`, `DOT_LAUNCH_AGENTS`, `DOT_MCP_HOME`, `DOT_PACKAGING_DOC`, `DOT_POLICY_BIN`, `DOT_PROC`, `DOT_SOCKETFILTERFW`, `DOT_SYSFS`, `DOT_SYSTEMCTL`, `DOT_SYSTEMD_USER`, `DOT_SYSTEM_DOT`, `DOT_SYSTEM_OS`, `DOT_LAUNCHD_INTERVAL`, `DOT_LAUNCHD_TRIES`, `DOT_TEST_HOME`, `DOT_THEME_LOCK_ROOT`, `DOT_THEME_STATE_DIR`, `DOT_TMUX`, `DOT_UI_SNAPSHOT` |
| Set by the coverage and policy runs of CI | `DOTFILES_ALLOW_COVERAGE_WRITES`, `DOTFILES_COV_TMPDIR`, `DOTFILES_POLICY_DEPS_ONLY` |
| No longer honoured: the push hook says so and stops | `DOTFILES_SKIP_PRE_PUSH_AUDIT` |
| The name of an entry in a palette file, not of a variable | `DOT_PALETTE` |
| An error code, not a variable | `DOT_E_ARTIFACT_MISMATCH`, `DOT_E_PATH_ESCAPE` |

<!-- END GENERATED -->

These variables of other programs work too:

| Variable | Default | What it does |
|:---|:---|:---|
| `NO_COLOR` | unset | Any value turns colours off, as `--no-color` does |
| `EDITOR` | `nvim` | Editor that `dot config edit` and `sops` open |
| `PAGER` | `less` | Pager of `dot help --manual text` |

`dot` finds its source directory from its own install location, then `CHEZMOI_SOURCE_DIR`, then `~/.dotfiles`, then `~/.local/share/chezmoi`; there is no `DOTFILES_SOURCE_DIR` override for it (`install.sh` sets that variable only for its own provisioning scripts). State and cache paths follow `XDG_STATE_HOME` and `XDG_CACHE_HOME`.

## Auto-Populated

Variables the dotfiles set in your shell for tool consumption.

| Variable | Value | Source |
|:---|:---|:---|
| `XDG_CONFIG_HOME` | `~/.config` | `dot_zshenv` (zsh) |
| `XDG_CACHE_HOME` | `~/.cache` | ditto |
| `XDG_DATA_HOME` | `~/.local/share` | ditto |
| `XDG_STATE_HOME` | `~/.local/state` | ditto |
| `PATH` | managed order | `dot_config/shell/00-core-paths.sh.tmpl` |
| `DOTFILES_DIR` | the dotfiles checkout: `~/.dotfiles`, or wherever `install.sh`'s `SOURCE_DIR` put it (chezmoi's working tree) | `00-core-paths.sh.tmpl` (bash, zsh), `env.fish.tmpl` (fish); a value already set wins. The aliases, functions and scripts that run files from the checkout read it, and fall back to `~/.dotfiles` |
| `BUN_INSTALL` | `~/.bun` | `env.fish.tmpl` |
| `PIPX_HOME` | `~/.local/share/pipx` | ditto |
| `PIPX_BIN_DIR` | `~/.local/bin` | ditto |
| `DOT_BUILD_ROOT` | `~/.cache/dot/builds` (under `XDG_CACHE_HOME`) | `mise [env]`, `rc.d/35-rust-target.zsh.tmpl`, `env.fish.tmpl` |
| `GOCACHE` | `$DOT_BUILD_ROOT/go-cache` | `mise [env]` |
| `PIP_CACHE_DIR` | `$DOT_BUILD_ROOT/pip-cache` | `mise [env]` |
| `UV_CACHE_DIR` | `$DOT_BUILD_ROOT/uv-cache` | `mise [env]` |
| `ZIG_LOCAL_CACHE_DIR` | `$DOT_BUILD_ROOT/zig-cache` | `mise [env]` |
| `ZIG_GLOBAL_CACHE_DIR` | `$DOT_BUILD_ROOT/zig-global-cache` | `mise [env]` |
| `HOMEBREW_PREFIX` | `/opt/homebrew`, `/usr/local` or `/home/linuxbrew/.linuxbrew` | `dot_zprofile` (when Homebrew is installed) |
| `MANPATH` | homebrew-adjusted | ditto |
| `MISE_EXPERIMENTAL` | `1` | `~/.config/mise/conf.d/00-dotfiles.toml` |

`mise [env]` is `~/.config/mise/conf.d/00-dotfiles.toml`. The dotfiles set
no `CARGO_TARGET_DIR` (each project keeps its own `./target`) and no
`GOTMPDIR` (Go uses the system temporary directory).

No GitHub token is exported. Every process mise launches inherits its
`[env]`, so a token there would reach untrusted build and test commands.
mise authenticates its own GitHub API calls with
`github.credential_command = "gh auth token"` under `[settings]`, and
other tools call `gh` themselves.

## Read by Tools

Variables set by upstream tools and respected by `.dotfiles`.

| Variable | Used for |
|:---|:---|
| `SHELL` | Detect default shell |
| `TERM` | Terminal capabilities (e.g. `xterm-256color`) |
| `COLORTERM` | True-color detection (`truecolor`) |
| `LANG` / `LC_ALL` | Locale (must be UTF-8) |
| `HOME` | User home directory |
| `USER` | Username |
| `SSH_AUTH_SOCK` | ssh-agent socket |
| `GPG_TTY` | GPG pinentry TTY |

## CI-Specific

Variables relevant in GitHub Actions.

| Variable | Purpose |
|:---|:---|
| `CI` | Set to `true` in CI; disables prompts, and questions that would install software are answered no |
| `GITHUB_ACTIONS` | GHA-specific; enables step summary output |
| `CHEZMOI_VERSION` | Pinned chezmoi version for CI |
| `COVERAGE_THRESHOLD` | Module-mapping threshold for `tests/framework/coverage_analyzer.sh` (default 100; not line coverage) |

## Secret-Related

| Variable | Purpose |
|:---|:---|
| `SOPS_AGE_KEY_FILE` | Override the `~/.config/sops/age/keys.txt` path sops reads |
| `SOPS_AGE_RECIPIENTS` | Override recipients for new encryption |
| `CHEZMOI_AGE_IDENTITY` | Age identity written into `chezmoi.toml` by a non-interactive `chezmoi init` (default `~/.config/chezmoi/key.txt`) |
| `CHEZMOI_AGE_RECIPIENT` | Age recipient for a non-interactive `chezmoi init` |

> Warning: never set these to values stored in plaintext config. Use a password manager or ephemeral injection.

## Startup Order

Shell-loaded variables follow this precedence (later wins):

1. System defaults (`/etc/environment`, `/etc/profile`)
2. Homebrew shellenv (macOS)
3. `~/.zshenv` (earliest user-level file; sets XDG + PATH bootstrap)
4. `~/.zprofile` or `~/.config/fish/conf.d/*.fish`
5. `~/.zshrc` or `~/.config/fish/config.fish`
6. `mise activate` — injects tool-specific env
7. Per-project `.envrc` via direnv (opt-in)

To debug: `DOTFILES_DEBUG=1 zsh -i -c exit` prints timing for each stage.

## Unsetting

To clean up environment pollution:

```sh
# Show current dotfiles-set vars
env | grep -E '^(DOTFILES_|XDG_|DOT_)'

# Unset one
unset DOTFILES_DEBUG

# Reset to defaults (restart shell)
exec $SHELL -l
```

## See Also

- [Configuration Files](02-config-files.md)
- [Feature Flags](05-feature-flags.md)
- [First Install](../02-tutorials/01-first-install.md)
