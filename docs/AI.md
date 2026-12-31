---
render_with_liquid: false
---

# AI Integrations

The `dot ai` commands work without any setup. Two extras are on by default: zsh loads the AI shell helpers (context suggestions and error analysis), and `dot apply` builds the cockpit (`dot-ai-tui`). Neither installs an AI tool or runs a background service. To turn both off, for one session or for good:

```bash
DOTFILES_AI=0 zsh                             # this session
echo 'export DOTFILES_AI=0' >> ~/.zshrc.local  # every zsh from now on
```

A cockpit that is already installed stays, and is kept up to date.

## Why `dot ai`?

`claude` is one tool. **`dot ai` is the cockpit for every AI CLI you use.** Use it to install the tools, launch any of them with one keystroke, meter their cost in one place, and point the Anthropic- or OpenAI-protocol ones at Claude through a built-in local gateway that runs on your Anthropic API key.

You use `claude` to talk to Claude. You use `dot ai` to run *everything else* and keep one cockpit over all of it.

## Quick start

```bash
dot ai install all        # install the roster (only what's missing)
dot ai                    # open the cockpit (TUI)
dot ai "fix the auth bug" # one-shot on Claude — just like `claude "…"`
dot ai gateway serve      # a local Claude endpoint for every tool, on your API key
```

## Prerequisites

