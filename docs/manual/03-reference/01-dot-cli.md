---
render_with_liquid: false
---

# Reference: The `dot` CLI

Command reference for the common `dot` commands, their flags and their exit codes. The complete, current list is always `dot help all`; `dot help --json` prints the same catalog as JSON, and `dot <domain> <verb> --help` shows one command's effect and declared flags.

## Invocation

```
dot <domain> [object] <verb> [args]
```

With no arguments, `dot` prints the overview (same as `dot help`). A domain on its own (`dot doctor`, `dot fleet`) runs that domain's default; `dot help <domain>` lists its commands.

## Global Flags

| Flag | Purpose |
|:---|:---|
| `-h`, `--help` | Show help for the command (or the overview if no command is given) |
| `-V`, `--version` | Print `dot` and its version on one line, then exit. `dot version` also shows the logo |

These work with every command. Write them after it, as in `dot doctor --plain`:

| Flag | Purpose |
|:---|:---|
| `-v`, `--verbose` | Write more to the local log. Some commands also show more on the screen; their `--help` says so |
| `-q`, `--quiet` | Show the result only: no logo and no progress |
| `--plain` | Show plain text: no colour, no boxes, no list to pick from |
| `--no-color` | Show no colour. `NO_COLOR=1` does the same for every command you run |
| `--no-motion` | Show nothing that moves |

What follows the first word of `dot agent run` or `dot ai run`, or a `--`, belongs to the program that is started, and is not read as one of these.

There is no global `--json`: JSON output is a per-command flag (`dot doctor check --json`, `dot mcp check --json`, `dot attest show --json`), listed by that command's `--help`.

Errors that any command can raise, such as an unknown option or a held lock, end their first line with an id such as `[dot.cli.E0004]`. Scripts can rely on it: see [Error ids](../../reference/ERRORS.md).

## Start Here

### `dot sync` / `dot apply`

Apply the tracked configuration to the machine. `dot apply` is short for `dot config apply`, and `dot sync` for `dot config sync`.

```
dot apply [<chezmoi apply flags>]
dot sync [--pull|--check] [<chezmoi apply flags>]
```

| Form | Effect |
|:---|:---|
| `dot apply` | Run `chezmoi apply` with the repo's diagnostics, then the post-apply repairs and cache prewarm |
| `dot sync` | Same as `dot apply` |
| `dot sync --pull` | Pull the source first, then apply (same as `dot config update`) |
| `dot sync --check` | Preview only (same as `dot diff`) |

Other arguments go to `chezmoi apply`, so `--dry-run`/`-n` and `--verbose`/`-v` are chezmoi's own flags. Apply runs unattended (`--force`) by default; set `DOTFILES_INTERACTIVE_APPLY=1` to get chezmoi's overwrite prompts back.

Exit codes: 0 (applied, or another apply was already running), 1 (`chezmoi apply` failed).

### `dot doctor`

Check the environment and surface issues. Bare `dot doctor` runs the full check, the same as `dot doctor check`.

```
dot doctor check [--heal|-H] [--score|-s] [--json|-j] [--ai|-A]
dot doctor status [--json|-j] [--fix|-f] [--force|-F]
```

| Flag | Effect |
|:---|:---|
| `--heal`, `-H` | Run the repair instead of the check (same as `dot doctor fix`) |
| `--score`, `-s` | Show the scorecard (same as `dot doctor score show`) |
| `--json`, `-j` | Print a JSON summary |
| `--ai`, `-A` | Include AI diagnostics |

`dot doctor status` is the shorter health dashboard; its `--fix` and `--force` apply common fixes.

Exit codes for `dot doctor check`: 0 (healthy, warnings included), 1 (one or more errors).

### `dot help tour`

Interactive guided tour (built on `gum`) of the shell, diagnostics, secrets, security, themes, projects and linting.

### `dot help [<command>]`

Show the overview (no arg) or detailed help for a specific command.

## Daily Use

### `dot status` / `dot diff`

Show local drift or preview pending changes (`dot config status`, `dot config diff`).

```
dot status            # list changed managed files
dot diff [<path>]     # show unified diff (all or one path)
```

### `dot edit`

Open the source directory in `$EDITOR` (falling back to `nvim`, then `vim`). Short for `dot config edit`.

`dot edit ~/.zshenv` opens the source of that one file; an encrypted file is decrypted for the editor and encrypted again when you close it. Run `dot apply` afterwards. A file that is not managed yet is refused: start with `dot config add <file>`.

### `dot system update`

Update the dotfiles, your mise tools and, if you agree, your system packages.

```
dot system update [--yes] [--globals]
```

Every question is asked before anything runs:

