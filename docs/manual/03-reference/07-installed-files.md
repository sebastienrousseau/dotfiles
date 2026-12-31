---
render_with_liquid: false
---

# Reference: Installed Files

What dotfiles puts in your home folder.

To see the exact list for this machine, run:

```sh
chezmoi managed
```

You see one path on each line. The list is shorter than the table below, because some files are only for Linux, only for macOS, or only for a [feature you turned on](05-feature-flags.md).

Dotfiles saves a file before it replaces it. If a file you need was replaced, run `dot doctor rollback` to get it back.

## Files

<!-- BEGIN GENERATED: tools/docs/gen_settings.py -->
<!-- Do not edit: change docs/settings.toml or the code, then run `make generate`. -->

| In your home folder | What it is |
|:---|:---|
| `~/.bashrc` | Start of an interactive bash. |
| `~/.cargo/config.toml` | Settings of Cargo, Rust's build tool. |
| `~/.claude/CLAUDE.md` | Instructions for Claude Code. Only with `features.maintainer`. |
| `~/.claude/skills/` | Skills for Claude Code: `dotfiles-bootstrap` and `vibe`. |
| `~/.codex/AGENTS.md` | Instructions for Codex. Only with `features.maintainer`. |
| `~/.codex/themes/` | Theme for Codex. |
| `~/.config/ai/` | Prompt patterns of `dot ai ask` and the identity that goes with them. |
| `~/.config/aider/` | Settings of aider. |
| `~/.config/alacritty/` | Settings of the Alacritty terminal. |
| `~/.config/ansible/` | Settings of Ansible. It reads them only when `ANSIBLE_CONFIG` names `~/.config/ansible/ansible.cfg`. |
| `~/.config/atuin/` | Settings of Atuin, the shell history. |
| `~/.config/bash/` | What bash loads beside `.bashrc`: AI tools start in a named tmux session. |
| `~/.config/bat/` | Settings of bat, which shows files in colour. |
| `~/.config/brave-flags.conf` | Linux: options of the Brave browser. |
| `~/.config/btop/` | Settings and theme of btop, the system monitor. |
| `~/.config/bun/` | Settings of Bun. |
| `~/.config/claude/` | List of the MCP servers for Claude. |
| `~/.config/containers/` | Settings of Podman. |
| `~/.config/curl/` | Settings of curl. |
| `~/.config/dlv/` | Settings of Delve, the Go debugger. |
| `~/.config/dms/` | Linux desktop: settings of Dank Material Shell, with `features.dms`. |
| `~/.config/docker/` | Settings of Docker. |
| `~/.config/dotfiles/` | Data of `dot`: agent modes, MCP policy and registry, models, prompts, colours and versions. |
| `~/.config/draft/` | Settings of `draft`, only when you gave it a site or a style. |
| `~/.config/duf/` | Settings of duf, which shows free disk space. |
| `~/.config/duti/` | macOS: which app opens which kind of file. |
| `~/.config/emoji/` | List for the emoji picker. |
| `~/.config/environment.d/` | Linux desktop: variables of the login session. |
| `~/.config/fastfetch/` | Settings of fastfetch, which shows facts about the machine. |
| `~/.config/firefox/` | Privacy and speed settings for Firefox. You link the file into your profile yourself. |
| `~/.config/fish/` | Everything of the fish shell: start, functions and completions. |
| `~/.config/flatpak/` | List of Flatpak apps. |
| `~/.config/fontconfig/` | Linux: how fonts are drawn and replaced. |
| `~/.config/foot/` | Linux: settings of the foot terminal, with `features.foot`. |
| `~/.config/fuzzel/` | Linux: settings of the Fuzzel launcher, with `features.fuzzel`. |
| `~/.config/fzf/` | Key bindings and options of fzf, the fuzzy finder. |
| `~/.config/gem/` | Settings of RubyGems. |
| `~/.config/gh/` | Settings of the GitHub CLI. It holds no token. |
| `~/.config/ghostty/` | Settings of the Ghostty terminal. |
| `~/.config/git/` | Settings, hooks and trusted signers of Git. |
| `~/.config/gnupg/` | Settings of GnuPG. |
| `~/.config/go/` | Settings of gopls and golangci-lint. |
| `~/.config/goose/` | Settings of Goose, an AI agent. |
| `~/.config/gtk-3.0/` | Colours and settings of GTK 3 apps. |
| `~/.config/gtk-4.0/` | Colours and settings of GTK 4 apps. |
| `~/.config/herdr-core/` | Agent templates for herdr-core. |
| `~/.config/htop/` | Settings of htop, the process viewer. |
| `~/.config/inputrc` | Turns the bell of such programs off. |
| `~/.config/ipython/` | Settings of IPython. |
| `~/.config/just/` | Recipes of `just` for common development tasks. |
| `~/.config/k9s/` | Settings and theme of k9s, for Kubernetes. |
| `~/.config/kanshi/` | Linux: screen layouts, with `features.kanshi`. |
| `~/.config/karabiner/` | macOS: key changes of Karabiner-Elements. |
| `~/.config/kitty/` | Settings of the kitty terminal. |
| `~/.config/lazydocker/` | Settings of lazydocker. |
| `~/.config/lazygit/` | Settings of lazygit. |
| `~/.config/mako/` | Linux desktop: settings of Mako, which shows notifications. |
| `~/.config/mas/` | macOS: list of App Store apps. |
| `~/.config/matugen/` | Linux desktop: colour templates, with `features.dms`. |
| `~/.config/micro/` | Settings of the micro editor. |
| `~/.config/mimeapps.list` | Linux: which app opens which kind of file. |
| `~/.config/minikube/` | Settings of minikube. |
| `~/.config/mise/` | Tools that mise installs, and their versions. |
| `~/.config/mongosh/` | Settings of the MongoDB shell. |
| `~/.config/mpv/` | Settings and keys of the mpv player. |
| `~/.config/mycli/` | Settings of mycli, a MySQL client. |
| `~/.config/nano/` | Settings of nano. |
| `~/.config/ncdu/` | Settings of ncdu, which shows what fills a disk. |
| `~/.config/niri/` | Linux: settings of the Niri window manager, with `features.niri`. |
| `~/.config/nushell/` | Everything of Nushell: start, aliases and functions. |
| `~/.config/nvim/` | The Neovim configuration. |
| `~/.config/ollama/` | A local coding model, and the scripts that switch it on and measure it. |
| `~/.config/paru/` | Arch Linux: settings of paru. |
| `~/.config/pip/` | Settings of pip. |
| `~/.config/powershell/` | The PowerShell profile. |
| `~/.config/pueue/` | Settings of Pueue, a queue for long commands. |
| `~/.config/pypoetry/` | Settings of Poetry. |
| `~/.config/pyrightconfig.json` | Settings of Pyright, the Python type checker. |
| `~/.config/raycast/` | macOS: notes on the Raycast settings. |
| `~/.config/redis/` | Settings of the Redis client. |
| `~/.config/shell/` | What bash and zsh share: paths, safety, functions, aliases and the Homebrew lists. |
| `~/.config/sops/` | Rules for SOPS, which encrypts files. |
| `~/.config/starship.toml` | The prompt. |
| `~/.config/swaylock/` | Linux: settings of the lock screen. |
| `~/.config/systemd/` | Linux desktop: user services and timers. |
| `~/.config/task/` | Tasks of Task for common development tasks. |
| `~/.config/tflint/` | Settings of TFLint, for Terraform. |
| `~/.config/tmux/` | Settings of tmux. |
| `~/.config/user-dirs.dirs` | Linux: names of the folders in your home. |
| `~/.config/vscode/` | Settings and extensions of VS Code. |
| `~/.config/waybar/` | Linux: settings of the Waybar bar. |
| `~/.config/wezterm/` | Settings of the WezTerm terminal. |
| `~/.config/wget/` | Settings of wget. |
| `~/.config/xdg-desktop-portal/` | Linux: which program shows file and screen dialogs in Niri. |
| `~/.config/yarn/` | Settings of Yarn. |
| `~/.config/yazi/` | Settings, keys and theme of Yazi, the file manager. |
| `~/.config/zathura/` | Settings of the Zathura document viewer. |
| `~/.config/zellij/` | Settings of Zellij, with `features.zellij`. |
| `~/.config/zsh/` | Everything of zsh: start, options, plugins and prompt. |
| `~/.gitconfig` | Settings of Git: your name, signing, colours and short commands. Sign-ins you add for other servers stay. |
| `~/.inputrc` | Keys of bash and other programs with a line editor. |
| `~/.local/bin/` | The commands in [Scripts](../../reference/SCRIPTS.md). |
| `~/.local/share/dot-ai-serve/` | Parts of the AI gateway. |
| `~/.local/share/dot-ai-tui/` | Source of the `dot-ai-tui` program. |
| `~/.local/share/dot-mcp/` | Source of the `dot-mcp` server, and the MCP servers with fixed versions. |
| `~/.local/share/dot-policy/` | Source of the `dot-policy` program, and the smallest set of rules for agents. |
| `~/.local/share/dot-ui/` | Source of the `dot-ui` program. |
| `~/.local/share/icons/` | Linux: icons. |
| `~/.local/share/wayland-sessions/` | Linux: the Niri entry of the login screen. |
| `~/.netrc` | Sign-ins for programs that need this file, from your keychain or 1Password. Empty until you set one up, and readable only by you. |
| `~/.noderc` | Settings of the Node.js prompt. |
| `~/.npmrc` | Settings of npm. The sign-in lines that `npm login` adds stay. |
| `~/.perplexity/AGENTS.md` | Instructions for Perplexity. Only with `features.maintainer`. |
| `~/.profile` | Start of a login shell. |
| `~/.psqlrc` | Settings of the PostgreSQL client. |
| `~/.rustfmt.toml` | How rustfmt formats Rust. |
| `~/.sqliterc` | Settings of the SQLite client. |
| `~/.ssh/config` | Settings of SSH. Your own hosts go in `~/.ssh/config.d/`, in files that end in `.conf`. |
| `~/.vimrc` | Settings of Vim. |
| `~/.warp/themes/` | Theme for the Warp terminal. |
| `~/.Xresources` | Colours of old X11 terminals. |
| `~/.zprofile` | Start of a zsh login shell. |
| `~/.zshenv` | The first file every zsh reads. It says where the others are. |
| `~/.zshrc` | Loads `~/.config/zsh/.zshrc`. |
| `~/Code/` | Shared standards for projects in `~/Code`. Only with `features.maintainer`. |
| `~/Library/LaunchAgents/com.sebastienrousseau.corralctl.plist` | macOS: copies your repositories to `~/Code` every night. Only with `features.maintainer`. |
| `~/Library/LaunchAgents/com.sebastienrousseau.dot-theme-auto.plist` | macOS: changes the theme with the light or dark setting. |
| `~/Library/LaunchAgents/com.sebastienrousseau.ollama.plist` | macOS: keeps Ollama running, with `ollama.server`. |

<!-- END GENERATED -->

## See Also

- [Configuration Files](02-config-files.md)
- [Install methods](../02-tutorials/07-install-methods.md)
- [Scripts](../../reference/SCRIPTS.md)
