# `lib/dot/` — Framework Library

Shared bash library sourced by the top-level dispatcher (`bin/dot`), the
plugins (`plugins/<domain>/dot-<domain>` and `plugins/<domain>/libexec/`)
and the runtime scripts under `scripts/`. Per
`docs/operations/RFC_v0_2_503_reorganization.md` Phase 1, the first of
these files moved here from `scripts/dot/lib/`.

### The plugin SDK (v1)

A plugin reaches the host only through the SDK: `sdk.sh` and the files
marked SDK below. `bin/dot` runs a plugin with `DOT_SDK` set to this
directory and `DOT_DOMAIN` to its domain, and the plugin sources
`"${DOT_SDK:-<fallback>}/<file>"`; the fallback, the same directory reached
from the plugin's own path, is for a plugin run outside `bin/dot`, as in
tests. `tools/ci/check-plugin-imports.py` fails a plugin that sources
anything else outside its own directory, and its baseline
(`tools/ci/plugin-imports-baseline.txt`) is empty: a domain's own
libraries live in its plugin, under `plugins/<domain>/libexec/<module>/`
(the ai, cli, secret and system plugins' among them).

```bash
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
```

A host script (`bin/`, `scripts/`) sources `utils.sh`, which loads the SDK
and adds the host-only helpers.

### Core helpers

| File | Exports |
|------|---------|
| `sdk.sh` (SDK) | `die`, `warn`, `info`, `has_command`, `dot_need_tool`, `validate_name`, `resolve_source_dir`, `require_source_dir`, `resolve_chezmoi_source_dir`, `run_script`, `dotfiles_version`, `dot_command_summary` (from the command table), `dot_ui_command_banner`; also sources `ui.sh`, `platform.sh` and `preflight.sh` |
| `utils.sh` (host) | `sed_in_place`, `check_cmd`, `validate_xdg_path`, `is_help_flag`, `dot_show_help`, `handle_help_flag`; sources `sdk.sh` |
| `ui.sh` (SDK), with `ui-ask.sh`, `ui-steps.sh`, `ui-table.sh` and `ui-progress.sh`, which it loads | `ui_ok`, `ui_warn`, `ui_err` (stderr), `ui_fail` (failed result row, stdout), `ui_info`, `ui_header`, `ui_section`, `ui_table_begin/add/end`, `ui_spinner_*`, `ui_steps_*`, `ui_pick`, `ui_confirm`, `ui_run_cmd` |
| `platform.sh` (SDK) | `dot_platform_id`, `dot_host_os`, `dot_is_wsl`, `dot_path_to_unix`, `dot_path_to_native`, `dot_open_path`, `dot_require_platform` |
| `log.sh` (SDK) | `dot_log` (log.v1 events in `$XDG_STATE_HOME/dot/<domain>/log.jsonl`), `dot_metric`, `dot_log_tail`, `dot_log_prune`, `dot_agent_session_log`, `dot_jsonl_append` (deprecated), `log_info/warn/error/success` shims |
| `agent-runtime.sh` (SDK) | `dot_rt_backend` (herdr-core, else tmux), `dot_rt_start`, `dot_rt_send`, `dot_rt_wait`, `dot_rt_ready`, `dot_rt_open`, `dot_rt_stop`, `dot_rt_list`, `dot_rt_free_name`: named terminals that outlive the shell, for `dot ai start --bg/send/wait` and `dot session` |
| `fleet-hosts.sh` (SDK) | `fleet_hosts_file`, `fleet_hosts`, `fleet_host_check`, `fleet_ssh`: the hosts in `fleet.toml` and the one way to reach them, for `dot fleet apply` and `dot ai`'s fleet commands |
| `whole-file.sh` | `dot_write_whole`: write a file whole or not at all, and never over one that is there |
| `preflight.sh` (SDK) | Consent and prerequisites for commands that change the machine |
| `probe.sh` (SDK) | `dot_probe`: run a query of another tool with a time limit |
| `lock.sh` (SDK) | `dot_lock`: hold a domain's lock (ADR-020 N17); bin/dot takes it for every write or destructive command, and a second run exits 75 or waits `DOT_LOCK_WAIT` seconds |
| `generations.sh` (SDK) | `dot_gen_record_apply`, `dot_gen_rollback`, `dot_gen_list`, `dot_gen_diff`, `dot_gen_restore_file`, `dot_gen_prune`: the files an apply is about to change, saved and put back; the apply hook, `dot config apply` and `init`, `dot doctor rollback` and `restore` all use it |
| `verified-download.sh` (SDK) | Checksum-verified downloads for installer and provisioning scripts |
| `agent-sandbox.sh` (SDK) | `dot_sandbox_flag`, `dot_sandbox_setting`, `dot_sandbox_prepare`: the OS sandbox, on unless turned off, (bubblewrap, `sandbox-exec`) for `dot ai run/start` and `dot agent run`; run by itself, it is the sandbox. macOS profile: `data/agent-sandbox.sb`; the credential stores it hides: `data/agent-sandbox-stores.sh`. Limits: [docs/AI.md](../../docs/AI.md#sandbox) |
| `agent-sandbox-paths.sh` | where the paths of that sandbox are once every symlink is followed; `agent-sandbox.sh` loads it |
| `ai-roster.sh` (SDK) | `ai_roster_bin`, `ai_roster_package`, `ai_roster_login` and the other lookups over the AI roster (`data/ai-roster.sh`, generated from `plugins/ai/roster.toml`), which the ai plugin and `dot doctor` both read |

### Command table and help

| File | Role |
|------|------|
| `names.sh` | Sourced by `bin/dot`: builds and reads the ADR-020 command table (merged from the plugins' route fragments, cached under `$XDG_CACHE_HOME/dot/cli/`) |
| `table-merge.awk` | Merges `data/groups.txt` and the `plugins/*/commands.txt` fragments into the command table |
| `old-names.sh` | Sourced by `names.sh` when an old name is typed: the warning until its last release, then exit 127 with the new spelling |
| `user-commands.sh` | Sourced by `names.sh` for a word the table does not know: an installed module's command, or the deprecated user commands |
| `help.sh` | `dot help` and `--help` rendering from the command table |
| `data/` | `commands.txt` (the bundled command table), `groups.txt`, `routes.txt`, `help-specs.txt`, `help-details.txt`, `commands.json`, `ai-roster.sh` |

### Domain helpers

| File | Used by |
|------|---------|
| `bento.sh` | `_dotfiles_bento_render`, the card `dot top` prints: version, platform, shell, theme and agent mode, read from the machine |
| `doctor-desktop.sh`, `doctor-toolchain.sh` | `scripts/diagnostics/doctor.sh` desktop (niri/DMS) and toolchain health checks |
| `installer-digest.sh` | The README installer SHA-256 for a release: `scripts/verify-release-versions` checks it, `scripts/version-sync.sh` writes it |
| `theme-state.sh`, `theme-plan.sh`, `theme-render.sh`, `theme-transaction.sh` | `bin/dot-theme-sync`: the active theme and manifest, the files a switch owns, their renders, and the transaction around them |
| `theme-desktop.sh`, `theme-macos.sh`, `theme-terminals.sh`, `theme-browsers.sh`, `theme-dms.sh`, `theme-niri.sh`, `theme-nvim.sh` | `bin/dot-theme-sync`'s reload targets |

## Why this directory exists

`scripts/dot/lib/` was the historical location. It moved here for
two reasons:

1. **Distribution shape**. The Homebrew / Scoop / AUR scaffolds in
   `pkg/{brew,scoop,aur}/` need a `lib/` directory at the
   repo root so `bin.install` and `lib.install` map cleanly.
2. **Layout discipline**. Mirrors the Debian/aws-cli convention
   (every top-level dir has a singular purpose): `scripts/` is
   for runtime scripts the CLI invokes, `tools/` for repo-internal
   ops, `lib/` for distributable framework code.

## Adding a new helper

Same `set -euo pipefail`-tolerant, ui_-namespaced contract as the
existing files. After adding `lib/dot/foo.sh`:

1. Source it from the consuming command:

   ```bash
   # shellcheck source=../../../lib/dot/foo.sh
   source "$SCRIPT_DIR/../../../lib/dot/foo.sh"
   ```

2. Document the helper here.
3. Add a unit test under `tests/unit/<domain>/test_<domain>_foo.sh`.

## See also

- `../../docs/STRUCTURE.md` — top-level repo map.
- `scripts/README.md` — `scripts/` subtree (the runtime scripts).
- `docs/operations/RFC_v0_2_503_reorganization.md` — full reorg plan.
