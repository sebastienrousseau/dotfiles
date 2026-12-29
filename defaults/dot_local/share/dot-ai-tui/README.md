# dot-ai-tui

The `dot ai` cockpit — a chat-centric
[Bubble Tea](https://github.com/charmbracelet/bubbletea) TUI for your AI
tools. Pick a tool on the left, chat with it on the right (prompts run
through `dot ai <tool>` and stream back live), and watch the gateway,
today's spend and the live agent sessions (`3 agents · 1 blocked`, the
ones `dot ai status` lists) in the header. Every action shells out to a `dot ai` verb
so behaviour has a single source of truth. Deployed to
`~/.local/bin/dot-ai-tui`.

| Pane | Keys |
| :--- | :--- |
| roster | `↑`/`k` `↓`/`j` move · `⏎` open the tool's native session · `tab` / `p` quick chat · `/` command palette · `m` cycle model · `s` serve / stop · `i` install · `r` refresh · `c` / `v` / `d` jump to corralctl / passmcp / draft · `h`/`l` (or `←`/`→`) pick a control-centre action and `1`-`6` run one · `0`/`backspace` clear the console · `b` show / hide the btop deck · `x` then `x` again within 5s: SIGTERM the selected tool's busiest process (any other key cancels; refused if the PID's start time or program changed) · `q`/`esc` quit |
| chat | type and `⏎` to send · `/` opens the palette (`↑`/`↓`, `tab` completes, `⏎` runs) · `esc` back to the roster |
| slash | `/help` `/model [name\|default]` `/style [name\|off]` `/tool <name>` `/save` `/resume` `/clear` `/serve` `/cost` `/exit` |

Configuration is by environment: `DOT_AI_HOST` / `DOT_AI_PORT` (gateway,
default `127.0.0.1:3456`), `XDG_DATA_HOME` (`dotfiles-ai.db` for cost and
recent runs), `XDG_STATE_HOME` (saved session), `CLAUDE_CONFIG_DIR` /
`CODEX_HOME` (session transcripts, default `~/.claude` and `~/.codex`).
`DOT_AI_SNAPSHOT=1` prints one static frame sized from `COLUMNS` × `LINES`
(default 100×28; add `DOT_AI_SPLASH=1` for the empty state) — used by
previews and by CI, where there is no terminal.

With `claude` or `codex` selected, the sessions table lists that agent's
sessions written in the last 24h, read from the transcripts each CLI keeps
on disk: state (`working`, `tool:<name>`, `idle`), project, branch, model,
context size (and fill, where Codex reports its window) and output tokens.
Only metadata is read — never prompts, replies or tool output. Transcripts
are tailed every 2s off the UI goroutine; `≥` marks a Claude total from a
file too large to read whole (first read is capped at 4 MiB).

`dot-ai-tui watch` (`dot ai status --watch`) listens for the agent events each
agent's hook sends (`dot cli hook run`, see `dot cli hook install`) on
`$XDG_RUNTIME_DIR/dot/agent-events.sock` (`$TMPDIR` on macOS), prints each
change of state, and posts a desktop notification when a session becomes
blocked on a permission prompt or a question, at most once per session
every 30 s. It starts from the state files the hook writes, so it knows the
sessions already running; the hook never starts it.

`dot-ai-tui cost` (`dot ai cost show`) reports what agent sessions cost:
per agent, host, day, model or session (`--by`), or one session by model
(`--session ID`), over `--days N` (default 30); `--json` prints
`ai/cost-report.v1`. It prices each request in the Claude Code and Codex
transcripts at API list prices (`prices.go`), adds what Claude Code's own
cost figure reports beyond its transcripts, and counts the gateway's usage
log and other delegates' runs from `dotfiles-ai.db`. An index in
`$XDG_CACHE_HOME/dot/ai/cost-index.json` keeps each file's offset, so after
the first run only what was appended is read.

See [FEATURES.md](FEATURES.md) for the full feature → test matrix.

## Development

Go MSRV: **1.26** (`go.mod`). Everything below runs from this directory.
`sqlite3` on `PATH` makes the cost/recent-runs tests deterministic (they
skip the DB paths without it).

```bash
go build -o ~/.local/bin/dot-ai-tui . # build the binary chezmoi deploys
go test ./...                         # unit, regression, example + fuzz-corpus replay
go test -race -count=3 ./...
go test -coverprofile=cov.out ./... && go tool cover -func=cov.out | tail -1   # gate: >= 98%
go test -bench . -benchtime=1x -run '^$' ./...   # every benchmark once (CI smoke)
go test -bench . -run '^$' ./...                 # real numbers
go vet ./... && staticcheck ./... && golangci-lint run ./...
DOT_AI_SNAPSHOT=1 go run .            # render one frame without a terminal
```

### Fuzzing

Twelve native Go fuzz targets cover every input-transforming surface —
chroma highlighting of model output, prompt flattening, slash-command
parsing, the `/` palette, list windowing, transcript layout, session
JSON, sqlite3 output scrubbing, gateway configuration, the whole key
handler at arbitrary terminal sizes, the model cycle, and the agent-event
datagrams `watch` reads. Every `go test`
run replays the seed corpus plus the committed crashers under
`testdata/fuzz/<Target>/` (today `FuzzHighlight` and
`FuzzRenderTranscript`). The ClusterFuzzLite / OSS-Fuzz build
(`fuzz/oss-fuzz/build.sh`) cannot import this `package main` module, so it
compiles `FuzzAI*` ports of these parsers from the repo's `fuzz/` package
with libFuzzer.

```bash
go test -run '^$' -fuzz=FuzzHighlight          -fuzztime=30s ./...   # fenced-code highlighter
go test -run '^$' -fuzz=FuzzBuildPrompt        -fuzztime=30s ./...   # multi-turn prompt flattening
go test -run '^$' -fuzz=FuzzHandleSlash        -fuzztime=30s ./...   # slash commands
go test -run '^$' -fuzz=FuzzPalette            -fuzztime=30s ./...   # `/` palette filtering
go test -run '^$' -fuzz=FuzzWindowRows         -fuzztime=30s ./...   # roster list windowing
go test -run '^$' -fuzz=FuzzRenderTranscript   -fuzztime=30s ./...   # transcript / splash layout
go test -run '^$' -fuzz=FuzzParseSession       -fuzztime=30s ./...   # session.json decoder
go test -run '^$' -fuzz=FuzzFilterSqliteOutput -fuzztime=30s ./...   # sqlite3 output scrubber
go test -run '^$' -fuzz=FuzzGatewayURL         -fuzztime=30s ./...   # DOT_AI_HOST/PORT → URL
go test -run '^$' -fuzz=FuzzModelKeys          -fuzztime=30s ./...   # full key handler + resize
go test -run '^$' -fuzz=FuzzModelCycle         -fuzztime=30s ./...   # `m` model cycle
go test -run '^$' -fuzz=FuzzParseAgentEvent    -fuzztime=30s ./...   # agent-event datagrams (watch)
go test -run '^Fuzz' -v ./...                                         # replay every corpus, no fuzzing
```

Crashers found so far and fixed (kept as regression corpus):
`FuzzHighlight` — a 5 000-character fence language tag stalled every render
for 13 s (chroma's registry scan is linear in the tag length; tags are now
validated and memoised); `FuzzRenderTranscript` / `FuzzModelKeys` (corpus
kept under `FuzzRenderTranscript`): a 12-row terminal with the palette open and recent runs present asked the
splash for a negative height and panicked.

### Testing model

- The model is driven directly with `tea.Msg` values (`tea.KeyMsg`,
  `tea.WindowSizeMsg`, `refreshMsg`, `streamMsg`) and asserted on
  `Update` / `View` output; shell-outs go through the `execCommand` seam
  and are stubbed, the gateway is an `httptest` server, sqlite is a
  temp file.
- `main` is covered through the `exit` / `runProgram` seams; the alt-screen
  program start is exercised headless in `TestRunNoTTY`.
- `FEATURES.md` is machine-checked: `TestFeatureMatrixComplete` fails when a
  listed test does not exist, and `TestFeatureMatrixCoversEveryFuzzAndBenchmark`
  fails when a harness is missing from the matrix.

### CI

`.github/workflows/go-tests.yml` runs on every change to a Go module: gofmt, `go vet`, staticcheck, golangci-lint, the test suite with
a 98% coverage gate (MSRV and stable Go), a one-iteration benchmark smoke
and a fuzz-corpus replay.
