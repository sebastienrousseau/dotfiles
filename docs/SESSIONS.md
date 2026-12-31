# Session Names

A session's name says three things that do not change: which AI tool, which repository and, for a second session, which role. What changes (its state, model or host) is kept in tmux options and shown in the bar, so a name never has to be renamed.

## The Grammar

```bnf
<session>    ::= <agent> | <person>
<agent>      ::= <code> "-" <repository> [ "-" <role> ] [ "-" <number> ]
<person>     ::= <repository>
<code>       ::= three capitals of the table below
<repository> ::= 1 to 32 of A-Z a-z 0-9 _ -        (the folder's name; . and : become _)
<role>       ::= one word of the table of roles
<number>     ::= 2, 3, 4, ...                      (only when the name before it is taken)
```

An agent's name matches `^[A-Z]{3}-[A-Za-z0-9_-]{1,44}$`. A name without a code is yours, and no script ends it.

| Name | Valid | Why |
| --- | --- | --- |
| `CLA-dotfiles` | Yes | Claude Code in `dotfiles` |
| `OAI-dotfiles-review` | Yes | Codex, a second session that reviews |
| `AGY-dot-top-2` | Yes | Antigravity in `dot-top`, when `AGY-dot-top` is taken |
| `dotfiles` | Yes | Your own session |
| `CLA-dotfiles-rev` | No | `rev` is not a role; `review` is |
| `cla-dotfiles` | No | Small letters: only herdr-core uses them, which takes no capitals |
| `CLA:dotfiles`, `CLA-api.v2` | No | tmux reads what follows `:` as a window and what follows `.` as a pane |

A repository's name may hold a dash or end in a role's word, so a script never cuts a name into parts: it asks for the options.

## The Options

| Option | Holds |
| --- | --- |
| `@dot_agent_bin` | The program, such as `claude` |
| `@dot_repo` | The repository's full path |
| `@dot_role` | The role; not set for the first session |
| `@dot_sandbox` | `on` when the agent was started in the sandbox |

```bash
tmux list-sessions -f '#{==:#{@dot_role},review}' -F '#{session_name} #{@dot_repo}'
```

## The Rules for Scripts

- **Exact names:** write `-t "=NAME:"`. With `-t NAME`, tmux takes the first session that begins with the name: ending `CLA-dotfiles` ended `CLA-dotfiles-review`.
- **Your sessions are yours:** `tmks` ends your other sessions and leaves agents running.
- **A second agent in one repository works in its own git worktree,** so two never write the same files.

## Start One

`claude`, `codex` and `agy` start or join the session of the repository you are in. `dot-agent-session --role review claude` starts a second one, and `dot ai start --bg claude` one in the background. A session from before these names is joined while its agent runs, so nothing has to be stopped.

## The Roles

| Role | What it does |
| --- | --- |
| `orch` | Coordinates: hands out tasks and follows the state of the agents |
| `plan` | Turns requirements into specifications, tasks and milestones |
| `arch` | Designs the architecture, interfaces and data models |
| `code` | Writes features and application code |
| `edit` | Refactors, optimises or cleans up existing code |
| `test` | Writes and runs unit, integration and end-to-end tests |
| `review` | Reads diffs, holds them to the standards and looks for edge cases |
| `debug` | Isolates bugs, reads stack traces and applies fixes |
| `sec` | Security audits, threat models and dependency checks |
| `ops` | CI/CD, containers, infrastructure and deployments |
| `docs` | READMEs, API specifications and inline documentation |
| `data` | Database schemas, migrations, queries and pipelines |
| `eval` | Measures model output, prompts and agents |
| `search` | Gathers outside context, documentation and a code index |
| `shell` | A terminal for a person: to step in or take over |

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
