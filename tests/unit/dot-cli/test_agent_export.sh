#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# dot agent export (plugins/agent/libexec/aibom.sh) on a made-up home folder
# whose settings hold secrets in every place a server's entry can: the bill
# of materials lists what is there, passes the check releases use, and holds
# none of the secrets, the home folder or the host's name.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-export.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home/ada"
mkdir -p "$H/.config/claude" "$H/.config/opencode" "$H/.config/goose" "$H/.claude/skills/tidy" "$H/.agents/skills/tidy" \
  "$H/.codex" "$H/.copilot" "$H/.ollama/models/manifests/registry.ollama.ai/library/qwen3" "$WORK/stubs"

# The inventory is another command, with a test of its own.
cat >"$WORK/stubs/dot" <<EOF
[ "\$*" = "ai inventory show --json" ] || exit 9
cat "$WORK/inventory.json"
EOF
cat >"$WORK/inventory.json" <<EOF
{"schema":"ai/inventory.v1","host":"adas-laptop","time":"2026-12-28T10:00:00Z","policy":{"path":"$H/p.toml","sha256":null},
 "agents":[{"name":"claude","version":"2.1.3","pin":null,"auth":"login","hooks":"wired"},
  {"name":"codex","version":"0.9.1","pin":"0.9.2","auth":"key","hooks":"missing"},
  {"name":"copilot","version":"1.0.1","pin":"1.0.1","auth":"unknown","hooks":"n/a"}],"drift":[]}
EOF
cp "$REPO_ROOT/defaults/dot_config/claude/mcp_servers.json" "$H/.config/claude/mcp_servers.json"
echo '{"model":"claude-opus-5-6"}' >"$H/.claude/settings.json"
cat >"$H/.claude.json" <<EOF
{"mcpServers":{"files":{"command":"npx","args":["-y","@scope/files@1.2.3","$H/planted","--token=planted"],"env":{"K":"planted"}}},
 "projects":{"$H/planted-client":{"mcpServers":{"remote":{"url":"https://u:planted@mcp.example.com/planted?k=planted","headers":{"A":"planted"}}}}}}
EOF
cat >"$H/.codex/config.toml" <<'EOF'
model = "gpt-6-codex" # the usual
[mcp_servers.pg]
command = "/opt/planted/uvx"
args = ["pg-mcp==0.4.0", "postgres://u:planted@h/db",]
[mcp_servers.pg.env]
command = "planted"
[mcp_servers."loose"]
command = "npx"
args = ["-y", "loose-server"]
[profiles.other]
model = "gpt-not-in-use"
EOF
printf '// a comment\n{"model":"anthropic/claude-sonnet-5-6","small_model":"%s/planted.gguf"}\n' "$H" >"$H/.config/opencode/opencode.json"
printf 'GOOSE_MODEL: "gpt-6-codex"\n' >"$H/.config/goose/config.yaml"
echo '{}' >"$H/.copilot/config.json"
SHA="$(printf '%064d' 7)"
printf '{"layers":[{"mediaType":"application/vnd.ollama.image.model","digest":"sha256:%s"}]}\n' "$SHA" >"$H/.ollama/models/manifests/registry.ollama.ai/library/qwen3/8b"
printf -- '---\nname: tidy\ndescription: Tidy.\nversion: 1.4.0\n---\nplanted text\n' | tee "$H/.claude/skills/tidy/SKILL.md" >"$H/.agents/skills/tidy/SKILL.md"

run() {
  RC=0
  env -u CLAUDE_CONFIG_DIR -u CODEX_HOME -u OLLAMA_MODELS HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$WORK/state" \
    XDG_CACHE_HOME="$WORK/cache" XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$WORK" ZDOTDIR="$H" NO_COLOR=1 \
    BOM_DOT="$WORK/stubs/dot" bash "$REPO_ROOT/bin/dot" agent "$@" >"$WORK/out" 2>"$WORK/err" </dev/null || RC=$?
}
from_bill() { jq -r "$1" "$WORK/out"; }
# part REF: name|version|purl|hash of one component.
part() { jq -r --arg ref "$1" '.components[] | select(.["bom-ref"] == $ref) | [.name, .version, .purl, .hashes[0].content] | map(. // "-") | join("|")' "$WORK/out"; }

