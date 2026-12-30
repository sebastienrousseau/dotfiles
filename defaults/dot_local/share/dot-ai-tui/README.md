# dot-ai-tui

The screen of `dot ai`: threads with any coding agent, in the terminal. A
thread is a conversation with one agent in one folder. The person reads what
the agent does, answers what it asks, looks at the diff and commits it.
[docs/AI.md](../../../../docs/AI.md) is the guide for users.

It is written in Rust with
[petitcarnets](https://crates.io/crates/petitcarnets), its only dependency,
which has none itself. [ADR-026](../../../../docs/adr/ADR-026-terminal-programs-in-rust.md)
says why. It runs on macOS and Linux. An apply installs the signed binary of the
release, and compiles this folder only when it cannot.

| Command | What it does |
| :--- | :--- |
| `dot-ai-tui` | opens the screen, or goes back to the one there is |
| `dot-ai-tui -c`, `-r` | the same, at the latest thread of this folder, or at the list |
| `dot-ai-tui cost [options]` | what agent sessions cost: `dot ai cost show` |
| `dot-ai-tui watch` | follows the agents' states: `dot ai status --watch` |
| `dot-ai-tui --log-event …` | adds a run to the run log, for `dot-ai-log` |
| `dot-ai-tui --version` | prints `dot-ai-tui <version>` |
| `dot-ai-tui --help` | prints these commands; an unknown word is an error |

The status is 0, or 1 after a line `dot-ai-tui: <why>`. The screen needs a
terminal.

## How an agent is run

Always through `dot ai start` or `dot ai run`, so its sandbox, its policy and
its log are those of every other agent of `dot`.

| Agent | How they talk |
| :--- | :--- |
| Claude Code | its own stream of JSON lines |
| Codex | its app server |
| Goose, Kimi, Antigravity, OpenCode, Copilot, Qwen | the Agent Client Protocol |
| any other | `dot ai run <agent> <message>`, once for each message: it cannot ask, or be told more while it works |

Only agents that are installed are offered, each with the kinds of access it has.

| Access | What the agent may do without asking |
| :--- | :--- |
| Supervised | read |
| Auto-accept edits | also change files |
| Auto | what the agent's own reviewer lets pass |
| Full access | everything the sandbox lets it; never remembered for the next thread |

## Commands and keys

They are Claude Code's, and do the same whichever agent is loaded. Where an
agent has a way of its own, `dot ai` translates: `/compact` is a message to
Claude Code and a request of its protocol to Codex. A command that an agent has
besides stands below them in the menu. `?` shows them all.

| Command | What it does |
| :--- | :--- |
| `/clear`, `/resume`, `/ai`, `/model`, `/permissions` | new thread, your agents, the AI, its model, what it may do unasked |
| `/phone` | the same screen on a phone over SSH, or one thread in its AI's own app |
| `/rewind`, `/limit` | back to an earlier point, files too; stop the agent after so much money, time or steps |
| `/plan`, `/btw`, `/branch`, `/worktree` | a plan first, a question beside the work, a second thread from here, a thread in a copy of the project |
| `/diff`, `/commit`, `/push`, `/pr` | look at the changes and hand them on |
| `/compact`, `/context`, `/init`, `/memory`, `/simplify` | what the agent remembers, and what it is told |
| `/copy`, `/export`, `/history`, `/editor` | the last answer, the thread, an earlier message, your editor |
| `/usage`, `/status`, `/doctor`, `/mcp` | ask `dot`, whose answer is a page |
| `/open` | the agent's own screen, for what only it has: `/config`, `/hooks`, `/plugin`, `/logout` |
| `/exit` | leave |

A word that is no command goes to the agent as it was written.

| Key | What it does |
| :--- | :--- |
| `Enter`, `Shift+Enter` | send, new line (also `Ctrl+J` and `Alt+Enter`) |
| `/`, `@`, `$`, `?` | commands, files, skills, help |
| `Left`, `Tab`, `Ctrl+B` | your agents and threads: type to search, `Enter` opens |
| In the list: `Space` | Look at the thread, answer or write, and come back |
| In the list: `Ctrl+X`, `Ctrl+T`, `Ctrl+R` | Stop the agent, and at the second time delete the thread; keep it on top; rename it |
| `Alt+1` to `Alt+9`, `Alt+Up`, `Alt+Down` | the thread at that place, the one above, the one below |
| `Alt+P`, `Shift+Tab` | model (from the list, or any name), access |
| `y`, `a`, `n`, `v` | answer a question: yes, for this session, no, read it all; a yes opens a question that is not all in sight |
| `Ctrl+R`, `Ctrl+G` | an earlier message, your editor |
| `Ctrl+O`, `Ctrl+T`, `Ctrl+L` | the work of a turn, the panel, draw anew |
| `PgUp`, `PgDn`, wheel | scroll |
| `Esc` | stop the agent; twice: empty the box |
| `Ctrl+C`, `Ctrl+D` | close, empty the box, stop, then leave; leave |

## The screen stays

Where there is tmux, the screen runs in a server of its own (`tmux -L dot-ai`),
which has no bar and no keys. A window that closes, or an SSH connection that
breaks off, leaves the screen and its agents at work. `dot ai` from any window
shows the same screen in that window's size, and tells it through
`~/.local/state/dot-ai/screen.sock` which folder the person is in. `Ctrl+D`
closes the window; when no agent works the screen ends too. It does not outlive
a restart of the computer: the threads do.

## Environment

- `HOME`, `PATH`, `TZ`, and `NO_COLOR` for a screen without colour.
- `DOT_AI_TMUX=0`: without tmux, so the agents end with the window.
- `VISUAL`, else `EDITOR`, else `vi`: the editor.
- `XDG_STATE_HOME`: the threads, in `dot-ai/threads`, for their owner alone.
- `XDG_CONFIG_HOME`: the active theme, `dotfiles/palette.env`. It is used only
  on a terminal of its kind, dark or light.
- `XDG_CACHE_HOME`: the index of the costs. `XDG_DATA_HOME`: the run log.
- `XDG_RUNTIME_DIR`, else `TMPDIR`: the socket of `watch`.
- `CLAUDE_CONFIG_DIR`, `CODEX_HOME`: where those two keep their transcripts.

It sets `DOT_AI_RAW` and `DOT_AGENT_NO_TMUX` for the agents it starts.

Each agent runs in a process group of its own, which ends with its thread or
the screen, however that ends: with tmux that is at `Ctrl+D` once none works. An agent that starts a session of its own
(`setsid`) leaves the group: on Linux the sandbox still ends it, on macOS
nothing does, so look for it with `ps`.

[FEATURES.md](FEATURES.md) has every feature and the tests that hold it.

## Development

Rust 1.86 or later. Everything runs from this folder.

```bash
cargo build --release --locked            # what an apply compiles
cargo test                                # all tests; no real agent is started
cargo bench                               # the time of each feature; status 1 when one is over its limit
cargo clippy --all-targets -- -D warnings
cargo fmt --check
cargo llvm-cov --all-targets --show-missing-lines  # names no line of src/
cargo +nightly fuzz run fuzz_transcript   # also fuzz_cost_index, fuzz_event
```

| Folder | What is in it |
| :--- | :--- |
| `src/screen/` | the screen: each part draws itself; `commands.rs` has the commands, `keys.rs` the keys |
| `src/provider/` | one file for each protocol: lines in, events out |
| `src/conversation.rs`, `src/threads.rs` | a thread while it runs, and on disk |
| `src/cost/`, `src/watch/` | the agents' own files, what they cost, their states |

| Tests | What they do |
| :--- | :--- |
| beside each part in `src/` | the part alone, and the screen on a terminal in memory |
| `tests/program.rs` | the built program: commands, statuses, signals |
| `tests/real_dot.rs` | the screen with the real `dot` and a stand-in agent of each protocol |
| `tests/cost_golden.rs` | every cost report, against what the Go program printed |
| `tests/features.rs` | every test that FEATURES.md names exists |

An apply leaves the tests out. A new file of tests must match the names in
`defaults/.chezmoiignore.tmpl`, `helper-source-hashes` and
`dot_helper_source_digest`, or the release's binary is refused as built from
other source.
