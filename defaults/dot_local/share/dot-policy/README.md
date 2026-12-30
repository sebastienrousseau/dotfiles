# dot-policy

The AI policy evaluator ([ADR-025](../../../../docs/adr/ADR-025-enforced-ai-policy.md)).
`dot cli hook check`, the pre-tool hook of Claude Code, Codex and Gemini CLI,
runs it with the tool call on stdin; it decides the call by the active mode's
rules in `~/.config/dotfiles/ai-policy.toml` and prints a denial in the form
that agent reads. On a prompt (`UserPromptSubmit`, `BeforeAgent`) the same
hook runs it again, and the policy's `[budget]` decides: it asks
`dot-ai-tui cost --spend` what was spent, and warns at 80% or blocks at 100%. Policy format: [docs/AI.md](../../../../docs/AI.md#enforced-policy).

chezmoi builds it to `~/.local/bin/dot-policy` when Go is installed
(`run_onchange_27-build-dot-policy.sh.tmpl`).

```sh
go test -race ./...                                   # 100% of statements
go test -run '^$' -fuzz '^FuzzDecide$' -fuzztime 30s  # also FuzzParsePolicy, FuzzGlob
go test -run '^$' -bench . -benchtime 2000x           # one hook call, in process
echo '{"tool_name":"Write","tool_input":{"file_path":"a"},"cwd":"/w"}' |
  go run . check --agent claude --mode ask --policy /path/to/ai-policy.toml
```

| File | What |
| --- | --- |
| `main.go` | `check` and `validate`; the active mode; each agent's output form |
| `policy.go` | `ai-policy.v1`: parsing, validation, per-agent overrides |
| `budget.go` | `[budget]`: the spend, the verdict on a prompt and its output form |
| `floor.toml` | the deny-only floor `dot cli hook check` applies when there is no `ai-policy.toml` |
| `call.go` | what a call names: paths, commands (whatever the tool), hosts, and fields that are no text |
| `eval.go` | tool classes; the verdict on each of them |
| `paths.go` | each name of a path, where links lead, and searches that start above a denied path |
| `words.go` | the readings of a command line: without backslashes, `$'...'`, detours in paths, redirections |
| `starts.go` | where in a part of a command line a command may start: after `then`, behind `sudo -u root`, `xargs` or `bash -c` |
| `system.go` | the system guard, in force under every policy: no deleting, moving or changing permissions in a system directory |
| `glob.go` | the one glob syntax every list uses |
