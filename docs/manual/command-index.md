---
render_with_liquid: false
---

# Command Index

Every `dot` command, generated from the plugin manifests through
`lib/dot/data/commands.txt` (ADR-020). A command marked *planned* is
declared but not built yet. To refresh after changing a manifest, run
`tools/docs/generate-command-index.sh`; the Doc Drift job fails when this
file is stale. `dot help <command>` shows one command and its flags.

| Command | Summary |
|---------|---------|
| `dot agent status` | Mode, policy and budgets |
| `dot agent check` | Check modes and policy |
| `dot agent run` | Run an agent task |
| `dot agent suspend` | Pause running agents and what they started |
| `dot agent resume` | Resume the agents that suspend paused |
| `dot agent export` | The AI bill of materials, as CycloneDX JSON |
| `dot agent mode list` | Available modes |
| `dot agent mode show` | One mode in detail |
| `dot agent mode set` | Switch mode |
| `dot agent context show` | Context files in effect |
| `dot agent card show` | The agent card |
| `dot agent log show` | The agent log |
| `dot agent checkpoint list` | Saved checkpoints |
| `dot agent checkpoint save` | Save a checkpoint |
| `dot agent policy show` | What the sandbox lets an agent do here |
| `dot agent budget show` | The AI policy's budgets and what is spent of them |
| `dot agent skill list` | Your skills, and which agents read each |
| `dot agent skill check` | Check each skill's form, and that its copies agree |
| `dot agent skill install` | Install one skill folder for every agent |
| `dot agent delegate list` | Configured delegates |
| `dot agent delegate run` | Run a command as a delegate |
| `dot agent context check` | Check the rendered context files are current |
| `dot agent context apply` | Render the context file for every harness |
| `dot agent mode run` | Run a command under a mode |
| `dot agent card check` | Check the card against the A2A spec |
| `dot ai open` | Open the screen of your agents, or go back to it |
| `dot ai list` | Installed agents |
| `dot ai install` | Install agents |
| `dot ai update` | Update the AI tools to their newest releases |
| `dot ai start` | Start an agent |
| `dot ai run` | Run an agent once |
| `dot ai gateway serve` | Run the gateway in the foreground |
| `dot ai login` | Authenticate an agent |
| `dot ai check` | Check agent installs and auth |
| `dot ai ask` | Ask about the local context |
| `dot ai pattern list` | Prompt patterns |
| `dot ai cost show` | Spend by agent and model |
| `dot ai gateway show` | Gateway statistics |
| `dot ai gateway export` | The usage log as OpenTelemetry spans |
| `dot ai inventory show` | Agents, versions, pins, sign-in, hooks and drift |
| `dot ai pattern show` | One prompt pattern |
| `dot ai pattern edit` | Edit a prompt pattern |
| `dot ai policy show` | The AI policy rules in force for an agent |
| `dot ai policy check` | Validate the AI policy and name the active mode |
| `dot ai pattern export` | Write patterns as herdr-core templates |
| `dot ai status` | Each agent session's state and cost |
| `dot ai send` | Give a background agent text and submit it |
| `dot ai wait` | Wait until a background agent stops working |
| `dot attest show` | The workstation attestation |
| `dot attest export` | Write attestation evidence |
| `dot attest verify` | Verify evidence |
| `dot cli list` | Installed plugins, and the parts that are off |
| `dot cli show` | One plugin in detail |
| `dot cli install` | Install a plugin, or switch a part of dot on |
| `dot cli update` | Update one installed plugin, or all of them |
| `dot cli remove` | Remove a plugin dot installed, or switch a part off |
| `dot cli verify` | Check installed plugins against what was published |
| `dot cli new` | Create a plugin that runs, in a checkout |
| `dot cli completion show` | Print a completion script |
| `dot cli registry show` | The plugin registry URL |
| `dot cli registry set` | Point at another plugin registry |
| `dot cli hook status` | Each agent session's last state |
| `dot cli hook run` | Record an agent hook event read on stdin |
| `dot cli hook check` | Check a tool call against the AI policy |
| `dot cli hook install` | Wire the hook into each agent's configuration |
| `dot cli hook remove` | Take the hook out of each agent's configuration |
| `dot config status` | Pending changes and last apply |
| `dot config diff` | What apply would change |
| `dot config apply` | Write the dotfiles to this machine |
| `dot config sync` | Apply the dotfiles; --pull pulls first |
| `dot config update` | Pull and apply the dotfiles only |
| `dot config edit` | Open the source, or a managed file, in $EDITOR |
| `dot config add` | Start managing an existing file |
| `dot config save` | Commit source changes |
| `dot config init` | First-time setup of the dotfiles |
| `dot config check` | Lint the source and templates |
| `dot config export` | Write a portable bundle |
| `dot config uninstall` | Remove the setup, keeping applied files and your own work |
| `dot config path show` | Print the source directory |
| `dot config profile show` | Show the active profile |
| `dot config profile set` | Switch profile |
| `dot config import` | Restore from an exported bundle |
| `dot doctor status` | Health summary |
| `dot doctor check` | Run every health check |
| `dot doctor fix` | Repair what check found |
| `dot doctor backup` | Back up the setup |
| `dot doctor restore` | Restore from a backup |
| `dot doctor rollback` | Put back the files the last apply changed |
| `dot doctor score show` | The setup score |
| `dot doctor snapshot list` | The snapshots taken so far |
| `dot doctor snapshot new` | Take a snapshot |
| `dot doctor perf show` | Startup timings |
| `dot doctor perf measure` | Benchmark startup |
| `dot doctor drift show` | Drift from the source |
| `dot doctor conflict list` | Conflicting files |
| `dot doctor metric list` | Recorded metrics |
| `dot doctor report show` | What the checks recorded in the last seven days |
| `dot fleet status` | Posture across hosts |
| `dot fleet apply` | Apply the fleet configuration |
| `dot fleet push` | Send configuration to a host |
| `dot fleet drift show` | Drift across hosts |
| `dot fleet namespace list` | Namespaces |
| `dot fleet log show` | Fleet events |
| `dot fleet policy show` | Fleet policy |
| `dot fleet policy set` | Enforce a fleet policy |
| `dot fleet posture show` | This machine's own checks, control by control |
| `dot fleet posture export` | Sign the report with git's SSH signing key |
| `dot fleet posture verify` | Check another machine's signed report |
| `dot mcp list` | Configured MCP servers |
| `dot mcp check` | Check servers and pins |
| `dot mcp serve` | Run dot's read-only MCP server |
| `dot secret status` | Which provider holds the secrets, and what there is |
| `dot secret init` | Set up the secret provider |
| `dot secret edit` | Edit the encrypted secrets file |
| `dot secret new` | Create the secrets file |
| `dot secret list` | Secret names without values |
| `dot secret show` | One secret |
| `dot secret set` | Store one secret |
| `dot secret export` | Print secrets as environment |
| `dot secret check` | Audit secret hygiene |
| `dot secret key list` | SSH keys with their fingerprints, and the age key |
| `dot secret key new` | Encrypt an SSH key with age |
| `dot secret cert list` | Certificates and expiry |
| `dot secret cert new` | Issue a short-lived SSH certificate |
| `dot secret provider show` | The active provider |
| `dot secret provider set` | Switch provider *(planned)* |
| `dot secret cert remove` | Revoke the current SSH certificate |
| `dot security status` | Firewall, telemetry, DNS, lock, USB and disk encryption |
| `dot security policy show` | The security policy |
| `dot security disk show` | Disk encryption state |
| `dot security score show` | The security score |
| `dot security firewall show` | Is the firewall on |
| `dot security firewall apply` | Harden the firewall setting |
| `dot security telemetry show` | Does the system send reports or analytics |
| `dot security telemetry apply` | Harden the telemetry setting |
| `dot security dns show` | Is DNS encrypted |
| `dot security dns apply` | Harden the dns setting |
| `dot security lock show` | Does the screen lock by itself |
| `dot security lock apply` | Harden the lock setting |
| `dot security usb show` | Are removable media mounted by themselves |
| `dot security usb apply` | Harden the usb setting |
| `dot session select` | Pick a session to open |
| `dot session list` | Sessions on this machine |
| `dot session new` | Start a named session |
| `dot session open` | Attach to a session |
| `dot session stop` | End a session |
| `dot session restore` | Start again the sessions that ended by themselves |
| `dot shell status` | Login shell, last measured startup, init caches |
| `dot shell update` | Regenerate the startup caches |
| `dot shell clean` | Clear the startup caches |
| `dot shell history list` | Recent history |
| `dot shell alias list` | Aliases and where each is defined; a term searches them |
| `dot shell alias check` | Find shadowed or broken aliases |
| `dot shell alias show` | Where one alias comes from |
| `dot shell alias status` | Alias counts; --tiers for the ecosystem tiers |
| `dot shell alias export` | Print the alias cheatsheet |
| `dot system status` | OS, disk, schedule and last run |
| `dot system update` | Update everything, asking first |
| `dot system clean` | Reclaim space, asking first |
| `dot system show` | Hardware and host details |
| `dot system schedule list` | Scheduled jobs |
| `dot system schedule set` | Set the maintenance schedule |
| `dot system schedule run` | Run scheduled maintenance now |
| `dot system settings show` | The managed OS settings as they are now |
| `dot system settings apply` | Apply the managed OS settings |
| `dot system icloud status` | Which home folders link to iCloud Drive, and why not |
| `dot system icloud apply` | Link every home folder that is safe to link now |
| `dot theme show` | Current theme and palette |
| `dot theme list` | Available themes |
| `dot theme set` | Switch theme everywhere |
| `dot theme wallpaper set` | Set the wallpaper and derive a palette |
| `dot theme font list` | Installed terminal fonts, and the one configured |
| `dot theme font install` | Install the configured fonts |
| `dot tool list` | Toolchains and their versions |
| `dot tool install` | Install the configured toolchains |
| `dot tool update` | Upgrade toolchains |
| `dot tool remove` | Remove orphaned toolchains (a dry run without --yes) |
| `dot tool set` | Pin a toolchain version |
| `dot tool export` | Print the tool environment |
| `dot tool new` | Create a project from a template |
| `dot top record start` | Record until ctrl+c; keeps 30 days |
| `dot top record show` | Go through the recordings on the same screen |
| `dot top report show` | What each agent did and took, from the recordings |
| `dot ui show` | The primitives on offer |
| `dot ui select` | Pick one of the lines on standard input |
| `dot ui run` | Run a command behind one line; show its output if it fails |
| `dot ui table show` | Draw tab-separated lines as a table |