test_start "the_bill_is_a_usable_cyclonedx_file"
run export
assert_equals "0|" "$RC|$(cat "$WORK/err")" "exit 0, nothing on standard error"
RC=0
python3 "$REPO_ROOT/tools/release/check-sbom.py" --name workstation "$WORK/out" >/dev/null 2>"$WORK/err" || RC=$?
assert_equals "0|" "$RC|$(cat "$WORK/err")" "the release's own check takes it"
assert_equals "CycloneDX|1.6|3|6|4|1" "$(from_bill '[.bomFormat, .specVersion, ([.components[] | .properties[] | select(.name == "dot:kind").value] | (map(select(. == "agent")) | length), (map(select(. == "mcp-server")) | length), (map(select(. == "model")) | length), (map(select(. == "skill")) | length))] | join("|")')" "agents, servers, models and skills"

test_start "each_kind_has_its_version_and_digest"
assert_equals "copilot|1.0.1|pkg:npm/%40github/copilot@1.0.1|-" "$(part agent:copilot)" "an agent, from its package"
assert_equals "files|1.2.3|pkg:npm/%40scope/files@1.2.3|-" "$(part 'mcp:files:@scope/files@1.2.3')" "a server npx runs at a version"
assert_equals "pg|0.4.0|pkg:pypi/pg-mcp@0.4.0|-" "$(part 'mcp:pg:pg-mcp@0.4.0')" "one from Codex's TOML"
assert_equals "loose|-|-|-" "$(part 'mcp:loose:npx@unpinned')" "one with no version is unpinned"
LOCK="$REPO_ROOT/defaults/dot_config/dotfiles/mcp-lock.json"
want="$(jq -r '.packages.memory.integrity | ltrimstr("sha512-")' "$LOCK" | python3 -c 'import base64, sys; print(base64.b64decode(sys.stdin.read()).hex())')"
assert_equals "$want" "$(from_bill '.components[] | select(.name == "memory").hashes[0].content')" "npm's digest from the lock, in hexadecimal"
assert_equals "$(jq -r '.packages.git.integrity | ltrimstr("sha256:")' "$LOCK")" "$(from_bill '.components[] | select(.name == "git").hashes[0].content')" "and PyPI's"
assert_equals "qwen3|8b|-|$SHA" "$(part model:qwen3:8b)" "a local model with its digest"
assert_equals "tidy|1.4.0" "$(from_bill '.components[] | select(.type == "data") | "\(.name)|\(.version)"')" "the skill in two places is one"

test_start "it_says_which_agent_uses_what"
uses() { jq -r --arg ref "$1" '[.dependencies[] | select(.ref == $ref).dependsOn[] | split(":")[:2] | join(":")] | join(" ")' "$WORK/out"; }
assert_equals "mcp:files mcp:git mcp:memory mcp:remote model:claude-opus-5-6 skill:tidy" "$(uses agent:claude)" "Claude Code"
assert_equals "mcp:loose mcp:pg model:gpt-6-codex skill:tidy" "$(uses agent:codex)" "Codex"
assert_contains "model:qwen3" "$(uses workstation)" "what no installed agent uses belongs to the machine"

test_start "nothing_private_is_in_it"
assert_equals "" "$(grep -oE 'planted|adas-laptop|/ada|"login"|"key"' "$WORK/out" | sort -u)" "no secret, path, user or host"
assert_equals "mcp.example.com" "$(from_bill '.components[] | select(.name == "remote").properties[] | select(.name == "dot:host").value')" "of an address, only the host"

test_start "settings_it_cannot_read_are_named"
echo '{broken' >"$H/.claude.json"
run export
assert_equals "0" "$RC" "the rest is exported"
assert_contains " ~/.claude.json" "$(cat "$WORK/err")" "it names the file"
echo 'exit 1' >"$WORK/stubs/dot"
run export
assert_equals "1|" "$RC|$(cat "$WORK/out")" "without an inventory there is no bill"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
