# Migration

This directory holds one-time migrations: the per-domain state move
(below) and the v0.2.503 repository reorganisation. You should never <!-- version-sync:keep -->
need to read it unless something goes wrong.

## State in per-domain directories

`migrate-state-to-domains.sh` moves the dot CLI's state from
`$XDG_STATE_HOME/dotfiles/` to `$XDG_STATE_HOME/dot/<domain>/`, the
layout of ADR-020 N12. `defaults/run_before_migrate-state.sh.tmpl` runs
it before every `chezmoi apply`, and `install.sh` runs it before its
apply; once the move is done, a marker at
`$XDG_STATE_HOME/dot/cli/migrations/state-domains.done` makes it a
no-op.

| Old (`$XDG_STATE_HOME/dotfiles/`) | New (`$XDG_STATE_HOME/dot/`) |
|---|---|
| `checkpoints/` | `agent/checkpoints/` |
| `snapshots/`, `update/` | `config/snapshots/`, `config/update/` |
| `attestations/` | `attest/attestations/` |
| `fleet/` | `fleet/` (merged) |
| `ai-serve/` | `ai/serve/` |
| `registry/` | `cli/registry/` |
| `eval-timings.jsonl`, `debug.log` | `shell/` |
| `audit-bypass.log`, `security-audit.log`, `security-report.md` | `security/` |
| `rollback.log`, `heal.log`, `orphans` | `doctor/` |
| `icloud-symlinks.log` | `system/` |
| `dot.log`, `metrics.jsonl`, `agent-sessions.jsonl` (before log.v1) | `cli/legacy/` |

A directory whose new name exists is merged entry by entry; a log
whose new file exists is prepended to it. Any other name that exists on
both sides keeps the new entry, and the old one is set aside in
`$XDG_STATE_HOME/dot/cli/migrations/superseded/` at its old path, where
the rollback can put it back. An entry that cannot move yet stays, the
apply goes on, and the next apply tries again: the AI gateway's state
while it runs (stop it with `dot-ai-proxy stop`), or a move that fails.
Anything the script does not know, and `v0_2_503-migration/`, stay in
the old directory.

```sh
bash install/migrate/migrate-state-to-domains.sh --dry-run   # list the moves
bash install/migrate/rollback-state-to-domains.sh            # undo them
```

The rollback reverses each move recorded in
`$XDG_STATE_HOME/dot/cli/migrations/state-domains.manifest`, except a
log prepended to another, and removes the marker. Downgrade first, or
the next apply moves everything again.

## Tools the dotfiles retired

`dot ai install` registers an AI tool that mise's conf.d does not declare
at its pin with `mise use -g`, which writes it into
`~/.config/mise/config.toml` (earlier releases did this for every tool; a
tool conf.d declares now installs with `mise install` instead). chezmoi does not manage that file, so
a tool that leaves the roster stays declared there, and once its
installer is gone too, `mise install` fails on it.
`retire-mise-tools.sh` unregisters each retired tool it finds there with
`mise unuse -g --no-prune`, leaving the installed files.
`defaults/run_onchange_after_33-retire-mise-tools.sh.tmpl` runs it after
`chezmoi apply` whenever the list changes. Retiring a tool that
`mise use -g` may have written means adding it to the list.

## ~/Code standards are plain copies

`AGENTS.md`, `DIAGRAM-STANDARD.md`, `GEMINI.md`,
`IMPLEMENTATION-PLAN-TEMPLATE.md`, `MCP-SERVER-STANDARD.md`,
`PR-TEMPLATE.md`, `README-TEMPLATE.md`,
`REPO-STANDARD.md` and `WEBSITE-STANDARD.md` in `~/Code` are regular files
holding the released standards, never links into a standards clone,
because a clone can carry unreleased text (decision D1, standards ADR 0007;
standards-sync 0.0.23 reports such a link as `[LINKED]`). `standards-sync
--push` is their one writer. chezmoi only seeds them: `.chezmoiignore`
leaves a regular file alone, so an apply writes `defaults/Code`'s copy only
where the file is missing or is a symlink. On a host an older version
linked, apply replaces each link with the released copy and leaves the
clone alone. The retired `standards_repo` key is dropped on the next
`chezmoi init`.

`link-standards.sh` now only links `~/.gemini/GEMINI.md` and
`~/.gemini/config/GEMINI.md` (when those directories exist) to
`~/Code/GEMINI.md`. A file there that differs, edited in place, is kept and
named. `defaults/run_onchange_after_35-link-standards.sh.tmpl` runs it after
`chezmoi apply` when the script changes.

## The v0.2.503 reorganisation <!-- version-sync:keep -->

