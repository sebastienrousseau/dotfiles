# Session Names

A session's name says which AI tool, which repository and, for a second session, which role. What changes (its state, model or host) is kept in tmux options and shown in the bar, so a session is never renamed. A name has at most 24 characters, so it fits a window of a quarter of the screen.

## The Grammar

```bnf
<session>    ::= <owner> "-" <repository> [ "-" <role> ] [ "-" <number> ]     at most 24 characters
<owner>      ::= "MASTER" | <code>          you, or the AI tool: a code of the table below
<repository> ::= 1 to 10 of a-z 0-9 -       see "The Repository"
<role>       ::= one word of the table of roles
<number>     ::= "2" | "3" | ... | "9"      only when the name before it is taken
```

An AI tool's name matches `^[A-Z]{3}-[a-z0-9][a-z0-9-]{0,19}$`, and yours matches `^MASTER-[a-z0-9][a-z0-9-]{0,16}$`.

| Name | Characters | Valid | Why |
| --- | --- | --- | --- |
| `CLA-dotfiles` | 12 | Yes | Claude Code in `dotfiles` |
| `OAI-dotfiles-review` | 19 | Yes | Codex, a second session that reviews |
| `CLA-beonu-core-release-2` | 24 | Yes | The longest name an AI tool can have |
| `MASTER-dotfiles` | 15 | Yes | Your own session |
| `MASTER-beonu-core-release` | 25 | No | `MASTER` leaves 6 characters for a role beside a repository of 10 |
| `CLA-dotfiles-rev` | 16 | No | `rev` is not a role; `review` is |
| `CLA:dotfiles`, `CLA-api.v2` | 12, 10 | No | tmux reads what follows `:` as a window and what follows `.` as a pane |

herdr-core takes no capitals, so there the same names are in small letters.

## The Repository

The name of the repository's folder, in small letters, with a dash for anything but a letter or a digit. One of up to 10 characters stays as it is. A longer one keeps its beginning and up to five letters of its last word:

| Repository | In the name |
| --- | --- |
| `dot-top` | `dot-top` |
| `beonux-core` | `beonu-core` |
| `beonux-terminal` | `beon-termi` |
| `petitcarnets` | `petitcarne` |

Two repositories can end up the same: among 358 on 2026-12-31, six do, in two groups. `@dot_repo` holds the full path, so an agent never joins the session of another repository: it gets a number.

## The Options

| Option | Holds |
| --- | --- |
| `@dot_agent_bin` | The program, such as `claude` |
| `@dot_repo` | The repository's full path |
| `@dot_role` | The role; not set for the first session |
| `@dot_sandbox` | `on` when the agent was started in the sandbox |

A script asks for these and never cuts a name into parts, because a repository's name may hold a dash or end in a role's word.

```bash
tmux list-sessions -f '#{==:#{@dot_role},review}' -F '#{session_name} #{@dot_repo}'
```

## The Rules for Scripts

- **Exact names:** write `-t "=NAME:"`. With `-t NAME`, tmux takes the first session that begins with the name: ending `CLA-dotfiles` ended `CLA-dotfiles-review`.
- **Yours are yours:** nothing ends a `MASTER` session by itself. `tmks`, which you type, ends your other sessions and leaves agents running.
- **A second agent in one repository works in its own git worktree,** so two never write the same files.

## Start One

Type the tool's name in bash, zsh, fish, Nushell or PowerShell: `claude`, `codex`, `opencode`. It starts or joins the session of the repository you are in. A tool that is only asked for something, such as `opencode models`, runs where you are. `DOT_AGENT_NO_TMUX=1` before the name starts it without a session.

`dot ai start --role review claude` starts a second one, `dot ai start --bg --role test codex` one in the background, and `tmux-sessionizer` your own. A session from before these names is joined while it is in use, so nothing has to be stopped.

## See What They Do

- **The bar** names the session and what its agent does: `CLA-dotfiles · running`. `blocked` means that it waits for you, `idle` that it is done, `error` that its turn failed. Below 60 columns the name has the place alone.
- **`tmux-sessionizer`** lists all of them with their state, and shows the screen of the one you are on.
- **`tmux-sessionizer --clean`** names the agents' sessions that are over, and `--clean --yes` ends them: the agent has ended, only a shell is left and nobody looks at it. It never ends a `MASTER` session.

The state comes from the hook that `dot cli hook install` adds to Claude Code, Codex and Gemini CLI. A session without one shows no state.

