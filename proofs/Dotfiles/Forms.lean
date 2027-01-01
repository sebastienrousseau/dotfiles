/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Options
import Dotfiles.Reads

/-! What each form of a reading command answers.

`Reads` says when such a command succeeds and that it changes nothing. Here is
what its options, its words and the variables it reads make of the answer: the
kind of it, a phrase that is in it, and each file that it writes because it was
asked to. `tests/framework/read_forms.py` gives every form to the real command,
and the same command without the options, so that an option that does nothing is
seen. The weight is in that replay; the theorems say that no option is left out
unnoticed, and what holds for all forms.
-/

namespace Dotfiles.Forms

/-- What is printed on standard output: one JSON value, one on each line, text
for a person, or nothing. -/
inductive Answer where
  | json | lines | text | nothing
  deriving Repr, DecidableEq

def Answer.name : Answer → String
  | .json => "json"
  | .lines => "lines"
  | .text => "text"
  | .nothing => "nothing"

structure Form where
  command : String
  words : List String := []
  /-- a variable, or what the test puts into the home -/
  given : String := ""
  /-- a phrase of the answer, or of what is said on standard error -/
  shows : String
  ok : Bool := true
  answer : Answer := .text
  /-- the option names what the command does without it as well -/
  usual : Bool := false
  /-- what it writes: `+` a new file or folder, `~` a changed one -/
  writes : List String := []
  /-- the rows of docs/reference/FEATURE-MATRIX.md that it stands for -/
  stands : List String := []
  deriving Repr, DecidableEq