## Shortcuts

| Shortcut | Runs |
|----------|------|
| `dot apply` | `dot config apply` |
| `dot sync` | `dot config sync` |
| `dot diff` | `dot config diff` |
| `dot status` | `dot config status` |
| `dot edit` | `dot config edit` |
| `dot cd` | `dot config path` |
| `dot update` | `dot system update` |

## Old names

An old name prints its new name. A deprecated one still runs until the release shown; a removed one, and a deprecated one from that release on, exits 127.

| Old name | New name | Release |
|----------|----------|---------|
| `dot agent a2a-card` | `dot agent card show --a2a` | 0.2.582 |
| `dot mode` | `dot agent mode` | 0.2.538 |
| `dot agents` | `dot agent context` | 0.2.538 |
| `dot ai-setup` | `dot ai install --interactive` | 0.2.538 |
| `dot ai-query` | `dot ai ask` | 0.2.538 |
| `dot patterns` | `dot ai pattern` | 0.2.538 |
| `dot cl` | `dot ai run claude` | 0.2.538 |
| `dot claude` | `dot ai run claude` | 0.2.538 |
| `dot codex` | `dot ai run codex` | 0.2.538 |
| `dot copilot` | `dot ai run copilot` | 0.2.538 |
| `dot kimi` | `dot ai run kimi` | 0.2.538 |
| `dot agy` | `dot ai run agy` | 0.2.538 |
| `dot goose` | `dot ai run goose` | 0.2.538 |
| `dot ollama` | `dot ai run ollama` | 0.2.538 |
| `dot opencode` | `dot ai run opencode` | 0.2.538 |
| `dot aider` | `dot ai run aider` | 0.2.538 |
| `dot autohand` | `dot ai run autohand` | 0.2.538 |
| `dot qwen` | `dot ai run qwen` | 0.2.538 |
| `dot ai chat` | `dot ai start` | 0.2.582 |
| `dot ai serve` | `dot ai gateway serve` | 0.2.582 |
| `dot ai watch` | `dot ai status --watch` | 0.2.582 |
| `dot ai dashboard` | `dot ai` | 0.2.582 |
| `dot ai dash` | `dot ai` | 0.2.582 |
| `dot ai proxy` | `dot ai gateway serve` | 0.2.582 |
| `dot ai local` | `dot ai gateway serve` | 0.2.582 |
| `dot attestation` | `dot attest` | 0.2.538 |
| `dot completion` | `dot cli completion` | 0.2.538 |
| `dot registry` | `dot cli list --available` | 0.2.538 |
| `dot search` | `dot help` | 0.2.538 |
| `dot manual` | `dot help --manual` | 0.2.538 |
| `dot docs` | `dot help --readme` | 0.2.538 |
| `dot learn` | `dot help tour` | 0.2.538 |
| `dot add` | `dot config add` | 0.2.538 |
| `dot commit` | `dot config save` | 0.2.538 |
| `dot uninstall` | `dot config uninstall` | 0.2.538 |
| `dot init` | `dot config init` | 0.2.538 |
| `dot setup` | `dot config init` | 0.2.538 |
| `dot profile` | `dot config profile` | 0.2.538 |
| `dot sandbox` | `dot config apply --sandbox` | 0.2.538 |
| `dot bundle` | `dot config export` | 0.2.538 |
| `dot lint` | `dot config check` | 0.2.538 |
| `dot health` | `dot doctor` | 0.2.538 |
| `dot health-check` | `dot doctor` | 0.2.538 |
| `dot scorecard` | `dot doctor score` | 0.2.538 |
| `dot score` | `dot doctor score` | 0.2.538 |
| `dot snapshot` | `dot doctor snapshot new` | 0.2.538 |
| `dot perf` | `dot doctor perf` | 0.2.538 |
| `dot benchmark` | `dot doctor perf --profile` | 0.2.538 |
| `dot load-bench` | `dot doctor perf --ready` | 0.2.538 |
| `dot load-bench-pty` | `dot doctor perf --ready --pty` | 0.2.538 |
| `dot rollback` | `dot doctor rollback` | 0.2.538 |
| `dot heal` | `dot doctor fix` | 0.2.538 |
| `dot drift` | `dot doctor drift` | 0.2.538 |
| `dot conflicts` | `dot doctor conflict` | 0.2.538 |
| `dot restore` | `dot doctor restore` | 0.2.538 |
| `dot metrics` | `dot doctor metric` | 0.2.538 |
| `dot backup` | `dot doctor backup` | 0.2.538 |
| `dot chaos` | `dot doctor` | 0.2.538 |
| `dot smoke-test` | `dot doctor` | 0.2.538 |
| `dot keys` | `dot doctor` | 0.2.538 |
| `dot teleport` | `dot fleet push` | 0.2.538 |
| `dot secrets-init` | `dot secret init` | 0.2.538 |
| `dot secrets` | `dot secret edit` | 0.2.538 |
| `dot secrets-create` | `dot secret new` | 0.2.538 |
| `dot ssh-key` | `dot secret key new` | 0.2.538 |
| `dot ssh-cert` | `dot secret cert new` | 0.2.538 |
| `dot secret-audit` | `dot secret check` | 0.2.538 |
| `dot policy` | `dot security policy` | 0.2.538 |
| `dot encrypt-check` | `dot security disk` | 0.2.538 |
| `dot firewall` | `dot security firewall apply` | 0.2.538 |
| `dot telemetry` | `dot security telemetry apply` | 0.2.538 |
| `dot dns-doh` | `dot security dns apply` | 0.2.538 |
| `dot lock-screen` | `dot security lock apply` | 0.2.538 |
| `dot usb-safety` | `dot security usb apply` | 0.2.538 |
| `dot security-score` | `dot security score` | 0.2.538 |
| `dot history` | `dot shell history` | 0.2.538 |
| `dot aliases` | `dot shell alias` | 0.2.538 |
| `dot alias-check` | `dot shell alias check` | 0.2.538 |
| `dot cache-refresh` | `dot shell update` | 0.2.538 |
| `dot prewarm` | `dot shell update --prewarm` | 0.2.538 |
| `dot clean-cache` | `dot shell clean` | 0.2.538 |
| `dot upgrade` | `dot system update` | 0.2.538 |
| `dot tune` | `dot system settings apply` | 0.2.538 |
| `dot log-rotate` | `dot system clean --logs` | 0.2.538 |
| `dot wallpaper` | `dot theme wallpaper set` | 0.2.538 |
| `dot fonts` | `dot theme font install` | 0.2.538 |
| `dot env` | `dot tool` | 0.2.538 |
| `dot tools` | `dot tool list --nix` | 0.2.538 |
| `dot packages` | `dot tool list --packages` | 0.2.538 |
| `dot locks` | `dot tool list --locked` | 0.2.538 |
| `dot new` | `dot tool new` | 0.2.538 |
| `dot intelligence` | `dot top` | 0.2.538 |
