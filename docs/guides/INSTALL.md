---
render_with_liquid: false
---

# Install

Set up macOS, Linux or WSL in about five minutes. A slow connection takes
longer. On Windows, read [Windows](#windows) first.

## Before you start

You need `git`, `curl` and a terminal. The installer keeps a copy of every
file it replaces in `~/.dotfiles.bak.<date>`.

| System | Do this first |
|---|---|
| macOS 15 or later | Run `xcode-select --install` and wait until it ends. It brings `git`. A new Mac has none |
| Ubuntu, Debian | `sudo apt-get update`, then `sudo apt-get install -y git curl` |
| Fedora | `sudo dnf install -y git curl` |
| Arch Linux | `sudo pacman -S --needed git curl` |
| WSL2 | Open Ubuntu from the Start menu, then do the same as on Ubuntu. Work in your Linux home (`~`), not under `/mnt/c` |

There are two ways to install:

- **Settings only.** It writes the configuration files and puts `dot` and
  chezmoi in `~/.local/bin`. It asks for no password.
- **Settings and tools** (`--provision`). It also installs packages, fonts and
  command line tools. It asks for your password once, because system packages
  need it. On a Mac without Homebrew it installs Homebrew.

## Install

### 1. Download and check

Copy these three lines into one terminal window:

```bash
installer_dir="$(mktemp -d)"
curl -fsSLo "$installer_dir/dotfiles-install.sh" https://github.com/sebastienrousseau/dotfiles/releases/download/v0.2.582/dotfiles-install-0.2.582.sh
echo "907b2b2b721b2483b9f57d6e944e2eeb9b8a7dd88034dcb98205be3e65c2d435  $installer_dir/dotfiles-install.sh" | $(command -v sha256sum || echo shasum -a 256) -c -
```

The last line prints `OK`. If it prints `FAILED`, stop: the file is not the one
that was released. Delete it and download it again.

### 2. Install

In the same window, run one of these two lines:

```bash
bash "$installer_dir/dotfiles-install.sh" --provision   # settings and tools
bash "$installer_dir/dotfiles-install.sh"               # settings only
```

It ends with `Success! Configuration loaded.` Close the terminal and open a new
one. `No such file or directory` means this is another window than the one you
used in step 1: do step 1 again.

`--provision` waits 150 seconds for the packages, fonts and tools. Then it hands
you a working shell and installs the rest in the background. `dot doctor` lists
what is still being installed and, at the end, what failed. To wait for
everything, put `DOTFILES_READY_SECONDS=0` in front of the line.

## Windows

You can use WSL2, or PowerShell alone.

**WSL2 gives you everything.** In PowerShell, run `wsl --install`, restart the
computer and open Ubuntu from the Start menu. Then follow
[Install](#install) inside Ubuntu.

**PowerShell alone gives you part of it:** the profile, the prompt, the aliases
and the daily commands. Themes and most other commands need WSL2 or Git Bash.
[PowerShell parity](../reference/POWERSHELL_PARITY.md) lists each command. You
need PowerShell 7.5 or later and [Scoop](https://scoop.sh):

```powershell
scoop install git
scoop bucket add sebastienrousseau https://github.com/sebastienrousseau/scoop-bucket
scoop install dot
chezmoi init sebastienrousseau
dot diff
dot apply
```

`chezmoi init` downloads the settings. `dot diff` shows what would change, and
`dot apply` makes the change. Open a new PowerShell window afterwards.

## Verify

```bash
dot --version        # Confirm installation
dot doctor           # Check shell, git, and tools
dot help             # Browse available commands
```

## Choose a shell

Fish is the shell that Ghostty and Zellij start. Your login shell stays as it is unless you ask for a change. To switch to Zsh or Nushell, set `default_shell` in the `[data]` section of this host's `~/.config/chezmoi/chezmoi.toml` (the default lives in `~/.dotfiles/defaults/.chezmoidata.toml`):

```toml
[data]
default_shell = "zsh"
```

Supported values: `zsh`, `fish`, `nu`.

Then apply the change:

```bash
dot apply
```

`default_shell` picks the shell that Ghostty and Zellij launch. To also make Fish or Zsh your login shell, run the installer with `--provision` and `DOTFILES_SET_FISH=1` or `DOTFILES_SET_ZSH=1`, or run `chsh -s "$(command -v zsh)"` yourself.

## Feature flags

Turn optional tools on or off after setup. Override the defaults from `defaults/.chezmoidata.toml` in this host's `~/.config/chezmoi/chezmoi.toml`:

```toml
[data.features]
zellij = true          # Zellij multiplexer config
linux_desktop = true   # Linux desktop / Wayland configs
niri = true            # niri compositor config
ai_theme_sync = false  # Wallpaper-aware AI CLI appearance
```

See [Features](../reference/FEATURES.md) for every flag. Run `dot apply` afterwards.

## Update

```bash
dot update
```

## Next steps

1. Run `dot help tour` to take a guided tour.
2. Add your own tweaks in `~/.zshrc.local` (or files in `~/.config/zsh/rc.d.local/`), `~/.bashrc.local`, or `~/.config/fish/config.fish.local`. They are sourced if present and are not managed by chezmoi.
3. Read the [Utilities and `dot` CLI](../reference/UTILS.md) reference.

---

## Advanced

### Local source install

Clone the repo first, then run the installer from your local copy:

```bash
git clone https://github.com/sebastienrousseau/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./install.sh
```

### Minimal install

Select the `minimal` profile in this host's `~/.config/chezmoi/chezmoi.toml`
(the tracked source is not edited) and skip toolchain provisioning, even
when `--provision` is also given:

```bash
./install.sh --minimal
```

### Non-interactive install

Use this mode for CI or scripts that run without user input:

```bash
# After step 1 above, in the same terminal:
DOTFILES_SILENT=1 DOTFILES_NONINTERACTIVE=1 \
  bash "$installer_dir/dotfiles-install.sh" --force
```

### Nix

```bash
nix develop ~/.dotfiles/nix
nix profile install ~/.dotfiles/nix#dot-utils
```

### Offline bundle

On a machine with internet access, create a bundle:

```bash
dot config export ~/Downloads
```

The archive holds `~/.dotfiles`, `~/.config/chezmoi` and `~/.local/share/mise`
(plus the Nix store with `DOTFILES_BUNDLE_NIX=1`). It leaves out your age key:
any file in `~/.config/chezmoi` that holds an age secret key, usually
`key.txt`. The command names each one it left out; copy it to the target
machine separately, since it decrypts every secret. The archive stores
absolute paths: extract it as a user with the same home directory path, and
note that extraction overwrites files already at those paths.

Copy the archive to the target machine. Then unpack and install:

```bash
tar --zstd -xf dotfiles_offline_bundle_*.tar.zst -P
cd ~/.dotfiles
./install.sh --force
```

### Uninstall

`dot config uninstall` removes the checkout, chezmoi's config, state and cache,
and the dotfiles caches and logs, but keeps your age key in
`~/.config/chezmoi` and names it. The files it applied stay.

A checkout (`~/.dotfiles` or `~/.local/share/chezmoi`) also stays when it
holds work that may be nowhere else: changed, new or ignored files, commits
on no remote (also those only a tag or git's reflog still holds), stashes, or
anything git cannot check, in the checkout itself or in a submodule, also one
that is switched off. So does a command in `~/.local/bin` that is no
longer as dot wrote it. The command names what it found and
says how to delete the folder by hand.

To remove things by hand instead, note
that `chezmoi purge` deletes `~/.config/chezmoi`, the age key with it: copy
the key somewhere safe first if you still need to decrypt secrets
encrypted to it.

```bash
cp ~/.config/chezmoi/key.txt ~/key.txt.backup   # if you use encryption
chezmoi purge
rm -rf ~/.dotfiles
rm -rf ~/.local/share/chezmoi ~/.local/state/dot ~/.local/state/dotfiles ~/.local/share/dotfiles.log
```

### Signed contributions

All commits must be signed. See [Contributing](https://github.com/sebastienrousseau/dotfiles/blob/main/CONTRIBUTING.md) for details.

---

- [Troubleshooting](TROUBLESHOOTING.md)
- [Support matrix](../reference/SUPPORT_MATRIX.md)