1. If mise is missing, `dot system update` offers to install it (through Homebrew
   when present, otherwise the pinned mise release, verified against its
   published checksums, into `~/.local/bin`).
2. If a system package manager is found (Homebrew, apt, dnf or pacman), it
   asks whether to upgrade system packages too. apt, dnf and pacman ask for
   your sudo password once, up front. Homebrew asks only when an outdated
   cask may need it (a cask installed from a `.pkg`); with no terminal to
   ask, it names those casks and upgrades everything else.

Then it runs, as tracked steps: the dotfiles (pull, [check who signed
them](../../security/UPDATE_VERIFICATION.md), apply),
`mise install` and `mise upgrade` (plus `mise self-update` for a mise that
`dot` installed), the Neovim plugin sync, and the system-package upgrade you
agreed to. A step that cannot run is shown as skipped with the reason.

The answer to every question is **no** unless you say yes. `--yes` (or
`DOTFILES_YES=1`) answers yes to all of them; with no terminal to ask (a pipe,
cron, CI) and no `--yes`, `dot system update` installs nothing extra and says so.
`--globals` also upgrades pipx venvs. Global npm and cargo tools are not
floated: they are exact pins (`npm:` in mise's conf.d, `[rust_tools]`).

### `dot config update`

Pull the source, [check who signed it](../../security/UPDATE_VERIFICATION.md) and apply the dotfiles only, without the tool and package steps of `dot system update`.

### `dot config save`

Create an AI-assisted conventional commit from staged changes.

```
dot config save [--provider|-p <name>] [--edit|-e]
```

Runs `git-ai-commit`, which picks the first available AI CLI (claude, agy, sgpt, aider or ollama) unless `--provider` or `GIT_AI_PROVIDER` names one.

### `dot help <term>`

Find commands by keyword.

```
dot help theme      # lists all theme-related commands
dot help secret     # lists all secret-related commands
```

## Inspect & Repair

### `dot doctor fix`

Auto-repair missing tools, chezmoi drift, broken symlinks, and critical files.

```
dot doctor fix [--dry-run|-n] [--force|-f]
```

`DOTFILES_NONINTERACTIVE=1` skips the prompts, like `--force`. Exit codes: 0 (nothing to repair, or every attempted repair worked), 1 (a repair failed: an install, `chezmoi apply`, or removing a broken symlink). See [Self-Healing concept](../01-concepts/05-self-healing.md).

### `dot doctor rollback`

Put back the files the last apply changed, exactly as they were. Every full apply saves them first, whichever command starts it. The backups are in `~/.local/share/dotfiles/backups/`, readable only by you; the newest 10 are kept (`DOTFILES_MAX_BACKUPS`). [Self-Healing: Rollback](../01-concepts/05-self-healing.md#rollback) says what is and is not covered.

```
dot doctor rollback                    # go back to before the last apply
dot doctor rollback rollback-to <n>    # go back to backup #n of the status list
dot doctor rollback status             # current state and numbered backups
dot doctor rollback backup             # back up the main shell, editor and git files now
dot doctor rollback restore <file>     # put back one file from the newest backup that has it
dot doctor rollback git-reset          # reset the source to the last tag and apply it
dot doctor rollback state-layout       # before a downgrade: put dot's state back in one directory
dot doctor rollback clean              # delete all but the newest 10 backups
```

Options (anywhere on the line): `--force`/`-f` does not ask first, `--dry-run`/`-n` shows what would change, `--verbose`/`-v` names each path. Exit code 1 means a path could not be put back, or a backup is damaged and nothing was changed; 75 means another apply or rollback is running and nothing ran.

`dot doctor restore --latest` does the same as `dot doctor rollback --force`; `dot doctor restore --git <ref>` applies another version of the source after saving what that changes. `dot doctor backup` is something else: it archives directories to a `.tgz` under `~/.backups` (`DOTFILES_BACKUP_DIR` overrides), which you unpack with `tar`.

### Chaos test

Simulate corruption to test self-healing. **Destructive.** Use only in ephemeral environments. It is a script, not a `dot` command (`dot chaos` exits 127 from 0.2.538):

```
bash scripts/ops/chaos.sh --force
```

Without `--force` it only prints a warning. With it, it deletes `~/.config/starship.toml`, `~/.zshrc` and `~/.config/alacritty/alacritty.toml`, creates a broken symlink at `~/.config/broken_symlink_test`, and points `PATH` at `/bin` for that process. Recover with `dot doctor fix`.

### `dot attest`

Workstation attestation: an unsigned JSON record of the dotfiles version, platform, signing setup, MCP posture and agent mode (see [Trust Model](../01-concepts/02-trust-model.md)).

```
dot attest show [--json|-j]                  # print it; without --json also write the default file
dot attest export [<file>] [flags]           # write it to <file>, or to the default file
dot attest verify [<file>] [--json|-j] [--max-age|-a <secs>]  # verify <file>, or a fresh record
```

Bare `dot attest` is `dot attest show`. Default file: `~/.local/state/dot/attest/attestations/workstation-attestation.json`. `dot attest show --fleet-store|-F <dir>` (or `DOTFILES_FLEET_STORE`) also writes the record to `<dir>/<fleet-id>/<hostname>/`, with `--fleet-id|-I <id>` (default `default`). `dot attest export` takes the same flags after the optional file (`dot attest export --fleet-store <dir>` writes the default file and the store). A missing option value, an unknown option or a stray word exits 2.

### `dot config check`

Lint the shell scripts in the source (shellcheck, then `shfmt -i 2 -ci`).

```
dot config check [--check|-c | --fix|-f]
```

`--fix` rewrites the files shfmt would reformat.

## Performance

### `dot doctor perf show`

Quick performance snapshot.

```
dot doctor perf show [--json|-j] [--profile|-p] [--runs|-r <n>] [--target|-t <ms>]
```

### `dot shell update`

Regenerate shell caches for faster startup.

### `dot doctor score show`

Show the scorecard: health, security and performance scores out of 100, plus the count of drifted files. It exits 1 when any score has warnings.

### `dot doctor metric list`

Show recent observability metrics: the `metric` events of every domain's log, `~/.local/state/dot/<domain>/log.jsonl` (default 20; `dot doctor metric list <n>` for more).

### `dot doctor perf --ready`

Measure heavy-layer (nvm, rbenv, direnv) readiness time.

## AI & Agents

### `dot ai`

Work with coding agents. Bare `dot ai` opens a screen of threads, each a
conversation with an agent in a folder ([AI.md](../../AI.md));
`dot ai run` runs a one-shot; `dot ai gateway serve` gives any
Anthropic/OpenAI-protocol tool a local Claude endpoint on your Anthropic API
key (`ANTHROPIC_API_KEY` or `dot secret`). Running the tools on your Claude
subscription is an explicit opt-in, `DOT_AI_GATEWAY_SUBSCRIPTION=1`, which
prints Anthropic's terms on every start ([AI.md](../../AI.md)).

```
dot ai                               # open the screen of threads
dot ai run "fix the auth bug"        # one-shot on Claude
dot ai run codex "add tests"         # one-shot on a named tool
dot ai start [tool]                  # interactive session
dot ai list                          # installed agents
dot ai install [all|native|<tool>]   # install fleet tools (native: those that need no mise)
dot ai gateway serve [stop|status|logs|setup]  # local Claude gateway (start also routes the fleet)
dot ai gateway show [--json]         # the gateway's requests, tokens and cost
dot ai gateway export [--output F] [--since DATE] [--json]  # its usage log as OpenTelemetry spans
dot ai inventory show [--json]       # agents, versions, pins, sign-in, hooks and drift
dot ai cost show [--by day] [--json]  # what agent sessions cost
dot ai policy show [--agent A]       # the AI policy rules in force
dot ai policy check [--policy FILE]  # validate the AI policy, name the active mode
dot ai login [tool]                  # authenticate
dot ai check [--on <host>]           # health-check fleet + gateway, here or on a host
dot ai status [--fleet] [--json]     # each agent session of the last 24 h, here or fleet-wide
dot ai status --watch                # follow agents' states; notify when one is blocked
dot ai status --watch service on|off|status  # keep that running from login (opt-in)
dot ai start --bg <tool> [task]      # in a terminal of its own; --name N, --cwd DIR
dot ai run codex "..."               # in the OS sandbox (start too); --no-sandbox without, --no-network cuts the network
dot ai send <name> <text>            # give that agent more work
dot ai wait [<name>] [--timeout S]   # until it stops working (default 180 s)
```

`dot ai start --bg` starts an agent in a terminal that outlives the shell: on herdr-core (`dot ai install hc`) when it is installed, else in a detached tmux session. It is named `<tool>-<n>` unless `--name` says otherwise; with a task, it waits up to 30 seconds for the agent's first report, then types the task in. `dot ai send` types more text and submits it.

`dot ai wait` returns once the agent stops working (idle, blocked on a question or a permission, an error, or its exit) and prints `name: state`; it exits 124 when the agent still works after the timeout, leaving it running. With no name it waits for every agent started with `--bg` (on herdr-core, the children of the terminal it runs in). On tmux, wait follows the state each agent's hook records with its pane, so an agent without hooks counts as working until the timeout. `dot session open <name>` takes over its terminal. `dot ai delegate` is retired onto these.

`dot ai status` reads the state file each agent's hook writes (`dot cli hook install` wires the hooks), so it needs nothing running: one row per session heard from in the last 24 hours (agent, state, time, session), newest first, with ended sessions left out. With `dot-ai-tui` installed, a COST column gives each session's cost from `dot ai cost show` (`-` when none is known). `--json` prints the `agent-event.v1` records, one per line; `dot ai cost show --by session --json` has the costs.

`--fleet` asks every host in `fleet.toml` at once over SSH (5 s to connect each) and adds a HOST column; a host that does not answer is named with the reason, and the command exits 1. With `--json` it prints one `ai/fleet-status.v1` line per host ([schema](../../../schemas/cli/ai-fleet-status.v1.schema.json)), this machine first. `dot ai check --on <host>` runs `dot ai check` on one of them. Earlier, `dot ai status` was a deprecated name for `dot ai tools` (now `dot ai list`).

`dot ai status --watch` runs in a terminal of its own (press Ctrl-C to stop it). It listens on the socket the hooks send to, starts from the state files, prints a line each time an agent's state changes, and posts a desktop notification when a session becomes blocked on a permission prompt or a question, at most once per session every 30 seconds. It is part of `dot-ai-tui`, which an apply installs unless `DOTFILES_AI=0`; only one runs at a time, and the hooks never start it.

`dot ai status --watch service on` keeps it running from login instead: a launchd agent on macOS (`~/Library/LaunchAgents/com.sebastienrousseau.dot-ai-watch.plist`, logging to `~/.local/state/dot/ai/watch.log`) or a systemd user service on Linux (`dot-ai-watch.service`). It is restarted when it fails and stays down after a clean exit; `off` unloads and deletes it, and `status` says whether it is loaded.

Add `--style <name>` (architect, hardener, refactor) to `dot ai run` to steer a prompt.
The top-level forms (`dot cl`, `dot claude`, `dot ai-setup`, `dot ai-query`) were removed in 0.2.538 and exit 127. A few old words of `dot ai` (`chat`, `serve`, `watch`, `dashboard`, `dash`, `proxy`, `local`) still run, name the new command, and stop working in 0.2.582. <!-- version-sync:keep --> See [AI.md](../../AI.md) for the full guide.

### `dot session`

```bash
dot session                          # pick a session and open it (select)
dot session list                     # the live ones
dot session new <name> [--cwd DIR] [command...]   # start one, detached
dot session open <name>              # put this terminal on it
dot session stop <name>              # end its program, and forget it
dot session restore [<name>]         # start again those a crash or reboot ended (asks; --yes)
```

Sessions are the terminals `dot ai start --bg` runs agents in: herdr-core's when it is installed (`hc ls`, `hc attach`, `hc kill`), else tmux sessions. `new` starts the shell when no command is given, and keeps the folder and the command (readable by you only) for `restore`; an agent's session is not kept.

### `dot mcp`

Inspect MCP policy and registry, or run the MCP server.

```
dot mcp check [--strict|-s] [--json|-j]   # audit (bare 'dot mcp' does the same)
dot mcp list                              # show the tracked MCP server registry
dot mcp serve                             # run the stdio MCP server
```

With `--strict`, policy warnings count as errors. Exit code 1 when errors are found.

#### `dot mcp serve`

Runs the Model Context Protocol server described by
`.well-known/mcp/server-card.json`: JSON-RPC 2.0 over newline-delimited
frames on stdin/stdout, with stderr reserved for logs. It is meant to be
launched by an MCP client, not typed at a prompt:

```json
{ "mcpServers": { "dotfiles": { "command": "dot", "args": ["mcp", "serve"] } } }
```

It serves four read-only tools (`mcp-doctor`, `agent-mode`,
`workstation-attestation` and `fleet-status`, each a fixed `dot` argument
vector run without a shell) and five resources (the MCP policy, the MCP
registry, the agent profiles and both discovery cards). Mutating paths
(`dot agent mode set`, `dot attest export`) are deliberately not exposed: a
client cannot change this workstation through the server.

The binary is `~/.local/bin/dot-mcp`, built by chezmoi from
[`defaults/dot_local/share/dot-mcp`](../../../defaults/dot_local/share/dot-mcp/README.md);
when it is missing and a Go toolchain is present, `dot mcp serve` builds
it on demand into the user cache.

### `dot agent mode`

Show or set the agent mode.

```
dot agent status            # current mode and its approval, filesystem, network and MCP settings
dot agent mode list         # list all modes
dot agent mode show <mode>  # one mode in detail
dot agent mode set plan     # switch to the plan mode
dot agent mode set plan --no-sandbox  # and run agents without the OS sandbox from now on (--sandbox undoes it)
```

The modes are `ask` (the default), `plan`, `apply` and `audit`, defined in `defaults/dot_config/dotfiles/agent-profiles.json`. They are separate from the `dot ai run --style` prompt patterns (`architect`, `hardener`, `refactor`) in `defaults/dot_config/ai/patterns/`.

### `dot agent`

Agent metadata, logs, checkpoints, incident mode, skills and the AI bill of materials.

```
dot agent status              # current agent state
dot agent suspend --all       # pause every running agent and what it started (or name them; --dry-run)
dot agent resume              # let the paused ones go on
dot agent budget show [--json]  # the AI policy's budgets and what is spent of them
dot agent skill install <folder>  # one skill for Claude Code, Codex, Copilot and OpenCode (--dry-run, --force)
dot agent skill list [--json]   # your skills, and which agents read each
dot agent skill check [--json]  # each skill's form, and copies that differ
dot agent export              # the AI bill of materials, as CycloneDX JSON
dot agent log show [<n>]      # last n agent log entries (default 20)
dot agent checkpoint list     # saved checkpoints
dot agent card show           # the agent card (--a2a: the published one)
dot agent card check          # check the agent card against the A2A spec
```

`suspend` writes an evidence folder with metadata only; see [Incident mode](../../AI.md#incident-mode), [Skills](../../AI.md#skills) and [AI bill of materials](../../AI.md#ai-bill-of-materials).

## Configuration

### `dot theme`

Switch terminal and desktop themes. See [Theme Engine](../01-concepts/03-theme-engine.md) and [Theming Guide](../../guides/THEMING.md).

```
dot theme              # interactive picker
dot theme show         # current theme and palette
dot theme set <name>   # switch directly (e.g. dot theme set tahoe-dark)
dot theme toggle       # swap dark and light within the family
dot theme list         # show themes, and where each comes from
dot theme rebuild      # make themes from your own wallpapers
```

`dot theme help` explains these and the other words of the theme switcher. `rebuild` takes `--force` (make every theme again), `--list` (list the images found) and `--dry-run` (say what would be made). It never changes the shipped themes.

### `dot tool`

Show and manage the mise-managed toolchains.

```
dot tool list              # every tool, version and the config file that pins it
dot tool set <tool@version>   # pin a version
dot tool install           # install the configured toolchains
dot tool update            # upgrade toolchains
```

### `dot config profile`

Show or switch the active profile.

```
dot config profile show          # active profile and the [features] flags
dot config profile set laptop    # switch to 'laptop'
```

The profile is the `profile` key in `[data]` of `~/.config/chezmoi/chezmoi.toml` (this host), else in `defaults/.chezmoidata.toml` (the source default); `set` writes this host's value, then `dot apply` renders it. There is no `[profiles.<name>]` table: a profile is a name that templates read as `.profile`.

### `dot secret`

Manage the age-encrypted secrets file (`~/.config/chezmoi/encrypted_secrets.env.age`).

```
dot secret list              # secret names, without values
dot secret show <KEY>        # one secret
dot secret set <KEY> <VALUE> # store one secret
dot secret edit              # open the encrypted secrets file in $EDITOR (via chezmoi edit-encrypted)
dot secret check             # audit secret hygiene
```

`dot secret edit` needs the age key at `~/.config/chezmoi/key.txt` (run `dot secret init` first) and the file that `dot secret new` makes.

## Fleet

### `dot fleet`

Multi-node status, drift, and namespace.

```
dot fleet status [--json]   # this node's fleet status (bare 'dot fleet' does the same)
dot fleet drift show        # check for configuration drift
dot fleet drift show --agents  # each host's agents against their pins, hooks and this machine's AI policy
dot fleet log show          # recent fleet events
dot fleet namespace list    # the active namespace
dot fleet push [user@host]  # push to one host, or to every host like 'apply'
dot fleet apply             # SSH out to every host in fleet.toml: pull, apply, check
dot fleet posture show [--json]             # this machine's checks, control by control
dot fleet posture export [--output <file>]  # the same report, signed with git's SSH signing key
dot fleet posture verify <file> [--signers <file>] [--max-age <secs>] [--json]  # check another machine's
```

`dot fleet posture` reports six controls, each `pass`, `fail` or `unknown` (the check did not run, or gave no answer): `doctor`, `drift`, `commit_signing`, `agent_pins`, `agent_hooks` and `ai_policy`. `show` and `verify` exit 0 when all six pass and 1 otherwise; `verify` exits 2 when it rejects the file, and `export` exits 2 when it cannot sign. What a verified report proves, and what the file reveals, is in [Fleet Architecture](../01-concepts/04-fleet.md#signed-posture-reports).

Fleet hosts are configured in `~/.config/dotfiles/fleet.toml` (`DOTFILES_FLEET_HOSTS` overrides the path). To collect attestations into a shared store, run `dot attest show --fleet-store <dir>` on each host.

### `dot fleet apply`

Push dotfiles state to every host registered in `~/.config/dotfiles/fleet.toml`.

```
dot fleet apply [--host <name>] [--agents | --cmd <shell>] [--dry-run] [--jobs <n>] [--verify-hosts]
```

| Flag | Effect |
|:---|:---|
| `--host <name>` | Apply to a single host only (matches the `[hosts.<name>]` stanza key). |
| `--agents` | Provision each host's agents: `dot config update`, `dot ai install --yes` for each agent in its `agents` list (at the pins in `[ai_tools]`), this machine's `ai-policy.toml` (checked on the host by `dot ai policy check` before it replaces the host's, then 0600), `dot cli hook install`, `dot doctor`. Not with `--cmd`. |
| `--cmd <shell>` | Run a custom command on every host instead of the default `dot config update && dot doctor`. **Warning:** this is arbitrary shell on remote hosts; the value is your trust boundary. |
| `--dry-run`, `-n` | Print the resolved hosts + planned command without opening SSH. |
| `--jobs <n>`, `-j <n>` | Parallelism (default 4). |
| `--verify-hosts` | Refuse to connect unless every target host already has a key in `~/.ssh/known_hosts`. |

Hostnames in `fleet.toml` are validated against `[A-Za-z0-9._@:+/-]+` before fan-out; entries containing other characters abort the apply. First-time SSH connections use `StrictHostKeyChecking=accept-new` (TOFU); pass `--verify-hosts`, or pre-populate `~/.ssh/known_hosts`, if your threat model requires no TOFU window.

Example `fleet.toml`:

```toml
agents = ["claude", "codex"]   # what --agents installs on every host

[hosts.laptop]
ssh     = "user@laptop.local"
profile = "workstation"
agents  = ["claude"]           # this host's own list instead
```

## Agents

### `dot agent context`

Multi-harness AI agent configuration manager. `CLAUDE.md` is canonical; `dot agent context apply` keeps `AGENTS.md` (the cross-harness standard read by Codex / Copilot / Cursor / Windsurf / Amp / Devin) plus `.cursor/rules/dotfiles.mdc` and `.codex/config.toml` in sync.

```
dot agent context show       # show which harnesses are recognised + their target paths
dot agent context check      # exit 0 if AGENTS.md tracks CLAUDE.md; 1 if drifted
dot agent context apply     # regenerate AGENTS.md + 10 harness-specific files
```

Harnesses covered: `AGENTS.md` (canonical cross-harness), Cursor (`.cursor/rules/dotfiles.mdc`), Codex (`.codex/config.toml`), Windsurf (`.windsurf/rules.md`), Zed (`.zed/agent-config.toml`), Roo (`.roo/rules.md`), Cline (`.clinerules`), Aider (`.aider.conf.yml`), Continue (`.continuerc.json`), Jules (`.jules/system.md`), Antigravity (`.agy/AGY.md`).

Edit `CLAUDE.md` first, then run `dot agent context apply`; do not hand-edit `AGENTS.md` or any of the per-harness files. The check subcommand is suitable for pre-commit hooks.

## Registry

### `dot cli`

JSON-indexed module registry. Discover and install reusable dotfile modules from a registry hosted via GitHub Pages (or any HTTPS URL via `dot cli registry set`).

```
dot cli list --available               # list modules in the configured registry
dot cli list --available <query>       # filter modules by keyword
dot cli show <name>                    # full metadata for one module
dot cli install <name> [--yes]         # verify and preview a module; --yes applies it
dot cli remove ai --yes                # switch a part of dot off: its commands, help and completions
dot cli install ai --yes               # switch it on again
dot cli registry show                  # show the active registry URL
dot cli registry set <url>             # override the registry URL (HTTPS-only)
```

`install` and `remove` also take the name of a part that comes with `dot`, such as `ai` or `fleet`. A part that is off has no commands, help or completions, and `dot ai` then says how to bring it back. Its settings and data stay. `cli`, `config` and `ui` cannot be off, because `dot` needs them. The names are in `~/.config/dot/parts-off`, one on a line. With `ai` off, the next `dot apply` also removes the screen of `dot ai`.

Default registry: `https://doc.dotfiles.io/registry.json`. Cache lives under `${XDG_CACHE_HOME:-~/.cache}/dotfiles/registry/`, one `index-v2-<digest>.json` per registry URL, with a 6h TTL. One-off override: `DOTFILES_REGISTRY_URL=<url> dot cli list --available`.

The JSON contract + module-contribution flow live in [`docs/operations/REGISTRY.md`](../../operations/REGISTRY.md).

#### `dot cli hook`

Agents report their state through their own hooks: an agent's hook runs `dot cli hook run`, and `dot cli hook` (`status`) lists what they reported.

```
dot cli hook install [--agent <id>]... [--dry-run]  # wire the hook into each agent's configuration
dot cli hook remove [--agent <id>]... [--dry-run]   # take it out again
dot cli hook run [--agent <id>] [<payload>]  # record one hook event (payload on stdin, or as the argument)
dot cli hook check [--agent <id>]            # check a tool call (on stdin) against the AI policy
dot cli hook [status] [--json]               # each agent session's last state, newest first
```

`install` writes the hook into Claude Code's `~/.claude/settings.json` (every event `run` maps, and `check` on `PreToolUse`), Gemini CLI's `~/.gemini/settings.json` (its agent and session events, and `check` on `BeforeTool`) and Codex's `~/.codex/config.toml` (`notify`) and `~/.codex/hooks.json` (`check` on `PreToolUse`, which Codex runs once trusted in its `/hooks`), for the agents named with `--agent` or, with none, those whose configuration directory exists. The command it writes is the absolute path of `dot`, so an agent started without `~/.local/bin` on its PATH still finds it. Installing again replaces the entry, for example after `dot` moved; everything else in the file stays as it was, and the file keeps its mode. `remove` takes out only the entries `install` wrote. A `settings.json` that is not valid JSON, or a Codex `notify` someone else set, is left untouched and reported, and the command exits 3. Editing these files needs `jq`. `dot doctor` shows an "agent hooks" row naming any configured agent that is not wired, and fails when a hook calls a `dot` that is gone, because the policy check has then stopped. Each update repairs such a hook, and one wired to a single mise version of `dot`, by changing only its path; trust it again in Codex's `/hooks` afterwards. `dot system update` offers `install` once per machine, before its phases start, when an agent lacks the hook.

`run` maps the hook event to the session's state (`running`, `blocked`, `idle`, `error` or `gone`) and writes it as an `agent-event.v1` record ([`schemas/cli/agent-event.v1.schema.json`](../../../schemas/cli/agent-event.v1.schema.json)) to `$XDG_STATE_HOME/dot/cli/agents/<agent>/<session>.json`, mode 0600. If a socket of yours listens at `$XDG_RUNTIME_DIR/dot/agent-events.sock` (`$TMPDIR` on macOS), it also gets the record as a datagram, within 50 ms. The record holds metadata only (the event, the state, the session id and the working directory), never the prompt or any tool input or output. A hook must never get in the agent's way, so `run` prints nothing (`{}` for Gemini CLI, which reads a hook's output as JSON), always exits 0, takes no lock, and ignores a payload whose ids are not plain names. It runs on every prompt, tool call and stop, so `dot` hands `cli hook run` straight to the hook without loading the dispatcher, and the hook forks only `jq` (once) and `mv`; `tools/ci/hook-bench.sh` holds its p95 per event to 30 ms on Linux in CI.

Inside [herdr](https://herdr.dev/core/) (`$HC_TERMINAL_ID` is set), `run` also reports the state to the agent's terminal as an OSC 7501 record, the Program Status Protocol herdr reads: `ESC ] 7501 ; state=<s>[:kind=<k>]:app=<agent> ESC \`. A tool call or prompt is `working`, a permission prompt is `blocked:kind=permission`, a question or other notification is `blocked:kind=question`, a stop is `done`, a new session or the idle prompt is `idle`, a failed stop is `error`, and the end of a session is `clear`. Codex and Gemini CLI get these records; Claude Code 2.1.295 and later reports its own, so it gets none. The hook finds the terminal through `/dev/tty`, or through its nearest ancestor that has one, since Claude Code and Gemini CLI start hooks without a terminal. `DOT_HOOK_OSC7501=1` turns the records on in another terminal that reads them, and `DOT_HOOK_OSC7501=0` turns them off.

`check` decides a tool call by `~/.config/dotfiles/ai-policy.toml` (see [Enforced policy](../../AI.md#enforced-policy) and [ADR-025](../../adr/ADR-025-enforced-ai-policy.md)): it prints the denial in the agent's own form (`permissionDecision` for Claude Code and Codex, `decision` for Gemini CLI) and nothing for an allow (`{}` for Gemini CLI), and always exits 0. With no policy file it allows at once; with one, `dot-policy` decides, and a missing or failing `dot-policy` denies. It takes the same fast path as `run`.

The agent is `claude` unless `--agent` names another roster id. Claude Code and Gemini CLI send `hook_event_name` and `session_id` on stdin; Codex's `notify` passes `{"type":"agent-turn-complete","thread-id":...}` as the argument. `install` writes entries like this one, in Claude Code's `settings.json`:

```json
{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "dot cli hook run" } ] } ] } }
```

## Reference

### `dot version`

Show the installed version and the source directory.

```
dot version
```

### `dot help --manual`

Open or download the manual in multiple formats.

```
dot help --manual                     # open the HTML manual in the browser
dot help --manual pdf                 # download + open PDF
dot help --manual text                # pipe ASCII text to pager
dot help --manual download <format>   # save to current directory
dot help --manual --offline           # use the copy in ~/.local/share/dotfiles/manual/
dot help --manual --local             # use a local build in _build/manual/
```

Formats: `html`, `html-multi`, `pdf`, `epub`, `text`, `markdown`. Downloads are cached in `~/.cache/dotfiles/manual/` and fetched again after 7 days.

### `dot config add <path>`

Import a file into chezmoi's source directory. Arguments go to `chezmoi add`.

```
dot config add ~/.somefile                    # plaintext
dot config add --encrypt ~/.somefile          # encrypted with Age
dot config add --template ~/.somefile         # templatize
```

### `dot cd`

Print the source directory path (short for `dot config path show`). Useful for `cd $(dot cd)`.

### `dot config export`

Create an offline portable archive.

```
dot config export            # writes ~/Downloads/dotfiles_offline_bundle_<timestamp>.tar.zst
dot config export <dir>      # writes the bundle into <dir>
```

The bundle holds `~/.dotfiles`, `~/.config/chezmoi` and `~/.local/share/mise` (plus the Nix store when `DOTFILES_BUNDLE_NIX=1`). It leaves out the age key (any file in `~/.config/chezmoi` with an `AGE-SECRET-KEY` line) and names it, for you to copy separately. It needs `tar` and `zstd`. To restore on another machine, unpack it with `tar --zstd -xf <bundle> -P`, then run `cd ~/.dotfiles && ./install.sh --force`.

`dot config import <bundle> [--yes|-y]` restores a bundle on a machine that already has `dot`: it names the paths it will overwrite and asks first (`--yes` skips the question, and without a terminal it restores nothing). It refuses a file that is not a `dot config export` bundle, or one holding anything outside the checkout (`$DOTFILES_DIR`, else `~/.dotfiles`), `~/.config/chezmoi` and `~/.local/share/mise` of the current home (so a bundle made under another home, or with the Nix store, is refused: unpack those with `tar`).

### `dot tool list --packages`

Show installed packages and package managers.

```
dot tool list --packages
```

Each query has a time limit (`DOTFILES_PACKAGES_TIMEOUT`, 10 seconds by
default). A package manager that does not answer in time shows `timed out`
and the rest are still listed.

## Environment Variables

| Variable | Purpose |
|:---|:---|
| `DOTFILES_NONINTERACTIVE=1` | Skip interactive prompts |
| `DOTFILES_YES=1` | Answer yes to `dot system update` and `dot ai install` questions |
| `DOTFILES_INTERACTIVE_APPLY=1` | Bring back chezmoi's overwrite prompts during `dot apply` |
| `DOTFILES_WALLPAPER_DIR` | Override `~/Pictures/Wallpapers/` |
| `DOTFILES_DEBUG=1` | Print timing info during zsh init |

See [Environment Reference](03-environment.md) for the full list.

## Exit Codes

| Code | Meaning |
|:---|:---|
| 0 | Success |
| 1 | The command ran and found errors or failed |
| 2 | Usage error (a missing option value or an unknown option, where the command checks) |
| 75 | Another `dot` command in the same domain holds its lock (`$XDG_STATE_HOME/dot/<domain>/lock`), so nothing ran; the message names its PID. Set `DOT_LOCK_WAIT=<seconds>` to wait for it instead. An apply and `dot doctor rollback` also exit 75, after 30 seconds, when the other one is running |
| 127 | Unknown, removed or not-yet-built (planned) command |

## See Also

- [Configuration Files Reference](02-config-files.md)
- [Environment Reference](03-environment.md)
- [Template Variables](04-templates.md)
- [Feature Flags](05-feature-flags.md)
