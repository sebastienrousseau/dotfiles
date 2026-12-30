---
render_with_liquid: false
---

# WSL2 & Nix Integration Troubleshooting Guide

### Metadata

- **Type:** How-To Guide / Reference
- **Audience:** Intermediate / Advanced
- **Prerequisites:** Basic familiarity with command line, WSL2, and Nix package manager

### Content

A comprehensive troubleshooting guide for WSL2 edge cases, Nix integration issues, and recovery procedures for failed installations.

## Table of Contents

- [WSL2 Edge Cases](#wsl2-edge-cases)
- [Nix Integration Issues](#nix-integration-issues)
- [Recovery Procedures](#recovery-procedures)
- [Performance Optimization](#performance-optimization)
- [Cross-Platform Migration](#cross-platform-migration)
- [Emergency Recovery](#emergency-recovery)

---

## WSL2 Edge Cases

### Changing wsl.conf

Three fixes on this page change the file `/etc/wsl.conf`. It is one file with
one section per subject: add or change a section, and keep the others. Open it
in an editor as administrator. With all three fixes in it, it looks like this:

```ini
[automount]
enabled = true
root = /mnt/
options = "metadata,umask=22,fmask=11"

[network]
generateResolvConf = false

[boot]
systemd = true
```

Then close every WSL window and run `wsl --shutdown` in PowerShell. The change
works from the next start.

### Filesystem Issues

#### Problem: Symlinks fail to work between Windows and WSL2

```bash
# Check if symlinks are enabled
ls -la ~/.dotfiles/
# Look for broken symlinks (red entries)
```

**Root Cause:** Windows filesystem doesn't support Unix symlinks by default.

**Solutions:**

1. **Turn on Developer Mode** (Windows 10 and 11). Windows then lets your user
   create links. In PowerShell, this opens the right page; switch on
   "Developer Mode" there:

   ```powershell
   start ms-settings:developers
   ```

2. **Use WSL2 native filesystem**:

   ```bash
   # The checkout belongs in your Linux home, not under /mnt/c
   git clone https://github.com/sebastienrousseau/dotfiles.git ~/.dotfiles
   ```

3. **Configure Git for WSL2**:

   ```bash
   git config --global core.symlinks true
   git config --global core.autocrlf false
   ```

#### Problem: Slow filesystem performance on Windows drives

```bash
# Test filesystem performance
time ls -la /mnt/c/Users/
time ls -la ~/
```

**Solution:** Always work within WSL2 filesystem (`~/`) for performance-critical operations.

#### Problem: Permission denied errors on mounted Windows drives

```bash
# Check mount options
mount | grep drvfs
```

**Solution:** add the `[automount]` section shown under
[Changing wsl.conf](#changing-wslconf), then restart WSL.

### Networking Issues

#### Problem: DNS resolution fails in WSL2

```bash
# Test DNS resolution
nslookup github.com
ping github.com
```

**Solutions:**

1. **Reset WSL2 DNS**:

   ```bash
   sudo rm /etc/resolv.conf
   sudo bash -c 'echo "nameserver 8.8.8.8" > /etc/resolv.conf'
   ```

2. **Keep your own DNS servers.** WSL writes `/etc/resolv.conf` again at each
   start. To stop that, add the `[network]` section shown under
   [Changing wsl.conf](#changing-wslconf) and restart WSL. Then write your
   servers in `/etc/resolv.conf`, one line each, such as `nameserver 1.1.1.1`.

#### Problem: Port forwarding doesn't work

```bash
# Check if port is bound
netstat -tulpn | grep :3000
```

**Solution:** Use Windows port proxy:

```powershell
# Run in PowerShell as Administrator
netsh interface portproxy add v4tov4 listenport=3000 listenaddress=0.0.0.0 connectport=3000 connectaddress=172.x.x.x
```

### Memory and Resource Issues

#### Problem: WSL2 consumes excessive memory

```bash
# Check WSL2 memory usage
cat /proc/meminfo | grep MemTotal
free -h
```

**Solution:** Limit WSL2 memory usage:

```ini
# Create %UserProfile%\.wslconfig
[wsl2]
memory=8GB
processors=4
swap=2GB
```

#### Problem: WSL2 doesn't release memory back to Windows

**Solution:** let WSL give unused memory back. Add this to
`%UserProfile%\.wslconfig`, then run `wsl --shutdown` in PowerShell:

```ini
[experimental]
autoMemoryReclaim=gradual
```

#### Problem: The WSL2 disk file stays large after you delete files

**Solution:** Compact the virtual disk:

```powershell
# Run in PowerShell as Administrator
wsl --shutdown
diskpart
# select vdisk file="C:\Users\%USERNAME%\AppData\Local\Packages\CanonicalGroupLimited.UbuntuonWindows_79rhkp1fndgsc\LocalState\ext4.vhdx"
# attach vdisk readonly
# compact vdisk
# detach vdisk
# exit
```

---

## Nix Integration Issues

### Installation Problems

#### Problem: Nix installation fails on WSL2

```bash
# Check if installation attempted
ls -la /nix/
which nix
```

**Solutions:**

1. **Run the official installer** with its background service:

   ```bash
   curl -L https://nixos.org/nix/install | sh -s -- --daemon
   ```

2. **Fix permissions after installation**:

   ```bash
   sudo chown -R $(whoami) /nix/var/nix/profiles/per-user/$(whoami)/
   sudo chmod -R 755 /nix/var/nix/profiles/per-user/$(whoami)/
   ```

3. **Turn on systemd, which starts the Nix service** (WSL2 Ubuntu 22.04 or
   later): add the `[boot]` section shown under
   [Changing wsl.conf](#changing-wslconf), then restart WSL.

#### Problem: Nix flakes not recognized

```bash
# Test flakes support
nix flake --help
```

**Solution:** Enable experimental features:

```bash
mkdir -p ~/.config/nix/
tee ~/.config/nix/nix.conf > /dev/null <<EOF
experimental-features = nix-command flakes
trusted-users = $(whoami)
EOF

# Or globally
sudo tee /etc/nix/nix.conf > /dev/null <<EOF
experimental-features = nix-command flakes
trusted-users = @wheel
EOF
```

#### Problem: SSL certificate errors during Nix operations

```bash
# Test Nix store access
nix ping-store
```

**Solutions:**

1. **Update CA certificates**:

   ```bash
   sudo apt update && sudo apt install ca-certificates
   ```

2. **Configure Nix with custom CA bundle**:

   ```bash
   export NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
   echo 'export NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt' >> ~/.bashrc
   ```

### Flake and Profile Issues

#### Problem: Flake lock file conflicts

```bash
# Check flake lock status
cd ~/.dotfiles/nix/
nix flake check --impure
```

**Solution:** Update and rebuild lock file:

```bash
cd ~/.dotfiles/nix/
rm flake.lock
nix flake update
nix flake check
```

#### Problem: Nix profile conflicts with system packages

```bash
# List Nix profiles
nix profile list
# Check which packages are shadowing system ones
which -a git
```

**Solutions:**

1. **Remove conflicting profiles**:

   ```bash
   nix profile remove <profile-number>
   ```

2. **Use priority settings**:

   ```bash
   nix profile install nixpkgs#git --priority 10
   ```

3. **Create isolated development environments**:

   ```bash
   cd ~/.dotfiles/nix/
   nix develop
   ```

#### Problem: Nix store corruption

```bash
# Check store integrity
nix-store --verify --check-contents
```

**Solution:** Repair corrupted store:

```bash
# Stop Nix daemon
sudo systemctl stop nix-daemon

# Repair store
sudo nix-store --verify --check-contents --repair

# Restart daemon
sudo systemctl start nix-daemon
```

### Build and Cache Issues

#### Problem: Binary cache not working

```bash
# Test cache connectivity
nix ping-store --store https://cache.nixos.org
```

**Solution:** Configure trusted substituters:

```bash
sudo tee -a /etc/nix/nix.conf > /dev/null <<EOF
substituters = https://cache.nixos.org/ https://nix-community.cachix.org
trusted-public-keys = cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=
EOF
```

#### Problem: Out of disk space during build

```bash
# Check Nix store size
du -sh /nix/store/
df -h /nix/
```

**Solution:** Clean up Nix store:

```bash
# Remove unused packages
nix-collect-garbage

# Deep cleanup (removes old generations)
nix-collect-garbage -d

# Optimize store (hard link identical files)
nix-store --optimise
```

---

## Recovery Procedures

### Complete System Recovery

#### Scenario: Dotfiles installation completely broken

```bash
# 1. Start a shell that reads none of the configuration
bash --noprofile --norc
export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin"

# 2. Keep a copy of the files zsh and bash read
tar -czf ~/shell-backup-$(date +%F).tar.gz -C ~ .zshenv .config/zsh .bashrc .config/shell

# 3. Move the source checkout aside (keeps any uncommitted edits). The
#    installer uses ~/.dotfiles; ~/.local/share/chezmoi is the legacy path.
#    Leave ~/.config/chezmoi/ in place: it holds chezmoi.toml and the age
#    identity (key.txt). Deleting it makes every encrypted file unreadable.
ts=$(date +%s)
[ -d ~/.dotfiles ] && mv ~/.dotfiles ~/.dotfiles.backup.$ts
[ -d ~/.local/share/chezmoi ] && mv ~/.local/share/chezmoi ~/.local/share/chezmoi.backup.$ts

# 4. Reinstall. In this terminal, do step 1 (download and check) of
#    docs/guides/INSTALL.md first.
bash "$installer_dir/dotfiles-install.sh"
```

#### Scenario: WSL2 completely broken

```powershell
# From Windows PowerShell as Administrator

# 1. Export current installation (backup)
wsl --export Ubuntu Ubuntu-backup.tar

# 2. Unregister broken installation
wsl --unregister Ubuntu

# 3. Reinstall from Microsoft Store or import backup
wsl --import Ubuntu C:\WSL\Ubuntu Ubuntu-backup.tar

# 4. An imported system starts as root. Start it as your own user instead.
wsl --manage Ubuntu --set-default-user <your-linux-user>

# 5. Open Ubuntu. If the dotfiles are damaged, install them again there, as
#    your own user, with the steps in docs/guides/INSTALL.md. Run as root, the
#    installer would write to root's home and leave yours as it is.
wsl -d Ubuntu
```

### Partial Recovery

#### Fix broken Nix installation

```bash
# 1. Remove broken Nix
sudo rm -rf /nix/
sudo userdel -r nix-daemon 2>/dev/null || true
sudo groupdel nixbld 2>/dev/null || true

# 2. Clean environment
unset NIX_PATH
unset NIX_PROFILES
unset NIX_SSL_CERT_FILE

# 3. Reinstall Nix
curl -L https://nixos.org/nix/install | sh

# 4. Restart shell and test
exec zsh
which nix
```

#### Fix broken shell configuration

zsh reads `~/.zshenv` first. That file tells it to read everything else from
`~/.config/zsh`, so a new `~/.zshrc` changes nothing. Move `~/.zshenv` away and
zsh starts plain:

```bash
# 1. Get a shell that works
zsh -f          # reads no configuration of yours

# 2. Turn the configuration off for every new shell
mv ~/.zshenv ~/.zshenv.off

# 3. Find the fault: the first error names the file and the line
ZDOTDIR=~/.config/zsh zsh -i -c exit

# 4. Put the released files back. This also restores ~/.zshenv
export PATH="$HOME/.local/bin:$PATH"
dot diff
dot apply
```

### Data Recovery

#### Recover encrypted secrets

```bash
# 1. Check if key file exists
ls -la ~/.config/chezmoi/key.txt

# 2. If missing, try to recover from backup locations
find / -name "key.txt" -type f 2>/dev/null
find /mnt/c/ -name "*.key" -type f 2>/dev/null

# 3. Test key validity against one encrypted source file
find ~/.dotfiles/defaults -name 'encrypted_*' -type f
age -d -i ~/.config/chezmoi/key.txt ~/.dotfiles/defaults/<path>/encrypted_<name>.age

# 4. If the key is lost, the encrypted files cannot be decrypted. Create a
#    new key (`dot secret init`), then re-add each secret from its original
#    with `chezmoi add --encrypt <file>`.
```

#### Recover Git configuration

```bash
# 1. Check current git config
git config --list --show-origin

# 2. Backup current config
cp ~/.gitconfig ~/.gitconfig.backup.$(date +%s)

# 3. Restore from dotfiles
chezmoi apply ~/.gitconfig

# 4. Verify critical settings
git config --get user.name
git config --get user.email
git config --get core.editor
```

---

## Performance Optimization

### WSL2 Performance Tuning

#### Optimize filesystem performance

```bash
# 1. Move frequently accessed files to WSL2 filesystem
mkdir -p ~/workspace

# 2. Configure Git for performance
git config --global core.preloadindex true
git config --global core.fscache true
git config --global gc.auto 256

# 3. Use native WSL2 paths in tools
export BROWSER="/mnt/c/Program Files/Mozilla Firefox/firefox.exe"
export EDITOR="nvim"
```

#### Reduce memory usage

```bash
# 1. Limit shell history
echo 'HISTSIZE=1000' >> ~/.zshrc.local
echo 'SAVEHIST=1000' >> ~/.zshrc.local

# 2. Disable unnecessary services
sudo systemctl disable apache2 2>/dev/null || true
sudo systemctl disable mysql 2>/dev/null || true

# 3. Configure swap usage
echo 'vm.swappiness=10' | sudo tee -a /etc/sysctl.conf
```

### Nix Performance Tuning

#### Optimize Nix builds

```bash
# Configure build settings
sudo tee -a /etc/nix/nix.conf > /dev/null <<EOF
max-jobs = auto
cores = 0
sandbox = true
substituters = https://cache.nixos.org/ https://nix-community.cachix.org
trusted-public-keys = cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=
EOF
```

#### Enable build caching

```bash
# Install and configure cachix
nix profile install nixpkgs#cachix
cachix use nix-community

# Add to shell config
echo 'eval "$(cachix completion bash)"' >> ~/.bashrc
```

---

## Cross-Platform Migration

### Moving from macOS to WSL2

#### Environment differences checklist

```bash
# 1. Check path differences
echo $PATH | tr ':' '\n' | sort

# 2. Check shell differences
echo $SHELL
zsh --version

# 3. Check package managers
which brew 2>/dev/null && echo "Homebrew found"
which apt 2>/dev/null && echo "APT found"
which nix 2>/dev/null && echo "Nix found"
```

#### Migration procedure

```bash
# 1. On the old machine: push any source changes, and copy the age key
#    (~/.config/chezmoi/key.txt) to the new machine over a private channel.
#    Do not use `chezmoi archive` for this: it exports the rendered target
#    files, with secrets decrypted, not the source repo.

# 2. On WSL2: restore the key, then clone the source
mkdir -p ~/.config/chezmoi
cp /mnt/c/Users/username/key.txt ~/.config/chezmoi/key.txt
chmod 600 ~/.config/chezmoi/key.txt
git clone https://github.com/sebastienrousseau/dotfiles.git ~/.dotfiles

# 3. Run the installer from the clone
cd ~/.dotfiles
./install.sh

# 4. Platform-specific adjustments
chezmoi apply --dry-run
chezmoi apply
```

### Moving from Linux to WSL2

#### Handle systemd differences

```bash
# Check systemd status
systemctl is-system-running 2>/dev/null || echo "systemd not available"

# Alternative service management for WSL2
sudo service ssh start  # Instead of systemctl start ssh
```

#### Network configuration migration

```bash
# 1. Export network settings from source system
ip route show > network-config.txt
cat /etc/resolv.conf >> network-config.txt

# 2. Adapt for WSL2
# (WSL2 handles most networking automatically)
```

---

## Emergency Recovery

### Emergency Shell Access

#### If shell is completely broken

```bash
# 1. Access via different shell
/bin/bash --noprofile --norc

# 2. Or use emergency profile
export PATH=/usr/bin:/bin
export PS1="EMERGENCY $ "
export SHELL=/bin/bash

# 3. Fix basic functionality
alias ls='ls --color=auto'
alias ll='ls -la'
```

#### If WSL2 won't start

```powershell
# From Windows PowerShell as Administrator

# 1. Check WSL2 status
wsl --status

# 2. Restart WSL2 service
net stop LxssManager
net start LxssManager

# 3. If that fails, restart Docker Desktop (if installed)
# Then restart WSL2

# 4. Last resort: restart Windows
```

### Emergency Contacts and Resources

#### Diagnostic commands for support requests

```bash
# System information
cat /etc/os-release
uname -a
wsl.exe --version 2>/dev/null || echo "Not in WSL2"

# Nix information
nix --version 2>/dev/null || echo "Nix not installed"
nix-env --version 2>/dev/null || echo "nix-env not available"

# Dotfiles information
cd ~/.dotfiles && git log --oneline -5
chezmoi --version 2>/dev/null || echo "Chezmoi not installed"

# Generate diagnostic report
cat > ~/diagnostic-report.txt <<EOF
Date: $(date)
User: $(whoami)
Shell: $SHELL
OS: $(cat /etc/os-release | grep PRETTY_NAME)
Kernel: $(uname -r)
WSL Version: $(wsl.exe --version 2>/dev/null || echo "Not in WSL2")
Nix Version: $(nix --version 2>/dev/null || echo "Not installed")
Chezmoi Version: $(chezmoi --version 2>/dev/null || echo "Not installed")

Recent Git Commits:
$(cd ~/.dotfiles && git log --oneline -5 2>/dev/null || echo "Git not available")

Current PATH:
$(echo $PATH | tr ':' '\n' | nl)

Nix Profiles:
$(nix profile list 2>/dev/null || echo "Nix profiles not available")

WSL Mount Points:
$(mount | grep drvfs || echo "No Windows mounts")
EOF

echo "Diagnostic report saved to ~/diagnostic-report.txt"
```

#### Support channels

- GitHub Issues: [Repository Issues](https://github.com/sebastienrousseau/dotfiles/issues)
- WSL2 Documentation: [Microsoft WSL Docs](https://docs.microsoft.com/en-us/windows/wsl/)
- Nix Documentation: [Nix Manual](https://nixos.org/manual/nix/stable/)
- Community Support: Stack Overflow, NixOS Discourse

---

## Quick Reference

### Essential Commands

```bash
# System status
dot doctor                    # Run dotfiles health check
wsl --status                 # WSL2 status
nix profile list             # List Nix packages
chezmoi status               # Chezmoi status

# Quick fixes
chezmoi apply                # Reapply dotfiles
exec zsh                     # Start the shell again
nix-collect-garbage          # Clean Nix store
sudo systemctl restart nix-daemon  # Restart Nix daemon

# Emergency access
/bin/bash --noprofile        # Clean shell
export PATH=/usr/bin:/bin    # Minimal PATH
```

### Recovery Commands

```bash
# Nuclear options (use with caution)
mv ~/.dotfiles ~/.dotfiles.backup.$(date +%s)   # Reset the source (keeps a copy)
sudo rm -rf /nix/                  # Remove Nix completely
wsl --unregister Ubuntu            # Reset WSL2 (from PowerShell)
```

`wsl --unregister` deletes the whole distro, including `~/.config/chezmoi/key.txt`. Copy the age key out of the distro first (step 1 of "WSL2 completely broken" exports a backup) if you still need your encrypted files.

This guide covers the most common WSL2 and Nix edge cases. For issues not covered here, refer to the specific tool documentation or create a support request with the diagnostic information provided.

### Validation Checklist

Before reporting issues, verify your environment with these commands:

```bash
# WSL2 Environment Check
echo "=== WSL2 Environment Check ==="
uname -a
cat /proc/version | grep -i wsl || echo "Not running in WSL2"
mount | grep drvfs | head -3
df -h / /tmp

# Nix Installation Check
echo "=== Nix Installation Check ==="
command -v nix && nix --version || echo "Nix not installed"
echo $NIX_PATH
ls -la ~/.config/nix/ 2>/dev/null || echo "No Nix config directory"

# Dotfiles Status Check
echo "=== Dotfiles Status Check ==="
command -v chezmoi && chezmoi --version || echo "Chezmoi not installed"
cd ~/.dotfiles && git status --porcelain || echo "Not in dotfiles directory"
ls -la ~/.dotfiles/nix/flake.nix 2>/dev/null || echo "Nix flake not found"

# Performance Check
echo "=== Performance Check ==="
time ls ~/.dotfiles >/dev/null
free -m 2>/dev/null || vm_stat | head -5
```

Run this checklist and include the output when requesting support.
