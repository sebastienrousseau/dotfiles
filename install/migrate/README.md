# Migration

This directory holds the one-time changes to files chezmoi does not
manage. Each is a script that does nothing once its work is done, run by a
chezmoi hook in `defaults/`: the hooks give the order and the retry, so
there is no migration framework beside them. A new migration is a script
here and a hook there. You should never need to read this unless something
goes wrong.

## State in per-domain directories

`migrate-state-to-domains.sh` moves the dot CLI's state from
`$XDG_STATE_HOME/dotfiles/` to `$XDG_STATE_HOME/dot/<domain>/`, the
layout of ADR-020 N12. `defaults/run_before_migrate-state.sh.tmpl` runs
it before every `chezmoi apply`, the installer's included; once the move
is done, a marker at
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
dot doctor rollback state-layout --dry-run                   # list the moves back
dot doctor rollback state-layout                             # undo them
```

The rollback reverses each move recorded in
`$XDG_STATE_HOME/dot/cli/migrations/state-domains.manifest`, except a
log prepended to another, and removes the marker. Run it with this
release, then downgrade before the next apply, which would move
everything again. `dot doctor` shows the state of the move.

## Tools the dotfiles retired

`dot ai install` registers an AI tool that mise's conf.d does not declare
at its pin with `mise use -g`, which writes it into
`~/.config/mise/config.toml` (earlier releases did this for every tool; a
tool conf.d declares now installs with `mise install` instead). chezmoi does not manage that file, so
a tool that leaves the roster stays declared there, and once its
installer is gone too, `mise install` fails on it.
`retire-mise-tools.sh` unregisters each retired tool it finds there with
`mise unuse -g --no-prune`, leaving the installed files.
`defaults/run_after_33-retire-mise-tools.sh.tmpl` runs it after every
`chezmoi apply`, so when mise is missing or refuses, the next apply tries
again. Retiring a tool that
`mise use -g` may have written means adding it to the list.

## The copy of the shell history

Until 0.2.581 `dot shell history list` kept a copy of the shell history in
`~/.local/share/dotfiles/history.sqlite`. `remove-history-copy.sh` deletes
it: only at that path, only a plain file with our one table and nothing
else in it, and not when `DOTFILES_HISTORY_DB` names it.
`defaults/run_after_34-remove-history-copy.sh.tmpl` runs it after every
`chezmoi apply`. It is not in `.chezmoiremove`, because an apply saves what
that deletes, which would make one more copy.

## ~/Code standards are plain copies

This is for `features.maintainer` only; nobody else gets them.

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
`chezmoi apply` when the script changes or one of those directories appears.

## The v0.2.503 reorganisation <!-- version-sync:keep -->

Its migration and rollback scripts were removed: under `.chezmoiroot` the
migration found nothing to do, and the rollback never worked. chezmoi
leaves a deployed file in place when its source entry moves, so a checkout
from before the reorganisation needs only `dot config update`.
`$XDG_STATE_HOME/dotfiles/v0_2_503-migration/`, the old script's log, can
be deleted.

## See also

- `docs/operations/RFC_v0_2_503_reorganization.md`: the RFC of that reorganisation.