/-- Every form, by command. -/
def forms : List Form :=
  [{ command := "agent budget show", words := ["--json"], shows := "\"given\": \"budget --json\"", answer := .json },
   { command := "agent card check", words := ["--json"], shows := "\"specVersion\": \"0.3\"", answer := .json },
   { command := "agent card check", shows := "Spec version 0.3", stands := ["dot agent card check: (default)"] },
   { command := "agent card show", words := ["--json"], shows := "\"name\": \"dotfiles-agent\"", answer := .json,
      stands := ["dot agent card show: --json"] },
   { command := "agent card show", words := ["--a2a"], shows := "A2A v0.3 Agent Card",
      stands := ["dot agent card show: --a2a"] },
   { command := "agent card show", given := "AGENT_CARD_CONFIG=~/own.json", shows := "own-card",
      stands := ["dot agent card show: AGENT_CARD_CONFIG overrides the card file"] },
   { command := "agent card show", shows := "Name dotfiles-agent",
      stands := ["dot agent card show: (default table)"] },
   { command := "agent card show", words := ["--a2a", "--json"], shows := "\"url\"", answer := .json,
      stands := ["dot agent card show: --a2a --json"] },
   { command := "agent check", shows := "Default profile ask",
      stands := ["dot mode doctor → dot agent check: (default)"] },
   { command := "agent context check", shows := "in sync with CLAUDE.md",
      stands := ["dot agents check → dot agent context check: (in sync, exit 0)"] },
   { command := "agent context show", shows := "agents-md",
      stands := ["dot agents list → dot agent context show: (default)"] },
   { command := "agent mode list", shows := "current", stands := ["dot mode list → dot agent mode list: (default)"] },
   { command := "agent mode show", shows := "missing argument", ok := false, answer := .nothing,
      stands := ["dot mode show → dot agent mode show: <unknown> (exit 1) / missing name (exit 1)"] },
   { command := "agent mode show", words := ["ask"], shows := "read-only",
      stands := ["dot mode show → dot agent mode show: <profile>"] },
   { command := "agent mode show", words := ["nosuch"], shows := "Unknown agent profile: nosuch", ok := false,
      answer := .nothing,
      stands := ["dot mode show → dot agent mode show: <unknown> (exit 1) / missing name (exit 1)"] },
   { command := "agent mode show", words := ["ask"], given := "AGENT_PROFILE_CONFIG=~/missing.json",
      shows := "Agent profile config not found", ok := false, answer := .nothing },
   { command := "agent skill check", words := ["--json"], shows := "\"schema\":\"agent/skills.v1\"",
      answer := .json },
   { command := "agent skill list", words := ["--json"], shows := "\"schema\":\"agent/skills.v1\"", answer := .json },
   { command := "agent status", shows := "Approval manual",
      stands := ["dot mode current → dot agent status: (default)"] },
   { command := "ai ask", shows := "missing question", ok := false, answer := .nothing,
      stands := ["dot ai ask: \"<question>\" (usage without question)",
      "dot ai-query → dot ai ask: deprecated alias of ai ask (usage without question)"] },
   { command := "ai cost show", words := ["--by", "model"], shows := "\"given\": \"cost --by model\"",
      answer := .json },
   { command := "ai cost show", words := ["--session", "s1"], shows := "\"given\": \"cost --session s1\"",
      answer := .json },
   { command := "ai cost show", words := ["--days", "7"], shows := "\"given\": \"cost --days 7\"", answer := .json },
   { command := "ai cost show", words := ["--json"], shows := "\"given\": \"cost --json\"", answer := .json },
   { command := "ai cost show", words := ["--runs", "1"], shows := "\"given\": \"cost --runs 1\"", answer := .json },
   { command := "ai cost show", words := ["--since", "2026-01-01"], shows := "\"given\": \"cost --since 2026-01-01\"",
      answer := .json },
   { command := "ai gateway export", words := ["--output", "-"], given := "one request", shows := "m1",
      answer := .json, usual := true },
   { command := "ai gateway export", words := ["--output", "out.jsonl"], given := "one request", shows := "1 span",
      answer := .nothing, writes := ["+ Code/app/out.jsonl"] },
   { command := "ai gateway export", words := ["--since", "2026-12-02"], given := "one request", shows := "",
      answer := .nothing },
   { command := "ai gateway export", words := ["--since", "2026-11-30"], given := "one request", shows := "m1",
      answer := .json, usual := true },
   { command := "ai gateway export", words := ["--json"], given := "one request", shows := "it needs --output",
      ok := false, answer := .nothing },
   { command := "ai gateway show", words := ["--json"], shows := "\"by_model\"", answer := .json },
   { command := "ai inventory show", words := ["--json"], shows := "\"schema\":\"ai/inventory.v1\"",
      answer := .json },
   { command := "ai list", shows := "cached for 300s", writes := ["+ .cache/dotfiles/ai/status.tsv"],
      stands := ["dot ai list: (status table, cached probes)"] },
   { command := "ai list", given := "DOT_AI_STATUS_TTL=0", shows := "cached for 0s",
      writes := ["+ .cache/dotfiles/ai/status.tsv"],
      stands := ["dot ai list: DOT_AI_STATUS_TTL / DOT_AI_PROBE_JOBS control the probe cache"] },
   { command := "ai list", given := "DOT_AI_STATUS_TTL=60 DOT_AI_PROBE_JOBS=1", shows := "cached for 60s",
      writes := ["+ .cache/dotfiles/ai/status.tsv"],
      stands := ["dot ai list: DOT_AI_STATUS_TTL / DOT_AI_PROBE_JOBS control the probe cache"] },
   { command := "ai open", words := ["--continue"], given := "a terminal", shows := "continue" },
   { command := "ai open", words := ["--resume"], given := "a terminal", shows := "resume" },
   { command := "ai open", words := ["--json"], given := "one session", shows := "\"session_id\": \"s1\"",
      answer := .json },
   { command := "ai pattern export", words := ["review", "--hc"], shows := "templates/review.md",
      writes := ["+ .config/herdr-core/templates/review.md"] },
   { command := "ai pattern export", words := ["review", "--hc", "--agent", "claude"], shows := "templates/review.md",
      writes := ["+ .config/herdr-core/templates/review.md"] },
   { command := "ai pattern list", shows := "architect",
      stands := ["dot patterns list → dot ai pattern list: (default)"] },
   { command := "ai pattern list", given := "XDG_CONFIG_HOME=~/other", shows := "None",
      stands := ["dot patterns list → dot ai pattern list: XDG_CONFIG_HOME/ai/patterns is the pattern directory"] },
   { command := "ai pattern show", words := ["review"], shows := "Pattern: review",
      stands := ["dot patterns view → dot ai pattern show: <name>"] },
   { command := "ai pattern show", shows := "missing pattern name", ok := false, answer := .nothing,
      stands := ["dot patterns view → dot ai pattern show: (no name, exit 1) / unknown pattern"] },
   { command := "ai pattern show", words := ["nosuch"], shows := "Pattern not found", ok := false, answer := .nothing,
      stands := ["dot patterns view → dot ai pattern show: (no name, exit 1) / unknown pattern"] },
   { command := "ai policy check", words := ["--policy", "own.toml"], shows := "own.toml", answer := .json },
   { command := "ai policy show", words := ["--agent", "claude"], shows := "\"given\": \"show --agent claude\"",
      answer := .json },
   { command := "ai policy show", words := ["--mode", "ask"], shows := "\"given\": \"show --mode ask\"",
      answer := .json },
   { command := "ai policy show", words := ["--policy", "own.toml"], shows := "\"given\": \"show --policy own.toml\"",
      answer := .json },
   { command := "ai status", words := ["--json"], given := "one session", shows := "\"session_id\": \"s1\"",
      answer := .json,
      stands := ["dot ai status: agent sessions of the last 24 h and their state (`--json`: the records)"] },
   { command := "ai status", words := ["--fleet"], given := "one session", shows := "HOST" },
   { command := "ai status", words := ["--watch"], shows := "\"given\": \"watch\"", answer := .json },
   { command := "ai status", given := "one session", shows := "claude",
      stands := ["dot ai status: agent sessions of the last 24 h and their state (`--json`: the records)"] },
   { command := "ai status", shows := "No agent sessions in the last 24 hours",
      stands := ["dot ai status: agent sessions of the last 24 h and their state (`--json`: the records)"] },
   { command := "attest export", words := ["--json"], shows := "\"dotfiles_version\"", answer := .json,
      writes := ["+ .local/state/dot/attest/attestations/workstation-attestation.json"] },
   { command := "attest export", words := ["--fleet-store", "store"], shows := "store/default/",
      writes := ["+ .local/state/dot/attest/attestations/workstation-attestation.json",
      "+ Code/app/store/default/HOST/workstation-attestation-TIME.json",
      "+ Code/app/store/default/HOST/workstation-attestation.json"] },
   { command := "attest export", words := ["--fleet-store", "store", "--fleet-id", "a"], shows := "store/a/",
      writes := ["+ .local/state/dot/attest/attestations/workstation-attestation.json",
      "+ Code/app/store/a/HOST/workstation-attestation-TIME.json",
      "+ Code/app/store/a/HOST/workstation-attestation.json"] },
   { command := "attest show", words := ["--json"], shows := "\"dotfiles_version\"", answer := .json },
   { command := "attest show", words := ["--write", "own.json"], shows := "own.json",
      writes := ["+ Code/app/own.json"] },
   { command := "attest show", words := ["--verify"], shows := "Attestation Verification" },
   { command := "attest show", words := ["--max-age", "30"], shows := "--max-age 30" },
   { command := "attest show", words := ["--fleet-store", "store"], shows := "store/default/",
      writes := ["+ Code/app/store/default/HOST/workstation-attestation-TIME.json",
      "+ Code/app/store/default/HOST/workstation-attestation.json"] },
   { command := "attest show", words := ["--fleet-store", "store", "--fleet-id", "a"], shows := "store/a/",
      writes := ["+ Code/app/store/a/HOST/workstation-attestation-TIME.json",
      "+ Code/app/store/a/HOST/workstation-attestation.json"] },
   { command := "attest verify", words := ["--json"], shows := "\"verified\": true", answer := .json },
   { command := "attest verify", words := ["--max-age", "30"], shows := "--max-age 30" },
   { command := "cli completion show", words := ["bash"], shows := "dot bash completion",
      stands := ["dot completion → dot cli completion show: bash"] },
   { command := "cli completion show", words := ["zsh"], shows := "dot zsh completion",
      stands := ["dot completion → dot cli completion show: zsh"] },
   { command := "cli completion show", words := ["fish"], shows := "dot fish completion",
      stands := ["dot completion → dot cli completion show: fish"] },
   { command := "cli completion show", words := ["nu"], shows := "dot nushell completion",
      stands := ["dot completion → dot cli completion show: nu / nushell"] },
   { command := "cli completion show", words := ["nushell"], shows := "dot nushell completion",
      stands := ["dot completion → dot cli completion show: nu / nushell"] },
   { command := "cli completion show", shows := "Usage: dot cli completion show",
      stands := ["dot completion → dot cli completion show: (no shell prints usage) / --help"] },
   { command := "cli completion show", words := ["--help"], shows := "Print a completion script",
      stands := ["dot completion → dot cli completion show: (no shell prints usage) / --help"] },
   { command := "cli completion show", words := ["nosuch"], shows := "unknown shell 'nosuch'", ok := false,
      answer := .nothing, stands := ["dot completion → dot cli completion show: <unknown shell> (exit 1)"] },
   { command := "cli hook status", words := ["--json"], shows := "\"", answer := .json },
   { command := "cli hook status", words := ["--unwired"], shows := "claude" },
   { command := "cli hook status", words := ["--broken"], shows := "", answer := .nothing },
   { command := "cli hook status", words := ["--json"], given := "one session", shows := "\"session_id\": \"s1\"",
      answer := .lines },
   { command := "cli hook status", words := ["--live"], given := "an old session",
      shows := "No agent sessions in the last 24 hours" },
   { command := "cli list", words := ["--available"], shows := "Registry modules",
      writes := ["+ .cache/dotfiles/registry/index-v2-HASH.json",
      "+ .cache/dotfiles/registry/index-v2-HASH.json.minisig"],
      stands := ["dot registry list → dot cli list --available: (default)"] },
   { command := "cli list", words := ["--available", "conf"], shows := "Registry search: conf",
      writes := ["+ .cache/dotfiles/registry/index-v2-HASH.json",
      "+ .cache/dotfiles/registry/index-v2-HASH.json.minisig"],
      stands := ["dot registry search → dot cli list --available: <q>"] },
   { command := "cli list", shows := "no modules installed",
      stands := ["dot registry installed → dot cli list: (default)"] },
   { command := "cli registry show", given := "a registry file", shows := "https://example.com/own.json",
      stands := ["dot registry url → dot cli registry show: ~/.config/dotfiles/registry.toml `url` key"] },
   { command := "cli registry show", shows := "registry.json",
      stands := ["dot registry url → dot cli registry show: (default)"] },
   { command := "cli registry show", given := "DOTFILES_REGISTRY_URL=https://example.com/r.json",
      shows := "https://example.com/r.json",
      stands := ["dot registry url → dot cli registry show: DOTFILES_REGISTRY_URL one-shot override"] },
   { command := "cli show", words := ["config"], shows := "config",
      writes := ["+ .cache/dotfiles/registry/index-v2-HASH.json",
      "+ .cache/dotfiles/registry/index-v2-HASH.json.minisig"],
      stands := ["dot registry info → dot cli show: <name>"] },
   { command := "cli show", words := ["nosuch"], shows := "module not found: nosuch", ok := false, answer := .nothing,
      writes := ["+ .cache/dotfiles/registry/index-v2-HASH.json",
      "+ .cache/dotfiles/registry/index-v2-HASH.json.minisig"],
      stands := ["dot registry info → dot cli show: <unknown> (exit 1) / missing name (exit 1)"] },
   { command := "cli show", shows := "missing module name", ok := false, answer := .nothing,
      stands := ["dot registry info → dot cli show: <unknown> (exit 1) / missing name (exit 1)"] },
   { command := "config export", words := ["out"], shows := "Compressing",
      writes := ["+ Code/app/out/dotfiles_offline_bundle_TIME.tar.zst"],
      stands := ["dot bundle → dot config export: [output-dir]"] },
   { command := "config profile show", words := ["--json"], shows := "\"schema\":\"config/profile.v1\"",
      answer := .json },
   { command := "config profile show", shows := "Profile laptop",
      stands := ["dot profile → dot config profile show: show (default)"] },
   { command := "doctor check", words := ["--score"], shows := "== Scores ==", ok := false,
      writes := ["+ .local/state/dot/build-cache-kb"] },
   { command := "doctor check", words := ["--audit"], shows := "Health Dashboard",
      writes := ["+ .local/state/dot/build-cache-kb"] },
   { command := "doctor check", words := ["--smoke"], shows := "Smoke Tests", ok := false,
      writes := ["+ .local/state/dot/build-cache-kb"] },
   { command := "doctor check", words := ["--drift"], shows := "Drift Dashboard",
      writes := ["+ .local/state/dot/build-cache-kb"] },
   { command := "doctor check", words := ["--benchmark"], shows := "Running hyperfine benchmark",
      writes := ["+ .local/share/dotfiles/benchmarks", "+ .local/state/dot/build-cache-kb"] },
   { command := "doctor check", words := ["--ai"], given := "a hardener", shows := "an answer", ok := false,
      writes := ["+ .local/state/dot/build-cache-kb"] },
   { command := "doctor conflict list", shows := "Duplicate alias definitions",
      stands := ["dot conflicts → dot doctor conflict list: (default)"] },
   { command := "doctor drift show", words := ["--json"], given := "a changed file", shows := "\"managed_drift\": 1",
      ok := false, answer := .json, stands := ["dot drift → dot doctor drift show: --json / -j, --diff / -d"] },
   { command := "doctor drift show", words := ["--diff"], given := "a changed file", shows := "chezmoi diff",
      ok := false, stands := ["dot drift → dot doctor drift show: --json / -j, --diff / -d"] },
   { command := "doctor drift show", shows := "no drift detected",
      stands := ["dot drift → dot doctor drift show: (default)"] },
   { command := "doctor drift show", words := ["-j"], given := "a changed file", shows := "\"managed_drift\": 1",
      ok := false, answer := .json, stands := ["dot drift → dot doctor drift show: --json / -j, --diff / -d"] },
   { command := "doctor metric list", shows := "No metrics collected yet",
      stands := ["dot metrics → dot doctor metric list: (no metrics recorded yet)"] },
   { command := "doctor metric list", words := ["5"], shows := "No metrics collected yet",
      stands := ["dot metrics → dot doctor metric list: [count]"] },
   { command := "doctor perf measure", words := ["--detailed"], shows := "Per-Component Timing",
      writes := ["+ .local/share/dotfiles/benchmarks"],
      stands := ["dot benchmark → dot doctor perf measure: (default, --detailed, --profile, --compare, --waterfall)"] },
   { command := "doctor perf measure", words := ["--profile"], shows := "Zsh profiler",
      stands := ["dot benchmark → dot doctor perf measure: (default, --detailed, --profile, --compare, --waterfall)"] },
   { command := "doctor perf measure", words := ["--compare"], shows := "Benchmark History",
      stands := ["dot benchmark → dot doctor perf measure: (default, --detailed, --profile, --compare, --waterfall)"] },
   { command := "doctor perf measure", words := ["--waterfall"], shows := "Startup Waterfall",
      stands := ["dot benchmark → dot doctor perf measure: (default, --detailed, --profile, --compare, --waterfall)"] },
   { command := "doctor perf measure", shows := "hyperfine benchmark",
      writes := ["+ .local/share/dotfiles/benchmarks"],
      stands := ["dot benchmark → dot doctor perf measure: (default, --detailed, --profile, --compare, --waterfall)"] },
   { command := "doctor perf show", words := ["--json"], shows := "\"runs\": 3", answer := .json,
      stands := ["dot perf → dot doctor perf show: --json / -j, --runs / -r"] },
   { command := "doctor perf show", words := ["--profile"], shows := "Top contributors",
      stands := ["dot perf → dot doctor perf show: --profile / -p, --target / -t, --shell / -s, --by-tool, --reset, --baseline, --no-baseline-check"] },
   { command := "doctor perf show", words := ["--runs", "1"], shows := "(1 runs each",
      stands := ["dot perf → dot doctor perf show: --json / -j, --runs / -r"] },
   { command := "doctor perf show", words := ["--target", "999"], shows := "target 999ms",
      stands := ["dot perf → dot doctor perf show: --profile / -p, --target / -t, --shell / -s, --by-tool, --reset, --baseline, --no-baseline-check"] },
   { command := "doctor perf show", words := ["--shell", "zsh"], shows := "target 250ms == Component breakdown",
      stands := ["dot perf → dot doctor perf show: --profile / -p, --target / -t, --shell / -s, --by-tool, --reset, --baseline, --no-baseline-check"] },
   { command := "doctor perf show", words := ["--by-tool"], given := "eval timings", shows := "atuin",
      stands := ["dot perf → dot doctor perf show: --profile / -p, --target / -t, --shell / -s, --by-tool, --reset, --baseline, --no-baseline-check"] },
   { command := "doctor perf show", words := ["--reset"], given := "eval timings", shows := "cleared",
      writes := ["~ .local/state/dot/shell/eval-timings.jsonl"],
      stands := ["dot perf → dot doctor perf show: --profile / -p, --target / -t, --shell / -s, --by-tool, --reset, --baseline, --no-baseline-check"] },
   { command := "doctor perf show", words := ["--baseline"], shows := "== Baseline ==",
      writes := ["+ .cache/dotfiles/perf-baseline.json"],
      stands := ["dot perf → dot doctor perf show: --profile / -p, --target / -t, --shell / -s, --by-tool, --reset, --baseline, --no-baseline-check"] },
   { command := "doctor perf show", given := "an old baseline", shows := "Baseline regressions" },
   { command := "doctor perf show", words := ["--no-baseline-check"], given := "an old baseline",
      shows := "target 60ms == Component breakdown",
      stands := ["dot perf → dot doctor perf show: --profile / -p, --target / -t, --shell / -s, --by-tool, --reset, --baseline, --no-baseline-check"] },
   { command := "doctor perf show", words := ["-j", "-r", "1"], shows := "\"runs\": 1", answer := .json,
      stands := ["dot perf → dot doctor perf show: --json / -j, --runs / -r"] },
   { command := "doctor perf show", words := ["--target", "zsh"], shows := "must be a whole number", ok := false,
      answer := .nothing },
   { command := "doctor report show", words := ["--json"], shows := "\"schema\":\"doctor/report.v1\"",
      answer := .json },
   { command := "doctor score show", words := ["--json"], shows := "\"health\"", answer := .json },
   { command := "doctor score show", shows := "Scores", ok := false,
      stands := ["dot scorecard → dot doctor score show: alias of score"] },
   { command := "doctor snapshot list", words := ["--json"], shows := "\"schema\":\"doctor/snapshots.v1\"",
      answer := .json },
   { command := "doctor status", shows := "Health Dashboard" },
   { command := "fleet drift show", words := ["--agents"], shows := "Agents" },
   { command := "fleet log show", words := ["5"], shows := "No fleet events recorded yet",
      stands := ["dot fleet log show: [count]"] },
   { command := "fleet log show", shows := "No fleet events recorded yet",
      stands := ["dot fleet log show: (no events recorded yet)"] },
   { command := "fleet policy show", shows := "Default role developer",
      stands := ["dot fleet policy show: (default)"] },
   { command := "fleet posture export", words := ["--output", "-"], shows := "fleet/signed-posture.v1",
      answer := .json, usual := true },
   { command := "fleet posture export", words := ["--output", "own.json"], shows := "own.json",
      writes := ["+ Code/app/own.json"] },
   { command := "fleet posture export", words := ["--json"], shows := "fleet/signed-posture.v1", answer := .json,
      usual := true },
   { command := "fleet posture show", words := ["--json"], shows := "\"schema\"", ok := false, answer := .json },
   { command := "fleet posture verify", words := ["missing.json", "--json"], shows := "not a signed posture report",
      ok := false, answer := .json },
   { command := "fleet status", words := ["--json"], shows := "\"node_id\"", answer := .json,
      stands := ["dot fleet status: --json / -j"] },
   { command := "fleet status", shows := "Namespace default", stands := ["dot fleet status: (default)"] },
   { command := "mcp check", words := ["--json"], shows := "\"status\": \"healthy\"", answer := .json },
   { command := "mcp check", shows := "MCP Doctor", stands := ["dot mcp check: (default)"] },
   { command := "mcp list", words := ["--json"], shows := "\"registryVersion\"", answer := .json,
      stands := ["dot mcp list: --json / -j"] },
   { command := "mcp list", shows := "MCP Registry", stands := ["dot mcp list: (default table)"] },
   { command := "mcp list", given := "MCP_REGISTRY_CONFIG=~/missing.json", shows := "MCP registry not found",
      ok := false, answer := .nothing, stands := ["dot mcp list: MCP_REGISTRY_CONFIG overrides the registry file"] },
   { command := "mcp serve", shows := "\"given\": \"serve\"", answer := .json },
   { command := "secret cert list", shows := "No SSH certificate found",
      stands := ["dot ssh-cert → dot secret cert list: status"] },
   { command := "secret check", shows := "no staged files",
      stands := ["dot secret-audit → dot secret check: (default)"] },
   { command := "secret key list", words := ["--json"], shows := "\"schema\":\"secret/keys.v1\"", answer := .json },
   { command := "secret list", shows := "No secrets indexed", stands := ["dot secrets → dot secret list: list"] },
   { command := "secret provider show", given := "DOT_SECRET_PROVIDER=age", shows := "age" },
   { command := "secret provider show", shows := "Provider pass",
      stands := ["dot secrets → dot secret provider show: provider"] },
   { command := "secret show", words := ["A_NAME", "--raw"], shows := "stand-in" },
   { command := "secret show", shows := "missing argument", ok := false, answer := .nothing },
   { command := "secret status", words := ["--json"], shows := "\"schema\":\"secret/status.v1\"", answer := .json },
   { command := "security disk show", shows := "on an encrypted disk",
      stands := ["dot encrypt-check → dot security disk show: (default)"] },
   { command := "security dns show", words := ["--json"], shows := "\"name\":\"dns\"", answer := .json },
   { command := "security firewall show", words := ["--json"], shows := "\"name\":\"firewall\"", answer := .json },
   { command := "security lock show", words := ["--json"], shows := "\"name\":\"lock\"", answer := .json },
   { command := "security policy show", shows := "Secrets scanning",
      stands := ["dot policy → dot security policy show: (default; needs opa + gitleaks)"] },
   { command := "security score show", words := ["--verbose"], shows := "Age encryption installed", usual := true,
      stands := ["dot security-score → dot security score show: --quiet / -q, --verbose / -v"] },
   { command := "security score show", words := ["--quiet"],
      shows := "(30 pts max) == ─────────────────────────────────────────────── == SSH",
      stands := ["dot security-score → dot security score show: --quiet / -q, --verbose / -v"] },
   { command := "security status", words := ["--json"], shows := "\"schema\":\"security/status.v1\"",
      answer := .json },
   { command := "security telemetry show", words := ["--json"], shows := "\"name\":\"telemetry\"", answer := .json },
   { command := "security usb show", words := ["--json"], shows := "\"name\":\"usb\"", answer := .json },
   { command := "shell alias check", shows := "alias c present",
      stands := ["dot alias-check → dot shell alias check: (default)"] },
   { command := "shell alias export", words := ["--output", "-"], shows := "# Alias Cheatsheet", usual := true,
      stands := ["dot aliases → dot shell alias export: cheatsheet --output -"] },
   { command := "shell alias export", words := ["--output", "out.md"], shows := "Generated out.md",
      writes := ["+ Code/app/out.md"],
      stands := ["dot aliases → dot shell alias export: cheatsheet --output / -o <path>"] },
   { command := "shell alias export", shows := "# Alias Cheatsheet",
      stands := ["dot aliases → dot shell alias export: cheatsheet (prints it; writes no file)"] },
   { command := "shell alias export", words := ["-o", "out.md"], shows := "Generated out.md",
      writes := ["+ Code/app/out.md"],
      stands := ["dot aliases → dot shell alias export: cheatsheet --output / -o <path>"] },
   { command := "shell alias list", words := ["--tsv"], shows := "mycmd", usual := true },
   { command := "shell alias list", words := ["git"], shows := "Query git",
      stands := ["dot aliases → dot shell alias list: search <term>"] },
   { command := "shell alias list", words := ["nosuchthing"], shows := "No matches", ok := false },
   { command := "shell alias list", shows := "Aliases",
      stands := ["dot aliases → dot shell alias list: list (default)"] },
   { command := "shell alias show", words := ["ll"], shows := "ll",
      stands := ["dot aliases → dot shell alias show: why <alias>"] },
   { command := "shell alias show", words := ["nosuch"], shows := "Alias not found: nosuch", ok := false,
      stands := ["dot aliases → dot shell alias show: why <unknown> (exit 1)"] },
   { command := "shell alias show", shows := "missing or unknown argument", ok := false, answer := .nothing },
   { command := "shell alias status", words := ["--tiers"], shows := "Alias Tiers",
      stands := ["dot aliases → dot shell alias status --tiers: tiers"] },
   { command := "shell alias status", given := "HISTFILE=~/none", shows := "none yet",
      stands := ["dot aliases → dot shell alias status: stats (no history file: it says so, exit 0)"] },
   { command := "shell alias status", shows := "1 ls",
      stands := ["dot aliases → dot shell alias status: stats (reads $HISTFILE)"] },
   { command := "shell alias status", words := ["--tiers"],
      given := "DOTFILES_ALIAS_PROFILE=minimal DOTFILES_ALIAS_ECOSYSTEMS=rust DOT_SECURITY_MODE=strict",
      shows := "minimal" },
   { command := "shell history list", given := "an old history", shows := "1 make" },
   { command := "shell history list", given := "HISTFILE=~/none", shows := "none yet",
      stands := ["dot history → dot shell history list: (no history file: it says so, exit 0)",
      "dot history → dot shell history list: HISTFILE selects the shell history analysed"] },
   { command := "shell history list", shows := "1 git",
      stands := ["dot history → dot shell history list: (default, reads $HISTFILE)"] },
   { command := "shell status", words := ["--json"], shows := "\"schema\":\"shell/status.v1\"", answer := .json },
   { command := "system icloud status", words := ["--json"], shows := "\"", answer := .json },
   { command := "system settings show", words := ["--json"], shows := "\"schema\":\"system/settings.v1\"",
      answer := .json },
   { command := "system show", words := ["--json"], shows := "\"schema\":\"system/host.v1\"", answer := .json },
   { command := "theme font list", words := ["--json"], shows := "\"schema\":\"theme/fonts.v1\"", answer := .json },
   { command := "tool export", words := ["--format", "json"], shows := "\"schema_version\"", answer := .json,
      usual := true },
   { command := "tool export", words := ["--format", "xml"], shows := "unsupported format: xml", ok := false,
      answer := .nothing, stands := ["dot env → dot tool export: emit --format <unsupported> (exit 1)"] },
   { command := "tool export", words := ["--output", "out.json"], shows := "out.json",
      writes := ["+ Code/app/out.json"],
      stands := ["dot env → dot tool export: emit --output / -o <file> (atomic write)"] },
   { command := "tool export", words := ["--pretty"], shows := "{ \"schema_version\"", answer := .json,
      usual := true },
   { command := "tool export", words := ["--compact"], shows := "{\"schema_version\":", answer := .json,
      stands := ["dot env → dot tool export: emit --compact"] },
   { command := "tool export", words := ["--help"], shows := "json, ndjson",
      stands := ["dot env → dot tool export: emit --help / -h"] },
   { command := "tool export", words := ["--nosuch"], shows := "unknown option '--nosuch'", ok := false,
      answer := .nothing, stands := ["dot env → dot tool export: emit <unknown flag> (exit 1)"] },
   { command := "tool list", words := ["--json"], shows := "\"schema\":\"tool/list.v1\"", answer := .json },
   { command := "tool list", shows := "node",
      stands := ["dot env → dot tool list: list / ls (default; requires mise)"] },
   { command := "tool list", words := ["--nix"], shows := "Nix development shell",
      stands := ["dot tools → dot tool list --nix: (default overview)"] },
   { command := "tool list", words := ["--packages"], shows := "Package Managers",
      stands := ["dot packages → dot tool list --packages: (default)"] },
   { command := "tool list", words := ["--locked"], shows := "Version Locks",
      stands := ["dot locks → dot tool list --locked: (default)"] },
   { command := "top record show", words := ["--days", "7"], shows := "\"given\": \"record show --days 7\"",
      answer := .json },
   { command := "top record show", words := ["--json"], shows := "\"given\": \"record show --json\"",
      answer := .json },
   { command := "top report show", words := ["--by", "model"], shows := "\"given\": \"report show --by model\"",
      answer := .json },
   { command := "top report show", words := ["--days", "7"], shows := "\"given\": \"report show --days 7\"",
      answer := .json },
   { command := "top report show", words := ["--json"], shows := "\"given\": \"report show --json\"",
      answer := .json },
   { command := "ui select", words := ["--header", "Pick"], given := "a terminal", shows := "--header Pick" },
   { command := "ui select", words := ["--prompt", "Which"], given := "a terminal", shows := "Which" }]

