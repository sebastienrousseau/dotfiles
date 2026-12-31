---
render_with_liquid: false
---

# Self-Healing

`.dotfiles` detects, diagnoses, and repairs configuration drift, missing tools, broken symlinks, and environmental damage — often without user intervention.

## The Self-Healing Loop

```
┌─────────────────────┐     ┌─────────────┐     ┌─────────────┐
│  dot doctor check   │ ──► │   detect    │ ──► │   report    │
└─────────────────────┘     └─────────────┘     └─────────────┘
                                   │
                                   ▼
┌─────────────────────┐     ┌─────────────┐     ┌─────────────┐
│   dot doctor fix    │ ──► │   repair    │ ──► │   verify    │
└─────────────────────┘     └─────────────┘     └─────────────┘
                                   │
                                   ▼ (on failure)
┌─────────────────────┐     ┌─────────────┐
│ dot doctor rollback │ ──► │   revert    │
└─────────────────────┘     └─────────────┘
```

## `dot doctor` — Detection

`dot doctor check` (or plain `dot doctor`) runs `plugins/doctor/libexec/diagnose.sh`, which reports its checks in these sections, in order: Core Shells, Modern CLI Tools, Infrastructure, AI CLIs, Environment, Platform, State, Pre-Push Audit Bypass, Atuin History Filter, Git Signing, Update Tooling and Performance. `dot doctor status` is the shorter health dashboard.

Exit codes:

| Code | Meaning |
|:---|:---|
| 0 | No errors (there may be warnings) |
| 1 | At least one error |

Flags:

- `--score` / `-s`: run the scorecard instead (same as `dot doctor score show`)
- `--heal` / `-H`: run the repair instead (same as `dot doctor fix`)
- `--json` / `-j`: one JSON document instead of the text dashboard
- `--ai` / `-A`: when there are errors, ask an AI agent to suggest fixes

## `dot doctor fix` — Repair

