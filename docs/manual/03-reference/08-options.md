---
render_with_liquid: false
---

# Reference: Options

Every option of every `dot` command.

`dot help <command>` shows the options of one command.

These work with every command:

| Option | What it does |
|:---|:---|
| `--quiet`, `-q` | Leaves out the banner, spinners and progress notes |
| `--plain` | Prints plain tables instead of boxes |
| `--no-color` | Prints without colours |
| `--no-motion` | Stops spinners and other moving parts |
| `--help`, `-h` | Shows the help of the command |

## Options of each command

<!-- BEGIN GENERATED: tools/docs/gen_settings.py -->
<!-- Do not edit: change docs/settings.toml or the code, then run `make generate`. -->

| Command | Option | What it does |
|:---|:---|:---|
| `dot agent run` | `--sandbox` | In the OS sandbox, writing only here (the default) |
| `dot agent run` | `--no-sandbox` | Without the sandbox: it can reach what you can |
| `dot agent run` | `--no-network` | In the sandbox, with the network cut |
| `dot agent suspend` | `--all` | Every agent of yours, not only those named by PID or name |
| `dot agent suspend` | `--dry-run`, `-n` | List the agents and pause none |
| `dot agent resume` | `--dry-run`, `-n` | List the agents and resume none |
| `dot agent mode set` | `--sandbox` | Run agents in the OS sandbox again |
| `dot agent mode set` | `--no-sandbox` | Run agents without the sandbox from now on |
| `dot agent card show` | `--json`, `-j` | Print the card as JSON |
| `dot agent card show` | `--a2a` | The published A2A card (.well-known/agent-card.json) instead |
| `dot agent policy show` | `--no-network` | With the network cut |
| `dot agent budget show` | `--json` | Print them as JSON (agent/budget.v1) |
| `dot agent skill list` | `--json` | Print them as JSON (agent/skills.v1) |
| `dot agent skill check` | `--json` | Print them as JSON (agent/skills.v1) |
| `dot agent skill install` | `--force` | Replace a different skill of that name |
| `dot agent skill install` | `--dry-run`, `-n` | Say what would be copied and copy nothing |
| `dot agent mode run` | `--sandbox` | Run it inside the sandbox |
| `dot agent mode run` | `--no-sandbox` | Run it without the sandbox |
| `dot agent mode run` | `--no-network` | Give it no network (in the sandbox) |
| `dot agent card check` | `--json`, `-j` | Print the result as JSON |
| `dot agent card check` | `--strict`, `-s` | Fail on a warning too |
| `dot ai open` | `--json` | Print each agent's state instead (cli/agent-event.v1) |
| `dot ai open` | `--continue`, `-c` | At the latest thread of this folder |
| `dot ai open` | `--resume`, `-r` | At the list of all threads |
| `dot ai install` | `--yes`, `-y` | Install what is missing without asking |
| `dot ai update` | `--check` | List the pins with a newer release; change nothing |
| `dot ai update` | `--yes`, `-y` | Update every installed AI tool without asking |
| `dot ai start` | `--bg` | In its own terminal (herdr-core or tmux) |
| `dot ai start` | `--name <name>` | With --bg: its name (default: docs/SESSIONS.md) |
| `dot ai start` | `--role <role>` | What it does here, as in CLA-dotfiles-review |
| `dot ai start` | `--cwd <dir>` | With --bg: the directory it starts in |
| `dot ai start` | `--sandbox` | In the OS sandbox, writing only here (the default) |
| `dot ai start` | `--no-sandbox` | Without the sandbox: it can reach what you can |
| `dot ai start` | `--no-network` | In the sandbox, with the network cut |
| `dot ai run` | `--style <pattern>`, `-p` | Steering pattern (--pattern is the old name) |
| `dot ai run` | `--sandbox` | In the OS sandbox, writing only here (the default) |
| `dot ai run` | `--no-sandbox` | Without the sandbox: it can reach what you can |
| `dot ai run` | `--no-network` | In the sandbox, with the network cut |
| `dot ai check` | `--on <host>` | Run the check on a host in fleet.toml |
| `dot ai cost show` | `--by <group>` | Group by agent, host, day, model or session (default agent) |
| `dot ai cost show` | `--session <id>` | One session (an id or a unique prefix), by model |
| `dot ai cost show` | `--runs` | How the logged runs went, and the latest that failed |
| `dot ai cost show` | `--days <n>` | Today and the days before it (default 30) |
| `dot ai cost show` | `--since <n>` | The same as --days |
| `dot ai cost show` | `--json` | Print the report as JSON |
| `dot ai gateway show` | `--json` | Print the usage report as JSON |
| `dot ai gateway export` | `--output <file>`, `-o` | Write here (default standard output) |
| `dot ai gateway export` | `--since <date>` | Only requests from this day on (UTC) |
| `dot ai gateway export` | `--json` | Describe the file written, as JSON |
| `dot ai inventory show` | `--json` | Print the inventory as JSON |
| `dot ai policy show` | `--agent <name>` | Agent whose rules to show (default claude) |
| `dot ai policy show` | `--mode <name>` | Mode to show (default the active one) |
| `dot ai policy show` | `--policy <file>` | Policy file (default ~/.config/dotfiles/ai-policy.toml) |
| `dot ai policy check` | `--policy <file>` | Policy file (default ~/.config/dotfiles/ai-policy.toml) |
| `dot ai pattern export` | `--hc` | To ~/.config/herdr-core/templates (required) |
| `dot ai pattern export` | `--agent <name>` | Agent the template runs (default claude) |
| `dot ai status` | `--fleet` | On every host of fleet.toml too |
| `dot ai status` | `--watch` | Follow the states; notify when an agent is blocked |
| `dot ai status` | `--json` | Print cli/agent-event.v1 (ai/fleet-status.v1 with --fleet) |
| `dot ai wait` | `--timeout <seconds>` | Stop waiting after this long (default 180) |
| `dot attest show` | `--json`, `-j` | Print JSON |
| `dot attest show` | `--write <file>`, `-w` | Write the attestation to a file |
| `dot attest show` | `--max-age <seconds>`, `-a` | Refuse a stored attestation older than this |
| `dot attest show` | `--verify` | Check the stored attestation instead of making one |
| `dot attest show` | `--fleet-store <directory>`, `-F` | Write it to the fleet store |
| `dot attest show` | `--fleet-id <name>`, `-I` | Name of this host in the fleet store |
| `dot attest export` | `--json`, `-j` | Print it as JSON too |
| `dot attest export` | `--fleet-store <directory>`, `-F` | Write it to the fleet store |
| `dot attest export` | `--fleet-id <name>`, `-I` | Name of this host in the fleet store |
| `dot attest verify` | `--json`, `-j` | Print the result as JSON |
| `dot attest verify` | `--max-age <seconds>`, `-a` | Refuse an attestation older than this |
| `dot cli install` | `--yes`, `-y` | Install it (without it, only preview) |
| `dot cli install` | `--dry-run`, `-n` | Only preview (the default) |
| `dot cli update` | `--yes`, `-y` | Update (without it, only preview) |
| `dot cli update` | `--dry-run`, `-n` | Only preview (the default) |
| `dot cli remove` | `--yes`, `-y` | Remove it (without it, only preview) |
| `dot cli remove` | `--dry-run`, `-n` | Only preview (the default) |
| `dot cli new` | `--lang <language>` | bash (the default), go or rust |
| `dot cli new` | `--dir <checkout>` | The dotfiles checkout it joins |
| `dot cli hook status` | `--json` | Print the sessions as cli/agent-event.v1 |
| `dot cli hook status` | `--live` | Only the sessions of the last 24 hours |
| `dot cli hook status` | `--costs <file>` | Add what each session cost, from this table |
| `dot cli hook status` | `--unwired` | Name the agents that do not report to dot yet |
| `dot cli hook status` | `--broken` | Name the agents whose hook calls a dot that is gone |
| `dot cli hook install` | `--agent <name>` | Only for this agent |
| `dot cli hook install` | `--dry-run`, `-n` | Print the change and make none |
| `dot cli hook remove` | `--agent <name>` | Only for this agent |
| `dot cli hook remove` | `--dry-run`, `-n` | Print the change and make none |
| `dot config sync` | `--check`, `-c` | Say what would change and change nothing |
| `dot config sync` | `--pull` | Fetch the newest commit first |
| `dot config update` | `--async` | Update in the background |
| `dot config update` | `--dry-run`, `-n` | Say what would change and change nothing |
| `dot config save` | `--provider <name>`, `-p` | The agent that writes the message |
| `dot config save` | `--edit`, `-e` | Open the message in the editor first |
| `dot config init` | `--dry-run`, `-n` | Say what would be done and do nothing |
| `dot config init` | `--yes`, `-y` | Ask no question |
| `dot config init` | `--no-apply` | Fetch the source and apply nothing |
| `dot config init` | `--force`, `-f` | Replace a source that is already there |
| `dot config check` | `--check`, `-c` | Check only |
| `dot config check` | `--fix`, `-f` | Apply safe fixes |
| `dot config uninstall` | `--force`, `-f` | Ask no question |
| `dot config profile show` | `--json`, `-j` | Print the profile and feature flags as JSON |
| `dot config import` | `--yes`, `-y` | Restore without asking |
| `dot doctor status` | `--json`, `-j` | Print a JSON summary |
| `dot doctor status` | `--fix`, `-f` | Apply common fixes |
| `dot doctor status` | `--force`, `-F` | Apply fixes without prompts |
| `dot doctor check` | `--heal`, `-H` | Repair common issues |
| `dot doctor check` | `--score`, `-s` | Show the score |
| `dot doctor check` | `--json`, `-j` | Print a JSON summary |
| `dot doctor check` | `--ai`, `-A` | Include AI diagnostics |
| `dot doctor check` | `--audit`, `-a` | Run the health checks in full |
| `dot doctor check` | `--smoke`, `-m` | Run the smoke test |
| `dot doctor check` | `--drift`, `-d` | Show drift from the source |
| `dot doctor check` | `--benchmark`, `-b` | Measure the startup time |
| `dot doctor check` | `--dry-run`, `-n` | With --heal: say what would be repaired |
| `dot doctor check` | `--force`, `-f` | With --heal: repair without asking |
| `dot doctor fix` | `--dry-run`, `-n` | Say what would be repaired and repair nothing |
| `dot doctor fix` | `--force`, `-f` | Repair without asking |
| `dot doctor restore` | `--list`, `-l` | List available backups |
| `dot doctor restore` | `--latest`, `-L` | Restore the latest backup |
| `dot doctor restore` | `--git <ref>`, `-g` | Restore from a git ref |
| `dot doctor restore` | `--diff <ref>`, `-d` | Show a diff for a git ref |
| `dot doctor restore` | `--dry-run`, `-n` | Preview the restore |
| `dot doctor rollback` | `--force`, `-f` | Do not ask first |
| `dot doctor rollback` | `--dry-run`, `-n` | Show what would change, and change nothing |
| `dot doctor rollback` | `--verbose`, `-v` | Show each path |
| `dot doctor score show` | `--json`, `-j` | Print the score as JSON |
| `dot doctor snapshot list` | `--json` | Print the result as JSON with a versioned schema |
| `dot doctor snapshot new` | `--baseline`, `-b` | Capture the baseline snapshot |
| `dot doctor snapshot new` | `--force`, `-f` | Overwrite an existing snapshot |
| `dot doctor perf show` | `--json`, `-j` | Print JSON |
| `dot doctor perf show` | `--profile`, `-p` | Include profile output |
| `dot doctor perf show` | `--runs <count>`, `-r` | Number of runs |
| `dot doctor perf show` | `--target <ms>`, `-t` | Timing target in milliseconds |
| `dot doctor perf show` | `--shell <name>`, `-s` | The shell to measure |
| `dot doctor perf show` | `--by-tool` | Show what each tool costs |
| `dot doctor perf show` | `--baseline` | Record these times as the baseline |
| `dot doctor perf show` | `--no-baseline-check` | Do not compare with a baseline |
| `dot doctor perf show` | `--reset` | Forget the recorded measurements |
| `dot doctor perf measure` | `--detailed`, `-d` | Measure each step |
| `dot doctor perf measure` | `--profile`, `-p` | Profile the shell's start |
| `dot doctor perf measure` | `--compare`, `-c` | Compare the shells |
| `dot doctor perf measure` | `--waterfall`, `-w` | Show the steps over time |
| `dot doctor drift show` | `--json`, `-j` | Print the drift as JSON |
| `dot doctor drift show` | `--diff`, `-d` | Show the changed lines too |
| `dot doctor report show` | `--json` | Print the result as JSON with a versioned schema |
| `dot fleet status` | `--json`, `-j` | Print the status as JSON |
| `dot fleet apply` | `--agents` | Also install agents, AI policy and hooks on each host |
| `dot fleet apply` | `--host <name>` | Only this host (can be repeated) |
| `dot fleet apply` | `--cmd <command>` | Run this command instead of an update |
| `dot fleet apply` | `--jobs <n>`, `-j` | How many hosts at once |
| `dot fleet apply` | `--dry-run`, `-n` | Print the plan and connect to no host |
| `dot fleet apply` | `--verify-hosts` | Refuse a host whose key is not known |
| `dot fleet push` | `--agents` | Also install agents, AI policy and hooks on each host |
| `dot fleet push` | `--host <name>` | Only this host (can be repeated) |
| `dot fleet push` | `--cmd <command>` | Run this command instead of an update |
| `dot fleet push` | `--jobs <n>`, `-j` | How many hosts at once |
| `dot fleet push` | `--dry-run`, `-n` | Print the plan and connect to no host |
| `dot fleet push` | `--verify-hosts` | Refuse a host whose key is not known |
| `dot fleet drift show` | `--agents` | Each host's agent versions, hooks and AI policy |
| `dot fleet posture show` | `--json`, `-j` | Print the report as JSON |
| `dot fleet posture export` | `--output <file>`, `-o` | Write it to a file (default stdout) |
| `dot fleet posture export` | `--json`, `-j` | Accepted; the export is always JSON |
| `dot fleet posture verify` | `--signers <file>` | Allowed signers file (default git's own) |
| `dot fleet posture verify` | `--max-age <seconds>` | Reject an older report (default 604800, 7 days) |
| `dot fleet posture verify` | `--json`, `-j` | Print the verdict as JSON |
| `dot mcp list` | `--json`, `-j` | Print the servers as JSON |
| `dot mcp check` | `--strict`, `-s` | Treat policy warnings as errors |
| `dot mcp check` | `--json`, `-j` | Print a JSON summary |
| `dot mcp check` | `--tools`, `-t` | Compare each server's tools with the approved ones |
| `dot secret status` | `--json` | Print the result as JSON with a versioned schema |
| `dot secret show` | `--raw` | Only the value, with nothing around it |
| `dot secret export` | `--shell <name>` | Print it in this shell's syntax |
| `dot secret key list` | `--json` | Print the result as JSON with a versioned schema |
| `dot secret cert new` | `--ttl <time>` | How long the certificate is valid |
| `dot secret cert new` | `--principal <name>` | The user name it is valid for |
| `dot security status` | `--json` | Print the result as JSON with a versioned schema |
| `dot security score show` | `--verbose`, `-v` | Show detailed scoring |
| `dot security score show` | `--quiet`, `-q` | Reduce output |
| `dot security score show` | `--json`, `-j` | Print a JSON summary |
| `dot security firewall show` | `--json` | Print the result as JSON with a versioned schema |
| `dot security firewall apply` | `--dry-run`, `-n` | Print the commands and run none |
| `dot security telemetry show` | `--json` | Print the result as JSON with a versioned schema |
| `dot security telemetry apply` | `--dry-run`, `-n` | Print the commands and run none |
| `dot security dns show` | `--json` | Print the result as JSON with a versioned schema |
| `dot security dns apply` | `--dry-run`, `-n` | Print the commands and run none |
| `dot security lock show` | `--json` | Print the result as JSON with a versioned schema |
| `dot security lock apply` | `--dry-run`, `-n` | Print the commands and run none |
| `dot security usb show` | `--json` | Print the result as JSON with a versioned schema |
| `dot security usb apply` | `--dry-run`, `-n` | Print the commands and run none |
| `dot session new` | `--cwd <dir>` | The directory it starts in |
| `dot session restore` | `--yes`, `-y` | Start them without asking |
| `dot session restore` | `--dry-run`, `-n` | Only list them |
| `dot shell status` | `--json` | Print the result as JSON with a versioned schema |
| `dot shell alias list` | `--tsv` | Print name, value, file and line of each, separated by tabs |
| `dot shell alias status` | `--tiers` | Show which ecosystem tiers are enabled |
| `dot shell alias export` | `--output <file>`, `-o` | Write it to this file |
| `dot system update` | `--yes`, `-y` | Answer yes to every question |
| `dot system update` | `--globals` | Also upgrade pipx globals (npm and cargo tools are pinned) |
| `dot system clean` | `--caches` | Prune the Go, pip and uv build caches (the default) |
| `dot system clean` | `--logs` | Rotate the logs instead |
| `dot system clean` | `--yes`, `-y` | Prune without asking |
| `dot system show` | `--json` | Print the result as JSON with a versioned schema |
| `dot system settings show` | `--json` | Print the result as JSON with a versioned schema |
| `dot system icloud status` | `--json` | Print the result as JSON with a versioned schema |
| `dot theme wallpaper set` | `--interval <seconds>` | With rotate: how long each one stays |
| `dot theme wallpaper set` | `--once` | With rotate: change it one time |
| `dot theme wallpaper set` | `--light` | With rotate: light ones only |
| `dot theme wallpaper set` | `--dark` | With rotate: dark ones only |
| `dot theme font list` | `--json` | Print the result as JSON with a versioned schema |
| `dot tool list` | `--json`, `-j` | Print the toolchains as JSON |
| `dot tool remove` | `--yes`, `-y` | Remove without asking |
| `dot tool remove` | `--dry-run`, `-n` | Say what would be removed and remove nothing |
| `dot tool export` | `--format <name>` | json, ndjson or another listed format |
| `dot tool export` | `--output <file>`, `-o` | Write it to this file |
| `dot tool export` | `--pretty` | Print it over several lines |
| `dot tool export` | `--compact` | Print it on one line |
| `dot top record show` | `--days <number>` | The last N days, 1 (today) to 30 |
| `dot top record show` | `--json` | List the recorded days as JSON (top/record.v1) |
| `dot top report show` | `--by <group>` | By agent (the default), model or project |
| `dot top report show` | `--days <number>` | The last N days, 1 (today) to 30 |
| `dot top report show` | `--json` | Print it as JSON (top/report.v1) |
| `dot ui select` | `--header <text>` | The line above the list |
| `dot ui select` | `--prompt <text>` | What stands before the search |
| `dot ui run` | `--label <text>` | What the line says |

<!-- END GENERATED -->

## See Also

- [The dot CLI](01-dot-cli.md)
- [Environment Variables](03-environment.md)