/-- A word that is an option. A lone `-` is standard output. -/
def isOption (word : String) : Bool := word.toList.head? == some '-' && word != "-"

/-- The options of a command that forms say something about. -/
def told (command : String) : List String :=
  (forms.filter (·.command == command)).flatMap (·.words.filter isOption)

/-- The options that say what a decision with a theorem of its own is about:
`Checks`, `Posture`, `Quote` and the score. -/
def decided : List (String × String) :=
  [("doctor status", "json"), ("doctor check", "json"), ("fleet posture verify", "signers"),
   ("fleet posture verify", "max-age"), ("secret export", "shell"), ("security score show", "json")]

/-- **Every option of a reading command has a form**; a case of `DryRuns` or
`Options`, or a theorem of its own, is as good. A new option breaks this until
a form says what it does. -/
theorem every_option_has_a_form :
    ((Table.options.filter fun o => Reads.reading.contains o.key).filter fun o =>
      !(told o.key ++ DryRuns.told o.key ++ Options.told o.key).contains ("--" ++ o.a)).map
        (fun o => (o.key, o.a)) = decided := by decide +kernel

/-- Every form is one of a command that only reads. -/
theorem forms_are_of_reading_commands : ∀ f ∈ forms, f.command ∈ Reads.reading := by decide +kernel