`dot doctor fix` (`plugins/doctor/libexec/heal.sh`) asks for confirmation, backs up the core dotfiles (see [`dot doctor rollback`](#rollback)), then addresses these failure modes:

### 1. Missing Tools

Installs any of a fixed list of tools that is not on PATH: zsh, starship, rg, bat, fzf, zoxide, atuin, yazi, zellij, nushell, pueue, wasmtime, sops, age and hyperfine. nushell, pueue, wasmtime, sops, yazi and zellij go through mise first; starship and atuin use their checksum-verified installers; the rest use the first package manager found (brew, apt, dnf, pacman, zypper, apk, pkg, then nix).

### 2. Chezmoi Drift

Runs `chezmoi apply --force` to reconcile local files back to the source state. Files changed only in the source tree are reported, not applied: commit or revert them in the source repo.

### 3. Broken Symlinks & Missing Files

Removes dangling symlinks (target doesn't exist) found up to three levels deep in `$HOME`. Missing critical files (`.zshrc`, `.bashrc`, `.profile`) are regenerated with `chezmoi apply --force`, and missing XDG config directories are created.

`dot doctor fix --dry-run` output on a drifted machine (the symlink paths replaced by placeholders):

```
== Checking dependencies ==
  ✓    All dependencies present
  ⚠    DRY-RUN                             Would: run 'chezmoi apply --force' to re-sync (25 file(s))
  ⚠    DRY-RUN                             Would: remove broken symlink: <link> -> <missing target>
  ✓ shell configs
  ✓ xdg directories

  Found 2 issue(s). Run without --dry-run to apply fixes.
```

### Flags

- `--dry-run` / `-n`: show what would be fixed, don't change anything
- `--force` / `-f`: skip the confirmation prompt (as does `DOTFILES_NONINTERACTIVE=1`)

### Exit Codes

`dot doctor fix` exits 0 whether or not every repair succeeded; read its summary line. It also exits 0 without doing anything when another instance holds its lock.

## Chaos self-test

The chaos test (`scripts/ops/chaos.sh`, run from the repository) intentionally corrupts the local installation to verify `dot doctor fix` can recover it. It is a test rather than a `dot` command (ADR-020; `dot chaos` exits 127 from 0.2.538). This is **destructive** — run only in ephemeral environments (containers, VMs, fresh installs).

The script takes one flag, `--force`; without it, it prints a warning and exits 1. With it, it:

| Step | What it breaks |
|:---|:---|
| Configuration deletion | Deletes `~/.config/starship.toml`, `~/.zshrc` and `~/.config/alacritty/alacritty.toml` |
| Symlink corruption | Creates the dangling link `~/.config/broken_symlink_test` |
| Path mutation | Sets `PATH=/bin` (inside the script's own process only) |

Typical workflow, in a disposable container or VM that already has the dotfiles installed:

```sh
dot doctor check                               # baseline
bash ~/.dotfiles/scripts/ops/chaos.sh --force  # break things
dot doctor fix                                 # repair
dot doctor check                               # verify
```

No CI workflow runs the chaos test; the unit test `tests/unit/ops/test_ops_chaos.sh` covers the script itself.

## Rollback

```sh
dot doctor rollback                    # go back to before the last apply
dot doctor rollback --dry-run          # show what that would change
dot doctor rollback status             # current state and numbered backups
dot doctor rollback rollback-to 3      # go back to backup #3 of that list
dot doctor rollback restore .bashrc    # one file, from the newest backup that has it
```

Before an apply changes anything, the files it is about to change are saved in `~/.local/share/dotfiles/backups/backup_<time>_<reason>/`: content, permissions and symlinks, and the names of the files it will create. A script in the source (`defaults/run_before_00-generation.sh.tmpl`) does it, so it happens for `dot config apply`, `sync` and `update`, `dot system update`, `dot doctor fix`, the installer and a plain `chezmoi apply`. `dot config init`, whose source is someone else's, does it itself. An apply that changes no file saves nothing. If the files cannot be saved, the apply stops before it changes any; `DOTFILES_BACKUP_ON_APPLY=0` applies without a way back.

`dot doctor rollback` then puts back every one of those files, removes the ones the apply created, and checks the result. Run it again and it goes one apply further back. It first saves what is there now, and prints the `rollback-to` command that undoes it.

- **Interrupted.** Each file is replaced in one step. If a rollback is killed half way, run it again and it finishes; until then no apply runs, and `dot doctor` reports it. This is tested by killing it at every step. A power cut is not tested: the system may lose writes it had not yet put on disk.
- **Damaged.** Each saved file has a SHA-256. If one does not match, the rollback refuses and changes nothing. This finds damage, not an attacker: someone who can write to your home can also rewrite the checksums.
- **Private.** The backups can hold private files, so the directory is 0700. They are not encrypted.
- **Kept.** The newest 10 backups (`DOTFILES_MAX_BACKUPS`), and those `dot doctor restore` made in older versions.

A rollback does **not** undo:

- Packages and tools, or anything else a `run_` script or hook did
- The dotfiles source: the next apply brings the same change back, so fix or pin the source first (`dot doctor rollback git-reset` goes back to its last tag)
- `chezmoi apply` run directly with `--exclude=scripts` or with a target, because chezmoi then runs no scripts; theme switches do that, and undo themselves when they fail
- An apply to another directory (`--destination`), or any apply on native Windows
- For a backup from an older release: the files its apply created, because it has no list of them

After a rollback chezmoi sees files that differ from what it last wrote. `dot config apply` and `update` replace them; `dot system update` and a plain `chezmoi apply` ask first, or stop when there is no terminal.

`git-reset` stashes uncommitted source changes first and keeps the old HEAD on a `rollback-backup/*` branch.

## Design Principles

1. **Idempotent** — running `dot apply` or `dot doctor fix` twice has the same effect as once
2. **Reversible**: every apply and every rollback first saves the files it changes; `dot doctor rollback` puts them back
3. **Observable** — failures produce actionable error messages with exit codes
4. **Offline-capable**: detection and rollback work without network; `dot doctor fix` needs it only to install missing tools
5. **Minimally invasive** — repairs are scoped to the smallest unit that fixes the problem

## See Also

- [Reliability Operations](../../operations/RELIABILITY.md)
- [Tutorial: First Install](../02-tutorials/01-first-install.md)
- [Cookbook: Troubleshooting](../04-cookbook/02-troubleshooting.md)

## Self-healing and rollback

The CLI is idempotent, and it checks its own work.

```bash
dot doctor                # deep audit: tools, paths, portability, AI analysis
dot doctor fix            # auto-fix tools, chezmoi drift, broken symlinks, missing files
dot doctor rollback       # put back the files the last apply changed
dot doctor snapshot new   # capture a baseline to compare against later
```

Tool recovery is checksum-verified: Nushell, Pueue, Wasmtime, SOPS,
Yazi, and Zellij are restored from exact mise / aqua pins, never
from a mutable release URL. `dot doctor status` renders the cache and tool
state as a live dashboard (`-j` for JSON); its output, like
`doctor`, `perf`, `version`, and `--help`, is pinned by golden
snapshots in [`tests/snapshots/`](../../../tests/snapshots/).