Most tools install through [mise](https://mise.jdx.dev); `claude`, `goose`,
`agy`, `amp`, `kimi` and `perplexity` use their own pinned native installers, which need
`curl`. Cursor's `cursor-agent` and xAI's `grok` are not offered: their
install scripts download the binary without checking a checksum or a
signature, so a pinned script still runs an unverified program. They come
back when there is a way to verify what they install. Cline's `cline` left
the roster in v0.2.571: its npm tree now pulls `@vercel/oidc` 6.x, published <!-- version-sync:keep -->
with no provenance where earlier releases had it, and mise's trust policy
refuses the downgrade. It comes back when that dependency is published with
provenance again. When a tool you install needs mise and it is
missing, `dot ai` offers to install it first. Nothing installs without your
yes: `dot ai install` asks before a bulk install, `dot ai <tool>` asks before
installing a missing tool, and `--yes` (or `DOTFILES_YES=1`) answers yes.
With no terminal to ask, nothing installs. `dot ai check` lists what is
missing (mise, node, uv, curl, go) and how to add it.

## Command surface

The interface follows ADR-020 (`dot ai <verb>`), modelled on the Claude CLI: bare opens an interactive view and a prompt runs it. The older verbs in brackets still work.

| Command | What it does |
|---------|--------------|
| `dot ai` | Open the [**cockpit**](#the-cockpit-dot-ai): your threads with every agent on one screen |
| `dot ai "<prompt>"` | One-shot prompt on Claude |
| `dot ai <tool> "<prompt>"` | One-shot prompt on a named tool (e.g. `dot ai codex "add tests"`) |
| `dot ai start [tool]` | Open an interactive session (picker if no tool) |
| `dot ai list` | Which AI tools are installed, and in which version (`dot ai tools`) |
| `dot ai install [all\|native\|<tool>] [--yes]` | Install all missing tools, those with an installer of their own, or one, with what they need (asks first) |
| `dot ai gateway serve [stop\|status]` | Start the local Claude gateway (API key by default) **and** route the other tools through it |
| `dot ai gateway show [--json]` | The running gateway's requests, tokens, tool calls and cost |
| `dot ai gateway export [--output FILE] [--since DATE] [--json]` | The gateway's usage log as [OpenTelemetry spans](#opentelemetry-export), to a file or standard output |
| `dot ai inventory show [--json]` | Each installed agent's version, pin, sign-in and hooks, the policy's digest, and the drift among them |
| `dot ai cost show [--by agent\|host\|day\|model\|session] [--session ID] [--days N] [--json]` | What agent sessions cost (`dot ai cost`) |
| `dot ai policy show [--agent A] [--mode M]` | The [enforced policy](#enforced-policy)'s rules in force for an agent (`dot ai policy`) |
| `dot ai policy check` | Validate the policy and name the active mode |
| `dot ai login [tool]` | Sign in to a tool with its own login; without a name it asks before each one. Copilot and Antigravity sign in inside the sandbox: they would keep the sign-in in the desktop's keyring, where their agent cannot read it. Copilot asks whether it may keep it in a file; it needs a yes. New shells tell Antigravity to leave its file there, or its next run outside the sandbox would move it |
| `dot ai check [--on <host>]` | Health-check the roster and the gateway (`dot ai doctor`); `--on` runs it on a host in `fleet.toml` |
| `dot ai status [--fleet] [--json]` | Each agent session of the last 24 h, its state and (with the cockpit binary) its cost, from the hooks' state files; `--fleet` adds every host in `fleet.toml`; the tmux status bar shows the count (`3 agents · 1 blocked`) |
| `dot ai status --watch` | Follow agents' states live; a desktop notification when one is blocked |
| `dot ai start --bg <tool> [task]` | Start an agent in a terminal of its own (herdr-core, else tmux), optionally with a task |
| `dot ai send <name> <text>` / `dot ai wait [<name>]` | Give a background agent more work; wait until it stops working |
| `dot ai status --watch service on\|off\|status` | Keep that running from login (launchd agent or systemd user service), opt-in |
| `--no-sandbox` / `--no-network` | With `run` and `start`: without the [OS sandbox](#sandbox), which is on by default, or in it with no network |
| `--style <name>` | Steer any prompt with a pattern (see [Steering styles](#steering-styles)) |

## The cockpit (`dot ai`)

`dot ai` on a terminal opens one screen for every agent: your threads at the left, the conversation in the middle, the project at the right, and one box below to write in. It is a Rust program on [petitcarnets](https://github.com/sebastienrousseau/petitcarnets). The first frame does not wait for an agent, git or the network.

```text
 dot ai           + New │ HA harbor / Sync offline edits        │ Branch  feat/sync
 / Search               │                                       │ Agent   claude
                        │        Notes typed offline are lost.  │
 HA harbor     Approval │                                       │ Changes    +71 −2
 Sync offline edits     │ Worked for 2m 14s ›                   │ Commit
 feat/sync       claude │ Offline edits now survive a reload.   │ Push
                        │                                       │
 DO dotfiles         2h │ ╭───────────────────────────────────╮ │
 Speed up zsh           │ │ Ask anything. @ files, $ skills   │ │
 perf/zsh         codex │ │ Claude Code · Opus · Supervised   │ │
                        │ ╰───────────────────────────────────╯ │
```

Write a message and press Enter. While the agent works you can write on: the message goes to it at once where the agent can take it, and else waits for its turn. Several threads can work at the same time; the list says which one works, is done, or needs you.

### Agents that go on

With tmux installed, close the window, or lose the SSH connection, and your agents go on. `dot ai` in any window shows the same screen again, in the size of that window: a quarter of a display, or a phone over SSH. `Ctrl+D` closes the window; when no agent works the screen ends too.

| Command | What it shows |
| :--- | :--- |
| `dot ai` | This folder. From your home folder, as after SSH: what was shown |
| `dot ai -c` | The latest thread of this folder |
| `dot ai -r` | The list of all threads |

An agent with nothing to do is unloaded once four others have finished after it, so that they do not fill the memory; its thread goes on with the same session at your next message. What it had left running, such as a development server, ends then.

The agents do not outlive a restart of the computer; the threads do, and a message takes one up again. `DOT_AI_TMUX=0` opens the screen without tmux. To do without the screen, set [`features.dot_ai`](reference/FEATURES.md) to `false`: the next `dot apply` removes it and keeps your threads.

### Any agent

The agent, the model and the access stand in the box; click on one, or use its key. A thread goes on when you change its agent: the new one is told what was said so far. Each agent starts through `dot ai start`, so the [sandbox](#sandbox) and the [policy](#enforced-policy) hold here as on the command line.

| Agent | How the cockpit speaks to it | Approvals |
| --- | --- | --- |
| `claude`, `codex` | their own protocols | yes |
| `goose`, `kimi`, `agy`, `opencode`, `copilot`, `qwen` | the [Agent Client Protocol](https://agentclientprotocol.com) | yes |
| any other in the [roster](#the-roster) | as `dot ai run`: a message and its answer, as text | no |

### Approvals

A new thread starts supervised: the agent asks before it runs a command or changes a file. Antigravity, Goose, OpenCode and Qwen do that only when told to, so `dot ai` tells them at each start; their own settings files stay as they are. Commands that your own settings of an agent allow still need no question. Should an agent change a file without asking all the same, the conversation says so.

The question shows what it wants to do, all of it with `v`. `y` allows it once, `a` for this session, `n` declines. These keys answer only while the box is empty, so a letter of a message is never a yes, and Enter never is.

`Shift+Tab` changes the access. It means the same for each agent:

| Access | What passes unasked |
| --- | --- |
| Supervised | what the agent holds for harmless, such as reading a file of the project |
| Auto-accept edits | also changes to the project's own files; a command, the network, a file elsewhere and a hidden one, such as `.claude/settings.json`, are asked for |
| Auto (`claude`, `codex`) | what the agent's own reviewer allows; it asks least often short of full access |
| Full access | all; the sandbox of `dot` still holds it |

An agent that reads files outside of the project, such as instructions in your home folder, asks for each. A new thread takes the access used last, except full access, which you choose each time.

### Changes

After each turn the thread lists the files that changed, whichever agent changed them, from what git sees before and after. `/diff` opens the diff. Commit, push and pull request open git's and `gh`'s own questions, and need no agent. A new thread in a worktree gets a branch and a folder of its own beside the project.

### Go back

`/rewind`, or `Esc` twice in an empty box, lists your messages, the latest first, with how many files changed since. Choose one, then what goes back: the files, the conversation, or both.

- The files are as they were to the byte, whatever changed them: an edit, a command the agent ran, or one of its helpers. Files it made are gone, files it deleted or renamed are back.
- A file that you or someone else has changed since is left alone, and named.
- Nothing is lost. The thread as it was is archived, and "Only the last change of files" in the same menu brings the files forth again.

It needs a git repository, and does not touch your index or your commits. Files that git ignores, such as `.env`, go back too. Left as they are: such a file of more than 1 MB, an ignored folder of more than 100 files, such as `node_modules`, and what is over 500 ignored files or 16 MB in all.

So are a file of more than 100 MB, files of more than 1 MB beyond 1 GB in all, a repository inside the project, and a file whose name is no text.

Copies are kept for 30 days in `~/.local/state/dot/ai/snapshots`, which only you can read and no agent in the sandbox can; you can delete that folder, and with it the way back. The first turn of a day reads every file of the project once, so in a very large one it starts later.

Not covered is anything outside the project, such as a package the agent installed. Nor are the files of a turn that a crash of the computer cut off.

### Limits

`/limit $5`, `/limit 30m` and `/limit 50 steps` stop the agent of a thread once it has used that much, counted from now; several together stop it at the first. `/limit` alone shows what was used and offers some, `/limit off` ends it. A step is one call of a tool.

- The agent is stopped while it works, whether or not you look. One that has not stopped after 5 seconds is ended. The thread then stands under "Needs you" with the reason, and takes no message until you set another limit.
- The limit and what was used stay with the thread, also after a restart.
- Money is counted after each call of the model, so one call can go over. It is an estimate from the list prices, corrected by Claude Code's own sum after each turn. On a subscription it is what the tokens would have cost, not a bill.
- Money works with Claude Code and Codex, and with an agent that says what it costs. With any other, `dot ai` refuses the limit rather than promise what it cannot keep; time and steps work with all but those that only print an answer, which have time alone.

### Keys

The list shows first the agents that need you, with the reason and since when: a question, then a failure, then a result you have not seen. Below stand those at work and what each one does. The title of the window begins with how many need you.

The commands and keys are Claude Code's, and do the same whichever AI is loaded. `/` in an empty box lists every command, and below them those the AI has of its own; `?` shows all commands and keys. Where an AI has another way, `dot ai` translates: `/compact` is a request of its protocol to Codex, `/init` and `/simplify` are written out for an AI that does not know them. An AI that cannot do it says so.

| Command | What it does |
| :--- | :--- |
| `/clear`, `/resume` | A new thread; your agents and threads |
| `/ai`, `/model`, `/permissions` | The AI, its model, what it may do unasked; also with the choice after it: `/ai codex` |
| `/rewind`, `/limit` | Go back to an earlier point, files too; stop the agent after so much money, time or steps |
| `/plan`, `/btw`, `/branch`, `/worktree` | A plan first; a question beside the work; a second thread from here; a thread in a copy of the project |
| `/diff`, `/commit`, `/push`, `/pr` | The changes, and what becomes of them |
| `/compact`, `/context`, `/init`, `/memory` | What the AI remembers, and the instructions it reads |
| `/usage`, `/status`, `/doctor`, `/mcp` | What `dot` says of costs, sessions, installs and tool servers |
| `/copy`, `/export`, `/history`, `/editor` | The last answer; the thread as a file; an earlier message; your editor |
| `/rename`, `/pin`, `/archive`, `/delete` | The thread in the list |
| `/open` | The AI's own screen, for what only it has, such as `/config`, `/hooks` and `/logout` |

| Key | What it does |
| :--- | :--- |
| `Enter`; `Shift+Enter` or `Ctrl+J` | Send; a new line |
| `@`, `$`, `/`, `?` | A file, a skill, a command, help |
| `Left`, `Tab` or `Ctrl+B` | Your agents and threads: type to search, Enter opens |
| In the list: `Space` | Look at the thread, answer or write, and come back |
| In the list: `Ctrl+X`, `Ctrl+T`, `Ctrl+R` | Stop the agent, and at the second time delete the thread; keep it on top; rename it |
| `Alt+1` to `Alt+9`, `Alt+Up`, `Alt+Down` | The thread at that place; the one above or below |
| `Alt+P`, `Shift+Tab` | The model, the access |
| `Ctrl+R`, `Ctrl+G` | An earlier message; write the message in your editor |
| `Ctrl+O`, `Ctrl+T`, `Ctrl+L` | Show or fold what the agent did; the panel; draw anew |
| `PgUp`, `PgDn` | Scroll |
| `Esc` | Stop the agent, within two seconds also when it does not listen; twice: empty the box |
| `Ctrl+C`; `Ctrl+D` | Close, empty the box, stop, then leave; leave |

### Without a network

`dot ai` needs no network of its own: the screen, your threads, `/rewind` and `/limit` work anywhere. The agent needs a model, and one that runs on this computer will do. Goose with [Ollama](https://ollama.com), set up while you are online:

```bash
ollama pull qwen3.5:4b
```

```yaml
# ~/.config/goose/config.yaml
GOOSE_PROVIDER: ollama
GOOSE_MODEL: qwen3.5:4b
GOOSE_MODE: approve
```

Then `/ai goose`. It asks before it acts, as online. A small model is slow and makes more mistakes: expect about a minute for a small step on a laptop, and 5 GB of free memory for this one.

### Any window

The screen fits a half, a third or a quarter of a display. Below 80 columns the threads take the window with `Tab`, and the title says when another thread waits for you. In a low window the blank lines go first. The smallest window is 24 columns by 10 rows. The colours are those of your theme, dark or light; `NO_COLOR` leaves only bold.

Threads are kept on this machine alone, in `$XDG_STATE_HOME/dot-ai/threads`, readable by you only. Delete one from the menu, or all by deleting the folder. Without a terminal, as in a pipe or in CI, `dot ai` prints the roster instead.

## Steering styles

Styles in `~/.config/ai/patterns/` (source: `defaults/dot_config/ai/patterns/`) add focused context to any prompt with `--style <name>`:

- **architect** — shell setup and stack tuning
- **hardener** — security, encryption, and compliance
- **refactor** — POSIX compatibility, performance, and linting

```bash
dot ai run claude --style architect "optimize my zshrc"
dot ai run agy --style hardener "audit my ssh config"
```

The bridge also injects system details (OS, architecture, date) so the model has the context it needs. Quick aliases ship for the common combinations: `dcla` (Claude + architect) and `dagyh` (Antigravity + hardener).

The same patterns are herdr-core templates. chezmoi deploys the shipped ones to `~/.config/herdr-core/templates/<name>.md`, so `hc run architect "<task>"` starts Claude Code with that role on every host. `dot ai pattern export --hc` writes them, and any pattern you added, again; `--agent codex` runs them with another agent (one without dot's hooks gets `ready: quiet`).

## Running tools

```bash
dot ai "explain this stack trace"            # one-shot on Claude
dot ai run codex "add a test for parse()"    # one-shot on a specific tool
dot ai start                           # pick a tool and open its session
dot ai start aider                     # open aider directly
```

## The local Claude gateway (`dot ai gateway serve`)

A local endpoint for every tool, with **no third-party dependency**. `dot-ai-serve` is a small, stdlib-only Python server (no pip packages) that wraps the `claude` CLI and exposes the standard Anthropic (`/v1/messages`) **and** OpenAI (`/v1/chat/completions`) endpoints. Any tool that speaks either protocol — codex, aider, Open WebUI, an OpenAI SDK — connects to `http://127.0.0.1:3456`.

```bash
export ANTHROPIC_API_KEY=…    # or once: dot secret set ANTHROPIC_API_KEY
dot ai gateway serve          # start the gateway AND route the non-Claude tools
dot ai gateway serve status   # process + /health (auth=api-key) + routing state
dot ai gateway serve stop     # stop the gateway and un-route
```

**An API key by default.** The gateway's engine runs on an Anthropic API key (create one at [platform.claude.com](https://platform.claude.com)), and the usage is billed to that key. `dot ai gateway serve` takes `ANTHROPIC_API_KEY` from the environment, or else from the secret store (`dot secret show ANTHROPIC_API_KEY`); the key goes only to the gateway's process and is never printed or written to a file.

The engine gets that key and nothing that would outrank it or stand in for it (`ANTHROPIC_AUTH_TOKEN`, `CLAUDE_CODE_OAUTH_TOKEN`). With no key the gateway does not start, and says how to set one; it **never falls back** to your Claude subscription. `dot ai gateway serve setup` checks both the engine and the key.

**Your Claude subscription: an explicit opt-in.** `DOT_AI_GATEWAY_SUBSCRIPTION=1 dot ai gateway serve` runs the tools on your `claude` sign-in instead, and prints this warning on every start. Read what Anthropic says first (retrieved 2026-11-18):

- Claude Code's [legal and compliance](https://code.claude.com/docs/en/legal-and-compliance) page: "**OAuth authentication** is intended exclusively for purchasers of Claude Free, Pro, Max, Ultra, Team, and Enterprise subscription plans and is designed to support ordinary use of Claude Code and other native Anthropic applications." For developers: "Anthropic does not permit third-party developers to offer Claude.ai login into their own applications, or to route requests through Free, Pro, Max, or Ultra plan credentials on behalf of their users." And: "Anthropic reserves the right to take measures to enforce these restrictions and may do so without prior notice." The same page says: "Advertised usage limits for Pro, Max, and Ultra plans assume ordinary, individual usage of Claude Code and the Agent SDK."
- The [Consumer Terms](https://www.anthropic.com/legal/consumer-terms) (effective Oct 8, 2025, the version served on that date) bar using the Services "Except when you are accessing our Services via an Anthropic API Key or where we otherwise explicitly permit it, to access the Services through automated or non-human means, whether through a bot, script, or otherwise."

Pointing other tools' agent loops at a subscription sign-in is your call, and the risk to your account is yours. The opt-in needs a terminal, where you see the warning; without one (a service, a script, CI) the gateway refuses to start unless you also set `DOT_AI_GATEWAY_SUBSCRIPTION_ACK=1`. `dot ai gateway serve` decides in the foreground, on your terminal, and passes the acknowledgement on to the background server. In this mode the engine gets no `ANTHROPIC_API_KEY`, so a stray key is not billed by surprise. `/health` reports which mode is running (`"auth": "api-key"` or `"subscription"`).

**Routing.** Routing is applied **per-invocation** to non-Claude tools (`dot ai codex "…"`); it is **not** sourced into your interactive shell. Each tool gets the gateway's own client token (below), never your Anthropic key. The primary `claude` is never routed — it always uses its own sign-in, so claude.ai connectors stay enabled. (Setting `ANTHROPIC_API_KEY` in your interactive shell would make `claude` use the key and disable those connectors; export it only where you start the gateway, or keep it in `dot secret`.)

**Streaming, routing & metering.** Replies stream **token-by-token** (real SSE for both protocols). Model **aliases/routing** map friendly names to a Claude tier — `cheap`/`fast` → haiku, `smart` → opus, and common OpenAI ids (`gpt-4` → sonnet, `gpt-3.5-turbo` → haiku); extend with `DOT_AI_MODEL_MAP`. Every request is **metered**: `GET /metrics` (Prometheus text) and `GET /v1/usage` (JSON) report requests, tokens, and estimated cost per model. An optional `DOT_AI_DAILY_BUDGET` (USD) caps daily spend — once reached, requests get `429`.

**Config:** `ANTHROPIC_API_KEY` (the upstream key, the default mode), `DOT_AI_GATEWAY_SUBSCRIPTION=1` (opt-in subscription mode) and `DOT_AI_GATEWAY_SUBSCRIPTION_ACK=1` (that opt-in without a terminal), `DOT_AI_HOST` (default `127.0.0.1`), `DOT_AI_PORT` (default `3456`), `DOT_AI_DEFAULT_MODEL` (default `sonnet`), `DOT_AI_API_KEY` (the gateway's client secret; defaults to a generated token), `DOT_AI_ALLOWED_HOSTS` (extra accepted `Host` values), `DOT_AI_DAILY_BUDGET` (USD, `0` = off), `DOT_AI_MODEL_MAP` / `DOT_AI_PRICING` (JSON overrides).

**Security:** the server binds to loopback by default. If you set `DOT_AI_HOST` to a LAN address, both the launcher *and* the server itself refuse to start unless `DOT_AI_API_KEY` is set — an unprotected network proxy spends your Anthropic key (or subscription) for anyone who reaches it. Every request needs the gateway's client key: without `DOT_AI_API_KEY` the server and `dot-ai-proxy local on` share a random 0600 token at `$XDG_STATE_HOME/dot/ai/serve/gateway.token` (`dot-ai-serve --token-path` prints its location). Requests whose `Host` header is not the server's own address are refused (DNS-rebinding guard), and the `claude` engine runs with all tools disabled in an empty temporary directory. It saves no session: a client's prompts are not written to `~/.claude/projects`, and no auto-memory directory is made there.

**Images and tool calls.** Both endpoints take images, base64 or by URL (the API fetches a URL itself), in PNG, JPEG, GIF or WebP. A request's tools reach the model, and its calls come back in each protocol's own form: `tool_use` blocks with `stop_reason: "tool_use"`, or `tool_calls` with `finish_reason: "tool_calls"`, whole or streamed.

The client runs them and sends the results in its next request, as it would to the API. Inside the gateway nothing runs them: the engine lists them through a stub MCP server and is allowed none, and the gateway stops it at the end of the model's turn.

Only client-defined tools are supported; a server tool such as `web_search` is a `400`. Earlier turns, tool calls and results included, reach the engine as a transcript, and session resumption is out of scope.

**Statistics.** `dot ai gateway show` summarises the running gateway: requests, errors, tokens, images, tool calls and cost, in all and per model, against the daily budget. A request costs what the `claude` CLI reports for it; a turn that ends in tool calls is stopped before the CLI reports one, and is priced from the current models' list prices (`DOT_AI_PRICING` overrides them). Each request is also a line of `$XDG_STATE_HOME/dot/ai/serve/usage.jsonl` (when it ended, how long it took, the model asked for and the one that answered, its tokens, whether it was streamed or failed, and the CLI's cost: never a prompt, an answer or an error's text), which `dot ai cost show` and `dot ai gateway export` read; at 20 MB the log is set aside under a dated name. `--json` prints the report as `ai/gateway-usage.v1` ([schema](../schemas/cli/ai-gateway-usage.v1.schema.json)).

### OpenTelemetry export

`dot ai gateway export` turns that log, and the logs set aside from it, into [OTLP JSON](https://opentelemetry.io/docs/specs/otel/protocol/file-exporter/) for the tracing tool you already use. It writes to standard output or `--output FILE` and sends nothing: to load it, point a collector's `otlpjsonfile` receiver at the file. Each request is one `chat` span, named as the [GenAI semantic conventions 0.1.0](https://github.com/open-telemetry/semantic-conventions-genai) say: `gen_ai.provider.name`, `gen_ai.request.model`, `gen_ai.response.model`, `gen_ai.usage.input_tokens` (cached tokens included), `gen_ai.usage.output_tokens` and the cache reads and writes. Those conventions are still in development, so the names may change. `dot.cost_usd` is ours, and is there only when the CLI gave a cost. Things to know:

- It covers requests through the gateway only, not an agent's own sessions (`dot ai cost show` prices those).
- It is a usage record, not an audit log: nothing signs the log it reads, and any program running as you can edit it.
- The log's clock has whole seconds, and a line written before 0.2.577 has no duration, so its span starts and ends at once.
- An export repeats the ids of the one before, so a backend that merges spans by id does not count a request twice.
- A line it cannot read is left out and counted on standard error, and in `--json`, which describes the file written.

**Inventory.** `dot ai inventory show` lists each agent of the roster found on `PATH`: the version its `--version` prints, its pin in `[ai_tools]` (none for a native install, such as Claude Code), how it is signed in, and whether `dot cli hook` is wired into it; then the AI policy's SHA-256, and the drift: a version off its pin, hooks missing. Sign-in is looked for, never read: an API key in the environment (`key`), else the agent's credentials file or keychain item (`login`), else `none`; an agent `dot` does not know how to ask is `unknown`. `dot doctor` reports each version off its pin, and `dot fleet drift show --agents` asks every host in `fleet.toml` for its inventory and names its drift, with an AI policy that is not this machine's. `--json` prints it as `ai/inventory.v1` ([schema](../schemas/cli/ai-inventory.v1.schema.json)).

**Policy.** With an [enforced policy](#enforced-policy), its `[gateway]` table limits each request before the engine sees it: `models` allows only the models it lists (globs over what the request resolves to, such as `haiku` or `claude-sonnet-*`), and `max_input_tokens` caps the gateway's estimate of its input (four characters a token, 1,600 an image). A refused request gets a `403` with the reason. As for the hooks, a policy that does not load, or a missing `dot-policy`, refuses every request.

## The roster

These tools are not installed for you. Install what you want with `dot ai install <tool>` (or `dot ai install all`):

- **Agents (autonomous)** — full coding agents that plan and execute:
  - `claude` — Anthropic's flagship agentic coder (Claude Code)
  - `codex` — OpenAI's autonomous coding agent
  - `copilot` — GitHub Copilot in the terminal
  - `goose` — Block's open-source coding agent
  - `crush` — Charm's glamorous TUI coding agent
  - `amp` — Sourcegraph's agentic coder
  - `perplexity` — Perplexity Computer in the terminal. Needs a Pro, Max or Enterprise account (`dot ai login perplexity`). Its agent runs in Perplexity's cloud and works on this machine. It has no hooks, so [the enforced policy](#enforced-policy) cannot check what it does here
  - `continue` (`cn`) — Continue's open-source terminal coding agent
  - `kimi` — Moonshot AI's Kimi Code CLI; installed natively to `~/.kimi-code/bin/kimi` and supports native interactive use and one-shot prompts

- **Coding (interactive)** — focused pair-programming assistants:
  - `aider` — Git-aware AI pair programmer
  - `opencode` — open-source terminal coding agent
  - `autohand` — autonomous multi-file coding agent. Its screen-control driver, tracer and bundled Zit agent are left out; `autohand computer install` adds the driver
  - `qwen` — Alibaba Qwen coding assistant

- **General (prompt-based)** — quick prompt/shell helpers:
  - `agy` — Google's Antigravity agent

- **Runtime (local)**:
  - `ollama` — run local **and** cloud-hosted open models (`ollama signin` for cloud)

**Your instructions.** `dot` installs none for any agent: `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` and `~/.gemini/GEMINI.md` are yours to write. Releases before 0.2.581 put the maintainer's own there; [Upgrading to 0.2.581](operations/MIGRATION.md#upgrading-to-02581) says how to remove them.

On the maintainer's computers (`features.maintainer`) four agents are pointed at the same rules, `~/Code/AGENTS.md`. Claude Code gets them through `~/.claude/CLAUDE.md` and Gemini CLI through `~/.gemini/GEMINI.md`. Codex and Perplexity cut long instruction files short, so `~/.codex/AGENTS.md` and `~/.perplexity/AGENTS.md` are short files that tell them to read it in full. Perplexity reads its file only when its session runs on this machine (`perplexity connect`), not in its cloud; `perplexity doctor` lists the files it loads.

`dot ai list` shows install status grouped by role. It only lists: `dot ai install NAME` adds a tool, and `dot ai` starts one. Status is cached in `~/.cache/dotfiles/ai/status.tsv` for 5 minutes (tune with `DOT_AI_STATUS_TTL`).

## Run cost and telemetry

`dot ai cost show` reports what agent sessions cost, read from what each agent keeps on disk:

- **Claude Code**: each request in its transcripts (`~/.claude/projects`, subagents included), at the model's API list price: input, 5-minute and 1-hour cache writes, cache reads (each model's own read price), output, long-prompt prices, fast mode and US-only inference. Claude Code also records its own figure for a run (`cost-state`); where it reports more than the run's transcript logged, the difference counts too.
- **Codex**: what each rollout's token totals grew by (`~/.codex/sessions`), at OpenAI's prices for the model.
- **The gateway**: its usage log, at Claude Code's own figure for each request.
- **Other delegates** (the /vibe skill's Mistral Vibe, say): their runs in the run log, `~/.local/share/dotfiles-ai.db`.

```bash
dot ai cost show                    # last 30 days, by agent
dot ai cost show --by day --days 7  # or by host, model, session
dot ai cost show --session 3dabe8e1 # one session (an id or a unique prefix), by model
dot ai cost show --runs             # how the logged runs went, and the latest that failed
dot ai cost show --json             # ai/cost-report.v1
```

Costs are at API list prices: on a subscription they are what the tokens would cost, not a bill. A model with no known price is listed, with its tokens, rather than guessed. Only usage is read, never a prompt or a reply. The first run reads the last 30 days of transcripts (about a second for 200 MB); an index in `~/.cache/dot/ai/cost-index.json` keeps its place, so later runs read only what was appended. The cockpit (`dot-ai-tui`) is needed: `DOTFILES_AI=1 chezmoi apply` builds it.

The run log also feeds the cockpit's recent-runs list. `dot ai cost show --runs` reports it per agent: runs, failures, timeouts, files changed and time.

## Old command names

The top-level provider shortcuts were removed in 0.2.538: each now exits 127 and prints its new name.

| Removed | Use instead |
|---------|-------------|
| `dot cl` / `dot claude` | `dot ai run claude` |
| `dot codex`, `dot copilot`, `dot kimi`, `dot agy`, `dot goose`, `dot ollama`, `dot opencode`, `dot aider`, `dot autohand`, `dot qwen` | `dot ai run codex`, `dot ai run copilot`, `dot ai run kimi`, `dot ai run agy`, `dot ai run goose`, `dot ai run ollama`, `dot ai run opencode`, `dot ai run aider`, `dot ai run autohand`, `dot ai run qwen` |
| `dot ai-setup` | `dot ai install --interactive` |
| `dot ai-query` | `dot ai ask` |
| `dot patterns` | `dot ai pattern` |

The words after `dot ai` were removed in 0.2.582: <!-- version-sync:keep --> each names the new command and runs nothing. `--pattern` still works. The shortcut aliases (`dagy`, `dkm`, `dcla`, `dkia`, …) run `dot ai <tool>`; `dcl` and `dki` are the Docker aliases (`docker compose logs`, `docker info`).

| Old | Use instead |
|------------|-------------|
| `dot ai dashboard` / `dot ai dash` | `dot ai` (the cockpit) |
| `dot ai proxy …` / `dot ai local on\|off` | `dot ai gateway serve` (`stop` ends it); `dot-ai-proxy` has the single steps |
| `dot ai watch` | `dot ai status --watch` |
| `dot ai chat [tool]` | `dot ai start [tool]` |
| `dot ai serve …` | `dot ai gateway serve …` |
| `--pattern <name>` | `--style <name>` |

## Agentic terminal workflows

If your terminal has built-in AI agents, keep your shell lean and fast:

- Use `DOTFILES_FAST=1` or `DOTFILES_ULTRA_FAST=1`.
- Let the terminal handle agents and its own UI.
- Keep dotfiles focused on consistency, safety, and clean repeats.

## Enforced policy

`~/.config/dotfiles/ai-policy.toml` says what each agent may do in each mode, and the agents' own pre-tool hooks enforce it ([ADR-025](adr/ADR-025-enforced-ai-policy.md)). With certainly no such file only the built-in floor applies: the credentials dot manages stay unreadable, an agent cannot loosen its own limits, and the system guard below.

```toml
schema = "ai-policy.v1"
default_mode = "ask"          # when dot agent mode has none set

[mode.ask]
tools = ["read", "search"]    # classes: shell read write search fetch mcp, or tool names

[mode.apply]
tools = ["*"]
tools_deny = ["mcp__github__*"]
paths_allow = ["{cwd}/**", "/tmp/**"]
paths_deny = ["~/.ssh/**", "~/.aws/**", "**/.env"]
hosts_allow = ["github.com", "*.github.com"]
commands_deny = ["rm -rf *", "git push --force*", "sudo *", "curl * | sh"]

[agent.codex.mode.apply]      # replaces only the lists it sets
tools = ["read", "search", "shell", "write"]

[gateway]                     # what dot ai gateway serve lets a request use
models = ["haiku", "sonnet", "claude-sonnet-*"]
max_input_tokens = 100000

[budget]                      # what agents may spend (dot ai cost show's prices)
daily_usd = 20                # today, every session together
session_usd = 5               # one session
```

The active mode is the one `dot agent mode set` chose. `dot cli hook install` wires `dot cli hook check` into Claude Code (`PreToolUse` and `UserPromptSubmit`), Gemini CLI (`BeforeTool` and `BeforeAgent`) and Codex (`~/.codex/hooks.json`, `PreToolUse` and `UserPromptSubmit`; trust it once in Codex's `/hooks`). A denied call reaches the agent with the reason, such as `dot ai policy (mode ask): tool Write (write) is not allowed`. `dot ai policy show` prints the rules in force for an agent (`--agent codex`) in the active mode, or another (`--mode apply`), and `dot ai policy check` validates the file and names the active mode.

**System guard.** Whatever the policy says, a shell command may not delete, move or change the permissions of a system directory (`/usr`, `/etc`, `/bin` and the like, or `/`, `/home` or your home directory as a whole). An unset variable counts as empty, because that is how such accidents happen: with `WORK` unset, `chmod +x "$WORK/bin/"*` changes `/bin`. Write `"${WORK:?}/bin/"*` and the shell stops instead, so the guard lets it through. System work through a package manager (`sudo pacman -Syu`) is unaffected; to change a system directory by hand, run the command yourself.

**Budgets.** With a `[budget]`, each prompt is checked before the agent works on it, against what `dot ai cost show` reports: today's spend across every session (`daily_usd`) and the session's own (`session_usd`), at API list prices; 0 or a missing key is no cap. From 80% of a cap the prompt goes ahead with a warning; at 100% it is blocked, with the reason, such as `dot ai policy: the daily budget of $20.00 is spent ($20.41 today)`, and nothing is sent to the model.

Raise the cap, or wait for tomorrow. Budgets need the cockpit binary (`dot-ai-tui`), which reads the spend; a budget whose spend cannot be read blocks every prompt, as a policy that cannot be checked does. Codex and Gemini CLI read the same verdicts in their own forms; Claude Code's was tried with the real CLI (2.1.319), theirs were not.

Tokens of a model with no known price cost nothing here, so a budget does not see them: the prompt then goes ahead with a warning that says how many. The gateway keeps its own daily cap (`DOT_AI_DAILY_BUDGET`).

`dot agent budget show` prints the caps, today's spend and each of today's sessions, judged as the check judges them; `--json` prints `agent/budget.v1` ([schema](../schemas/cli/agent-budget.v1.schema.json)). It exits 1 when a cap is set and the spend cannot be read, which is when prompts are blocked.

**Presets and the status line.** Two signed registry modules ([REGISTRY.md](operations/REGISTRY.md)) build on this. `dot cli install ai-policy-pack --yes` puts three ready policies in `~/.config/dotfiles/ai-policy.d/`: `standard` (apply mode works freely inside the project; secrets, force pushes, `sudo` and piped installers are denied in every mode), `strict` (apply writes only inside the project, runs no network commands or MCP tools, and fetches only from GitHub) and `regulated` (audit mode by default; apply runs only allow-listed build and test commands, reaches no network and uses no MCP tools). Each defines every agent mode and a budget; none is enforced until you copy it to `~/.config/dotfiles/ai-policy.toml`. `dot cli install claude-statusline --yes` puts `dot-claude-statusline` in `~/.local/bin`: a Claude Code status line showing the model, the folder, the active mode and the session's cost against `session_usd`, yellow from 80% and red at 100%, where the next prompt is blocked.

**What a call is judged by.** Every shell command it carries (`command` or `cmd`), whatever the tool is called; each path by each of its names; and where a search starts. Some rules that are easy to miss:

- A path is judged as written, as a tool reads it (`~/` filled in, blanks around it dropped) and where its links lead, and a denied path is denied in any letter case. With `paths_allow`, every one of these must be allowed, so a link inside the project to a place outside it is refused.
- A search (Grep, Glob, Gemini CLI's `read_many_files`) that starts above a denied path is refused: with `~/.ssh/**` denied, `~` cannot be searched, and `~/Code` can. Two kinds of pattern do not count here, so that a project can be searched: those that begin with `**`, such as `**/.env`, and those that begin with `{cwd}`, for a search inside the session's folder. Such a search can show lines of those files; to keep a file from every search, name it from `~` or `/`.
- In `commands_deny`, options may stand at each blank: `git push --force*` covers `git -C /x push --force` too. In `commands_allow` they may not.
- `NAME=value*` in `commands_deny` covers a setting made for a command, as in `NAME=value cmd` and `env NAME=value cmd`.

**What an agent may not switch off.** Without a policy file, the built-in floor also denies an agent the freest mode (`dot agent mode set apply`), `--no-sandbox` in every command that takes it, `DOT_AGENT_SANDBOX=off`, and the file that keeps the mode. Typing them yourself is not affected. A policy of your own replaces the floor: copy these lines of `~/.local/share/dot-policy/floor.toml` into its `commands_deny`.

It fails closed: a file with an error or an unknown key, a file that cannot be reached (a link that leads nowhere, a folder that cannot be searched), a mode it has no rules for, a mode file that cannot be read, a call with a field that is no text, or a missing `dot-policy` binary (chezmoi builds it when Go is installed) denies every tool call, and blocks every prompt, until fixed. Without a policy file, a missing `dot-policy` allows, and one that is there and fails denies.

This is a guardrail, not a sandbox. A denied command is found after `;`, `&&`, `|` and the like, inside `$( )`, `<( )`, a subshell, an `if` or a loop, and behind `sudo`, `env`, `xargs`, `watch`, `mise exec` or `bash -c`; with backslashes, quotes, `//` or `/./` in its words; and after redirections and quoted values. What a match on text can never catch is not chased: a name in a variable or a pattern (`c=~/.ss*; cat $c/id`), an encoded word (`$'\x72m'`), `cd` to a folder and then a bare name, a command run by another program or on another host, a script the agent writes and runs, a target that `xargs` reads from its input, and a file under a second hard link. The limits the agent cannot argue with are those of the [sandbox](#sandbox).

## Sandbox

`dot` runs an agent where the operating system limits it, not a rule it could talk its way round: bubblewrap on Linux (package `bubblewrap`; it needs unprivileged user namespaces), `sandbox-exec` on macOS. **It is on unless you turn it off.**

```bash
dot ai run claude "fix the failing test"     # in the sandbox, and dot ai start too
dot ai run --no-sandbox claude "push it"     # this once, without one
dot agent run --no-network make test         # any command, with no network
dot agent mode set apply --no-sandbox        # from now on without, in every mode; --sandbox undoes it
dot agent policy show claude                 # what it allows here, and whether it works
```

The choice is kept with the mode, and `DOT_AGENT_SANDBOX=on` or `off` overrides it. It covers the agents `dot ai` and `dot agent` start, not `claude` typed by itself. The sandbox is tried before the agent: when it does not work here, the agent is not started, and `dot ai check` says why. Before 0.2.580 it was off unless chosen.

What it does:

- **Writes** go only to the directory you start in, a temporary directory of the agent's own, and that agent's state (`~/.claude` and the like). Its settings, instructions, plugins and skills there stay read-only, as do the repository's git hooks, its configuration and the files that say where it is. On Linux only what exists can be locked, so `dot` makes what is missing: an empty settings file or folder in the agent's state, and `.git/commondir` and `.git/config.worktree`. Agents and git work with them as before. Started in your home directory or above it, an agent can change nothing there: that is for questions, and work belongs in a project's directory.
- **Credential stores** are unreadable: SSH, GnuPG, cloud, registry and GitHub credentials, `dot secret`'s stores, browser profiles, shell histories and the other agents' sign-ins. So are the copies `dot` makes of your files: the installer's `~/.dotfiles.bak.*`, what an apply saves for a rollback, and `dot doctor backup`'s archives. So are the copies of files that undo in `dot ai` keeps, the key of `dot`'s own gateway, and the log of what agents were started with. Variables that look like secrets are dropped, except the agent's own keys.
- **Other programs** are out of reach: ssh-agent, D-Bus, Docker and the desktop, and other processes. So `git push` over SSH and signed commits fail inside; do those yourself, after reading the diff.
- **`--no-network`** cuts the network. A hosted agent cannot work without it, so this is for local commands.

What it does not do:

- The network is open otherwise, to any host and to services on this machine (`127.0.0.1`, and on Linux abstract sockets). The agent can send away what it can read.
- What it can read is everything not listed above. The stores are a deny list: a secret kept elsewhere, such as an `.env` in the project or a backup you made yourself, is readable. Name your own places in `DOT_SANDBOX_HIDE`, with a colon between two: `export DOT_SANDBOX_HIDE="$HOME/Archive:$HOME/keys"`. `dot agent policy show` prints the list in force.
- The agent reads its own sign-in, and could leak it. On macOS, Claude Code may use the keychain, where its sign-in is, and the files of other keychains are readable (their contents are encrypted).
- On macOS other programs' temporary files are readable.

What stays yours to watch:

- What it leaves behind, you run later, outside: read changes to scripts, `Makefile`s and `package.json` first. Look for a new repository inside the project too: git runs `git status` in one that is recorded as a submodule, with the settings that lie there. Its own state counts too: `~/.claude.json` can name MCP servers to start.
- On Linux the list is taken at the start: a store created, or a socket opened, while the agent runs is not hidden.
- A tmux session of the repository that is open already may hold an agent outside the sandbox. `dot ai start` joins it only when `dot` started it in the sandbox, and otherwise runs in the terminal you are in.

Before you start one:

- Sign in first, outside: a browser cannot be opened from inside. Start at the top of a repository, or commits fail; in a submodule they always do. Caches are empty at each start.
- On macOS a program in the sandbox checks certificates against `/etc/ssl/cert.pem`, not your keychain. If your company adds a certificate of its own there, name a file that holds it in `SSL_CERT_FILE`.
- On macOS an agent that starts a `sandbox-exec` of its own must have that turned off, because they do not nest: `dot` does it for Codex.

### Ubuntu

Ubuntu 24.04 and later let a program make a user namespace only with an AppArmor profile. From 25.10 on, Ubuntu has bubblewrap's loaded already, and `sudo apt-get install bubblewrap` is all it takes. On 24.04 the profile is in a package of its own. Load it once:

```bash
sudo apt-get install -y bubblewrap apparmor-profiles
sudo cp /usr/share/apparmor/extra-profiles/bwrap-userns-restrict /etc/apparmor.d/
sudo apparmor_parser -r /etc/apparmor.d/bwrap-userns-restrict
```

### How it is tested

CI runs the same probes on Linux and macOS: a stand-in agent that tries each of these things, first without the sandbox, where every one must work, then in it. A runner without a working sandbox fails the test and does not skip it.

A list of allowed hosts does not exist, and none is planned: the network is open or cut. A proxy that agents are merely asked to use can be ignored, and one they cannot avoid needs the network cut and a bridge through it on each system, with a host list to maintain for every agent. `hosts_allow` in the [policy](#enforced-policy) limits an agent's own fetch tool, not the commands it runs. If you need such a list, Anthropic's [sandbox-runtime](https://github.com/anthropics/sandbox-runtime) has one.

## Skills

Claude Code, Codex, Copilot and OpenCode read the same skill: a folder with a `SKILL.md` ([Agent Skills](https://agentskills.io/specification)). There is nothing to translate; they differ in where they look. Two folders reach all four:

| Folder | Read by |
| --- | --- |
| `~/.claude/skills` | Claude Code, OpenCode |
| `~/.agents/skills` | Codex, Copilot, OpenCode |

```bash
dot agent skill install ./my-skill   # copy it to both (--dry-run; --force replaces a different one)
dot agent skill list                 # your skills, and who reads each
dot agent skill check                # each skill's form, and copies that differ
```

`install` refuses a skill that breaks the format, which some agents forgive and others do not: the name must be its folder's, in lower-case letters, digits and single hyphens, and the description 1 to 1,024 characters. It makes copies, because Copilot does not say that it follows links; `check` finds a copy that has changed, and installing the right one with `--force` mends it. A skill that names one agent's own tools still only works there. Read a skill before you install it: an agent follows it as instructions.

MCP servers have no such shared file. Each agent's own command adds one (`claude mcp add`, `codex mcp add` and so on), and `dot mcp check` reads what Claude Code has.

## Incident mode

When an agent does something it should not, stop everything first and look afterwards:

```bash
dot agent suspend --all              # pause every agent of yours; or name them: claude, 4242
dot agent suspend --all --dry-run    # which ones, since when and where, and pause none
dot agent resume                     # let them go on; or name them
```

`suspend` sends the `STOP` signal to each agent and everything it started, and looks again until nothing new has started. They keep their memory and open files, and do nothing. `resume` continues exactly the processes it paused: a process has to have the same PID and start time, so that a PID another program has since got is left alone, and one that you had stopped before stays stopped. An agent started from a shell gives you the prompt back; after `resume`, type `fg` there.

Each incident leaves a folder only you can read, `~/.local/state/dot/agent/incidents/<time>-<pid>/`: `incident.json` ([schema](../schemas/cli/agent-incident.v1.schema.json)) with each agent, its processes, the directory it worked in, since when, and the mode and sandbox setting in force; and a copy of the AI policy. No command line, prompt, environment or secret is in it. Delete the folder when you are done.

What it does not do:

- It finds an agent by the name of its program, or of the script that `node`, `bun`, `deno` or Python runs, from the [roster](#the-roster). An agent under another name is not found, and another program with an agent's name is; `--dry-run` shows both.
- A process that an agent detached, so that it is no longer below it (a daemon, a tmux session), goes on. So does work on the vendor's servers.
- It cannot pause the agent it is run from, and says nothing about it. Use a terminal of your own.
- Ollama is not paused: it answers agents and takes no action itself.

## AI bill of materials

`dot agent export` prints what AI this machine runs as [CycloneDX](https://cyclonedx.org/) 1.6 JSON: the agents with their versions, the models their settings name and those Ollama holds, the MCP servers with version and digest where `dot`'s lock has one, and the skills, with which agent uses what. It holds no host or user name, no path, no secret, and of a server's command line only a package and its version. An agent whose settings name no model uses its vendor's default, which is not listed; a server or skill that belongs to one project is listed only if Claude Code has it on record.

```bash
dot agent export >ai-bom.json
```

## Risks and controls

The [OWASP Top 10 for Agentic Applications 2026](https://genai.owasp.org/resource/owasp-top-10-for-agentic-applications-for-2026/), what `dot` does about each, and the test that shows it. The [sandbox](#sandbox) is on for the agents that `dot` starts, unless you turn it off. The [policy](#enforced-policy) is off until you turn it on. A row that rests on one that is off is empty.

| Risk | Control | Not covered | Shown by |
| --- | --- | --- | --- |
| ASI01 Agent Goal Hijack | Limits what a hijacked agent can do: policy and sandbox. Hidden text in an MCP server's tool descriptions is reported (`dot mcp check --tools`) | Nothing recognises an injected instruction in a file or a page | [sandbox](../tests/unit/dot-cli/test_agent_sandbox.sh), [tool descriptions](../tests/unit/diagnostics/test_mcp_tools.sh) |
| ASI02 Tool Misuse and Exploitation | The policy allows tools, paths, hosts and commands for each mode; the system guard always refuses changes to system directories | A script the agent writes and then runs is not looked into | [hook](../tests/unit/dot-cli/test_dot_cli_hook_check.sh), [rules](../defaults/dot_local/share/dot-policy/eval_test.go), [system guard](../defaults/dot_local/share/dot-policy/system_test.go) |
| ASI03 Identity and Privilege Abuse | The sandbox hides credential stores and drops variables that look like secrets; delegation cannot reach a mode the role may not use | An agent acts as you, and can read its own sign-in | [sandbox](../tests/unit/dot-cli/test_agent_sandbox.sh), [delegation](../tests/unit/dot-cli/test_dot_agent_delegation.sh) |
| ASI04 Agentic Supply Chain Vulnerabilities | Installers checked against a pinned digest; MCP servers locked by version and digest, their tools compared with the approved ones; a bill of materials | What a skill or a plugin you add tells the agent to do | [installers](../tests/unit/dot-cli/test_lib_installer_digest.sh), [lock](../tests/unit/diagnostics/test_mcp_doctor_lock.sh), [tools](../tests/unit/diagnostics/test_mcp_tools.sh), [export](../tests/unit/dot-cli/test_agent_export.sh) |
| ASI05 Unexpected Code Execution | In the sandbox, code writes only to the workspace and cannot reach other programs | What it leaves in the workspace and you run later, outside | [sandbox](../tests/unit/dot-cli/test_agent_sandbox.sh) |
| ASI06 Memory and Context Poisoning | In the sandbox an agent cannot change its settings, instructions or skills; `dot agent skill check` finds a copy that differs | The memory and transcripts an agent keeps in its own folder | [sandbox](../tests/unit/dot-cli/test_agent_sandbox.sh), [skills](../tests/unit/dot-cli/test_agent_skill.sh) |
| ASI07 Insecure Inter-Agent Communication | Not covered | Agents pass each other files and command output, and nothing proves who wrote them | none |
| ASI08 Cascading Failures | Budgets block the next prompt when they are spent; `dot agent suspend --all` stops every agent at once | A wrong result that one agent hands to the next | [budgets](../defaults/dot_local/share/dot-policy/budget_test.go), [suspend](../tests/unit/dot-cli/test_agent_suspend.sh) |
| ASI09 Human-Agent Trust Exploitation | Not covered | Nothing checks what an agent tells you: read the diff, not its summary | none |
| ASI10 Rogue Agents | `dot ai status` shows every session, `dot ai inventory show` an agent off its pin, and `dot agent suspend` stops it and keeps the evidence | Nothing detects that an agent has gone wrong | [sessions](../tests/unit/dot-cli/test_dot_cli_hook.sh), [inventory](../tests/unit/dot-cli/test_ai_inventory.sh), [suspend](../tests/unit/dot-cli/test_agent_suspend.sh) |

`tests/unit/docs/test_agentic_risk_table.sh` fails when a risk is missing, a control names no test, or a test named here is gone.

## What `dot ai` contacts

`dot ai` sends no telemetry. By itself it contacts these hosts, and only for the command named:

| Command | Contacts |
| --- | --- |
| `dot ai install agy` | `antigravity.google` |
| `dot ai install amp` | `ampcode.com`, `static.ampcode.com` |
| `dot ai install claude` | `claude.ai` |
| `dot ai install goose` | `github.com` |
| `dot ai install hc` | `releases.herdr.dev` |
| `dot ai install kimi` | `code.kimi.com` |
| `dot ai install perplexity` | `releases.perplexity.ai` |
| `dot ai install codex`, when mise is missing | `github.com` |
| `dot ai check` | `127.0.0.1:3456` |
| `dot ai gateway serve` | `127.0.0.1:3456` |
| `dot ai gateway show` | `127.0.0.1:3456` |

`dot ai install codex` stands for every tool mise installs. With Homebrew, a missing mise comes from `brew install` instead. `dot ai update` contacts the hosts of the tools you have, by the same installers. `127.0.0.1:3456` is this machine: the gateway's own address (`DOT_AI_HOST` and `DOT_AI_PORT` move it). No other `dot ai` command contacts anything itself.

`tests/unit/qa/test_ai_egress.sh` holds the table to the code: it runs each command on a network that goes nowhere, with stand-ins for the agents and mise, records every name looked up and every connection tried, and fails when they differ from the table. Not covered by it, because other programs or servers decide:

- **The agents.** `dot ai run`, `start`, `login`, `ask` and the gateway start an agent, which contacts its vendor and whatever its tools do. `--no-network` ([sandbox](#sandbox)) cuts that off. `dot ai list`, `check` and `inventory show` ask each installed agent for its `--version`, and that is enough for some: on 2026-12-28 Continue's tried `api.continue.dev`, and Ollama's its own server on this machine.
- **mise**, which installs the other tools and looks up their versions (`dot ai install`, `dot ai update`) where they are published: npm, PyPI or GitHub.
- **The vendors' installers.** Each is checked against a pinned SHA-256 before it runs, and then downloads the tool from hosts of its vendor's choosing.
- **Redirects.** On 2026-12-28 `claude.ai` led to `downloads.claude.ai`, `code.kimi.com` to `cdn.kimi.com`, and GitHub's releases to `release-assets.githubusercontent.com`.
- **Your own hosts**: `--on` and `--fleet` use SSH to those in `fleet.toml`.
- **macOS**, where the test cannot run. The commands are the same scripts.

## Privacy and safety

- No AI tools are installed for you.
- No background services run by default; the gateway runs only while you keep `dot ai gateway serve` up.
- `DOTFILES_AI=0` turns the AI shell helpers off.
- The gateway runs on your Anthropic API key, read from the environment or `dot secret` and never written to disk by `dot ai`; your Claude subscription is used only on the explicit `DOT_AI_GATEWAY_SUBSCRIPTION=1` opt-in.