### How it works

When you upgrade to v0.2.503 or later (the v0.2.503 repository <!-- version-sync:keep -->
reorganisation per
`docs/operations/RFC_v0_2_503_reorganization.md`), two paths run the
migration:

1. **`install.sh` upgrade path.** If you re-run `install.sh` (the
   standard upgrade flow), it runs `migrate-v0_2-to-v0_2_503.sh`
   from `~/.dotfiles` or `~/.local/share/chezmoi`, whichever has it
   and is executable, BEFORE invoking `chezmoi apply`. It does no
   version detection of its own; the script decides whether there is
   work to do, and a non-zero exit only prints a warning.
2. **Manual invocation.** If you want explicit control:

   ```sh
   bash install/migrate/migrate-v0_2-to-v0_2_503.sh --verbose
   bash install/migrate/migrate-v0_2-to-v0_2_503.sh --dry-run
   ```

Both paths converge on the same script. The script's first
action is checking the state file
`~/.local/state/dotfiles/v0_2_503-migration/.complete`. If that
file exists, the script exits 0 immediately (pass `--force` to run
it again).

### What the migration does

`v0.2.503` moves chezmoi-managed source paths: <!-- version-sync:keep -->

| Phase | From | To |
|---|---|---|
| 2 | `dot_local/bin/executable_dot` (old chezmoi-tracked path) | `bin/dot` (canonical) + thin chezmoi wrapper that execs it |
| 3 | `dot_local/share/man/man1/dot.1` | `share/man/man1/dot.1` |
| 3 | `dot_local/share/zsh/completions/_dot` | `share/completions/zsh/_dot` |
| 4 | `dot_*`, `dot_config/`, etc. | `defaults/...` (via `.chezmoiroot`) |

The RFC expected chezmoi to treat the old paths as "deleted from
source" and remove the deployed files at `~/.local/bin/dot`,
`~/.local/share/man/...`, etc. It does not: chezmoi leaves a deployed
file in place when its source entry disappears (unless
`.chezmoiremove` or an `exact_` directory says otherwise).

The migration:

1. Marks itself complete and exits if chezmoi is missing, has no
   source configured, or neither `~/.local/bin/dot` nor
   `~/.local/share/man/man1/dot.1` exists (a fresh install).
2. Writes a snapshot log, `snapshot-<UTC timestamp>.log`, next to the
   state file.
3. Detects which phases are active by looking for their target files
   (`bin/dot`, `share/man/man1/dot.1`, `.chezmoiroot`) under
   `chezmoi source-path`.
4. Calls `chezmoi forget --force` on the corresponding deployed
   paths. This deletes their entries from the chezmoi source state
   without deleting the deployed file. `chezmoi apply` then proceeds normally; the old
   (now-untracked) deployed files remain on disk until you remove
   them.
5. Writes the `.complete` state file (except under `--dry-run`).

Once `.chezmoiroot` is in effect, `chezmoi source-path` prints
`~/.dotfiles/defaults`, not the repo root, so the phase checks in
step 3 do not find their target files and the script forgets nothing.
That is now the intended behaviour: `~/.local/bin/dot` is managed
again (by `defaults/dot_local/bin/executable_dot.tmpl`), and
`chezmoi forget` deletes the source entry of the path it forgets, so
a Phase 2 that fired would remove that file from your checkout.
Since chezmoi leaves deployed files in place anyway (see above),
nothing is lost.

### Rollback

`rollback-v0_2_503.sh` is retired. It never worked (it read a
`current ver:` snapshot line the migration never writes, and expected
`chezmoi source-path` to be the git checkout), so it now changes
nothing, prints the steps below and exits 1.

To go back to a pre-0.2.503 release by hand:

```sh
cd ~/.dotfiles
git fetch --tags origin
git checkout v0.2.502 # version-sync:keep
chezmoi apply
```

### What if the migration script isn't present?

Your checkout predates v0.2.503, so it has no <!-- version-sync:keep -->
`install/migrate/` directory. Two recovery paths:

1. Manually fetch + run the script:

   ```sh
   url=https://raw.githubusercontent.com/sebastienrousseau/dotfiles/v0.2.504/install/migrate/migrate-v0_2-to-v0_2_503.sh # version-sync:keep
   curl -fsSL "$url" | bash
   ```

2. Or update the checkout first (`git -C ~/.dotfiles pull`), then
   re-run `install.sh`, which picks up the script automatically.

## See also

- `docs/operations/RFC_v0_2_503_reorganization.md` — the full RFC.
- `migrate-v0_2-to-v0_2_503.sh` — the migration script source.
- `install.sh`: the upgrade path that runs it.