/-- **`--json` is for a program:** what comes is JSON and nothing else, or
nothing when the command refuses. -/
theorem json_is_json : ∀ f ∈ forms, "--json" ∈ f.words →
    f.answer = .json ∨ f.answer = .lines ∨ (f.ok = false ∧ f.answer = .nothing) := by decide +kernel

/-- The commands of which a form writes a file: where the answer is to go, a
short-lived list, a measurement, or the record that is exported. -/
def writers : List String :=
  ["ai gateway export", "ai list", "ai pattern export", "attest export", "attest show", "cli list", "cli show",
   "config export", "doctor check", "doctor perf measure", "doctor perf show", "fleet posture export",
   "shell alias export", "tool export"]

/-- No other reading command writes, in any form. -/
theorem only_these_write : ∀ f ∈ forms, f.writes ≠ [] → f.command ∈ writers := by decide +kernel

/-- **What is refused leaves nothing behind.** The list of modules that was
fetched for an unknown name is the one exception: the next look needs it. -/
theorem a_refusal_writes_nothing : ∀ f ∈ forms, f.ok = false → f.answer = .nothing → f.command ≠ "cli show" →
    f.writes = [] := by decide +kernel

/-- Each form is there once. -/
theorem forms_are_distinct : (forms.map fun f => (f.command, f.words, f.given)).Nodup := by decide +kernel

end Dotfiles.Forms