## Over SSH

- **The same names:** log in to the other computer and type the tool's name there. When the line drops, the agent works on; log in again, type the same, and you are back in it.
- **The computer comes first:** in a tmux on another computer the bar shows `beonux-a9: CLA-dotfiles`.
- **All computers in one list:** set `TMUX_SESSIONIZER_HOSTS="a9 mac"` to the names that `ssh` knows, and press `Ctrl-R` in `tmux-sessionizer`. Their sessions join the list with their state, and `Enter` opens one in a new window. It asks only then, for three seconds at most, and never for a password. In that window two tmux are at work: press the prefix twice for the inner one.
- **Copying reaches the computer you sit at:** tmux and Neovim send what you copy through the terminal itself (OSC 52), without X11 or `xclip`. So does an AI tool that copies. Ghostty, Kitty and WezTerm take it.
- **Pasting is your terminal's:** use its own key. A program on another computer cannot read your clipboard, so an agent there never sees a password you copied.
- **New terminals work everywhere:** `ssh` tells the other computer `xterm-256color`, because few know `xterm-ghostty` or `xterm-kitty` and tmux does not open for a name it does not know.

## The Roles

| Role | What it does |
| --- | --- |
| `boss` | You as the one who approves plans, merges and exceptions |
| `human` | A person's terminal inside the work |
| `orch` | Coordinates: hands out tasks and follows the state of the agents |
| `plan` | Turns requirements into specifications, tasks and milestones |
| `arch` | Designs the architecture, interfaces and data models |
| `ui` | Screens, layout, styling and accessibility |
| `code` | Writes features and application code |
| `edit` | Refactors, simplifies or cleans up existing code |
| `test` | Writes and runs unit, integration and end-to-end tests |
| `review` | Reads diffs, holds them to the standards and looks for edge cases |
| `debug` | Isolates bugs, reads stack traces and applies fixes |
| `perf` | Profiles time, memory and size |
| `sec` | Security audits, threat models and dependency checks |
| `data` | Database schemas, migrations, queries and pipelines |
| `api` | REST, GraphQL, gRPC and MCP interfaces |
| `ops` | CI/CD, containers, infrastructure and cloud |
| `release` | Versions, changelogs, tags and roll-outs |
| `monitor` | Watches logs, telemetry and alerts |
| `docs` | READMEs, API specifications and inline documentation |
| `eval` | Measures model output, prompts and agents |
| `search` | Gathers outside context, documentation and a code index |
| `shell` | A plain terminal for commands beside an agent |

## The Codes

The codes come from `plugins/ai/roster.toml`, and `tools/docs/gen_roster.py` refuses two tools with the same one.

| Code | Tool | Program |
| --- | --- | --- |
| `AGY` | Antigravity CLI | `agy` |
| `AID` | Aider | `aider` |
| `AMP` | Amp | `amp` |
| `AMZ` | Amazon Q / Kiro CLI | `kiro-cli` |
| `AUT` | Autohand Code | `autohand` |
| `CLA` | Claude Code | `claude` |
| `CLN` | Cline CLI | `cline` |
| `CNT` | Continue CLI | `cn` |
| `COP` | Copilot CLI | `copilot` |
| `CRU` | Crush | `crush` |
| `CUR` | Cursor Agent CLI | `cursor-agent` |
| `DEV` | Devin CLI | `devin` |
| `GEM` | Gemini CLI | `gemini` |
| `GOO` | Goose | `goose` |
| `GRK` | Grok Build CLI | `grok` |
| `HER` | Hermes Agent | `hermes` |
| `KIL` | Kilo CLI | `kilo` |
| `KIM` | Kimi CLI | `kimi` |
| `LCP` | llama.cpp | `llama-cli`, `llama-server` |
| `LMS` | LM Studio CLI | `lms` |
| `MASTER` | You: a session without an AI tool | None |
| `MLX` | Apple MLX | `mlx_lm.chat`, `mlx_lm.server` |
| `OAI` | Codex CLI | `codex` |
| `OCW` | OpenClaw | `openclaw` |
| `OLM` | Ollama | `ollama` |
| `OPC` | OpenCode | `opencode` |
| `ORT` | Local API router or proxy | None |
| `PPX` | Perplexity CLI | `perplexity` |
| `QWN` | Qwen Code | `qwen` |
| `VLM` | vLLM | `vllm` |
| `WND` | Windsurf CLI | `windsurf` |
