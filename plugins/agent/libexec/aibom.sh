#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot agent export: the AI bill of materials of this machine, as CycloneDX 1.6
# JSON on standard output: the agents dot ai inventory finds, the models their
# settings name and Ollama holds, the MCP servers they start, and the skills
# they read.
#
# It says what is installed, not who has it: no host name, no path, and of an
# MCP server's command line only a package name with its version. A server's
# arguments, headers and environment never leave the jq that reads its file.

set -euo pipefail

BOM_DIR="${BASH_SOURCE[0]%/*}"
[[ "$BOM_DIR" == /* ]] || BOM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=skill.sh
source "$BOM_DIR/skill.sh"

BOM_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"

# _bom_json FILE FILTER: FILTER on a JSON file that may have // comment lines;
# nothing for one that is missing or not JSON.
_bom_json() {
  [[ -f "$1" ]] || return 0
  sed 's|^[[:space:]]*//.*||' "$1" | jq -c "($2) | values" 2>/dev/null || ui_warn "Not read" "$(_skill_at "$1")" >&2
}

# _bom_value FILE KEY SEPARATOR: the values of top-level KEY in a TOML (=) or
# YAML (:) file, without quotes and comments.
_bom_value() {
  [[ -f "$1" ]] || return 0
  awk -v key="$2" -v sep="$3" '
    /^[ \t]*\[/ && sep == "=" { exit }
    index($0, key) == 1 {
      value = substr($0, length(key) + 1)
      if (value !~ "^[ \t]*" sep) next
      sub("^[ \t]*" sep "[ \t]*", "", value); sub(/[ \t]+#.*$/, "", value)
      gsub(/^["\047]|["\047][ \t]*$/, "", value)
      print value
    }' "$1"
}

# _bom_named AGENT: "AGENT<TAB>model" for each JSON string or bare line on
# stdin.
_bom_named() { jq -Rr --arg agent "$1" '(fromjson? // .) | strings | select(. != "") | "\($agent)\t\(.)"'; }

# bom_models: "agent<TAB>model" for each model an agent's settings name. An
# agent whose settings name none uses its vendor's default, which is not here.
bom_models() {
  local claude="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  _bom_json "$claude/settings.json" '.model?, .env?.ANTHROPIC_MODEL?' | _bom_named claude
  _bom_value "${CODEX_HOME:-$HOME/.codex}/config.toml" model = | _bom_named codex
  _bom_json "$HOME/.copilot/config.json" '.model?' | _bom_named copilot
  _bom_json "$BOM_CONFIG/crush/crush.json" '.models[]?.model?' | _bom_named crush
  _bom_json "$BOM_CONFIG/opencode/opencode.json" '.model?, .small_model?' | _bom_named opencode
  _bom_json "$HOME/.gemini/settings.json" '.model? | .name? // .' | _bom_named agy
  _bom_json "$HOME/.qwen/settings.json" '.model? | .name? // .' | _bom_named qwen
  _bom_value "$BOM_CONFIG/goose/config.yaml" GOOSE_MODEL : | _bom_named goose
  _bom_value "$HOME/.aider.conf.yml" model : | _bom_named aider
}

# bom_ollama: "name<TAB>tag<TAB>sha256" of each model Ollama holds here, from
# its manifests: asking it would need its server.
bom_ollama() {
  local root="${OLLAMA_MODELS:-$HOME/.ollama/models}/manifests/registry.ollama.ai/library" file
  for file in "$root"/*/*; do
    [[ -f "$file" ]] || continue
    printf '%s\t%s\t%s\n' "$(basename "${file%/*}")" "${file##*/}" "$(_bom_json "$file" \
      '[.layers[]? | select(.mediaType == "application/vnd.ollama.image.model").digest | ltrimstr("sha256:")][0] // empty' | tr -d '"')"
  done
}

# What is kept of an MCP server's entry: its name, the last word of its
# command, the package and version a package runner is told to run, the host
# of its address.
read -r -d '' BOM_SERVER <<'EOF' || true
def words: if type == "array" then map(strings) elif type == "string" then [.] else [] end;
def package: [.[1:][] | capture("^(?<name>(@[A-Za-z0-9._-]+/)?[A-Za-z0-9._-]+)(@|==)(?<version>[0-9][A-Za-z0-9.+-]*)$")][0] // {};
to_entries[] | .key as $name | .value | objects
| ((.command | words) + (.args | words)) as $line
| (($line[0] // "") | split("/")[-1] // "") as $command
| (if $command | IN("npx", "bunx", "uvx", "pnpm", "pipx") then $line | package else {} end) as $package
| {$agent, $name, $command, package: $package.name, version: $package.version,
   host: ([(.url // .httpUrl // "") | strings | capture("^[a-z]+://([^/@]*@)?(?<host>[^/:?#]+)").host][0])}
EOF

# _bom_servers AGENT FILE FILTER: the servers of the object FILTER finds in
# FILE, one JSON object a line.
_bom_servers() {
  [[ -f "$2" ]] || return 0
  sed 's|^[[:space:]]*//.*||' "$2" | jq -c --arg agent "$1" "($3) | objects | $BOM_SERVER" 2>/dev/null ||
    ui_warn "Not read" "$(_skill_at "$2")" >&2
}

# _bom_codex: the [mcp_servers.NAME] tables of Codex's TOML as such an object.
_bom_codex() {
  local file="${CODEX_HOME:-$HOME/.codex}/config.toml"
  [[ -f "$file" ]] || return 0
  awk '
    /^[ \t]*\[/ { on = 0 }
    match($0, /^[ \t]*\[mcp_servers\.("[^"]+"|[A-Za-z0-9_-]+)\][ \t]*(#.*)?$/) {
      name = $0; sub(/^[^.]*\./, "", name); sub(/\][^]]*$/, "", name); gsub(/"/, "", name); on = 1
      print name "\tname\t\"\""
    }
    on && /^[ \t]*(command|args|url)[ \t]*=/ {
      key = $0; sub(/^[ \t]*/, "", key); value = key
      sub(/[ \t]*=.*/, "", key); sub(/^[^=]*=[ \t]*/, "", value); print name "\t" key "\t" value
    }' "$file" |
    jq -Rnc 'reduce (inputs | split("\t")) as [$name, $key, $value] ({};
      .[$name][$key] = ($value | gsub(",\\s*\\]"; "]") | (fromjson? // null)))' |
    jq -c --arg agent codex "$BOM_SERVER"
}

# bom_servers: every MCP server the agents' settings start.
bom_servers() {
  _bom_servers claude "$BOM_CONFIG/claude/mcp_servers.json" .mcpServers
  _bom_servers claude "$HOME/.claude.json" '.mcpServers, .projects[]?.mcpServers'
  _bom_codex
  _bom_servers copilot "$HOME/.copilot/mcp-config.json" .mcpServers
  _bom_servers crush "$BOM_CONFIG/crush/crush.json" .mcp
  _bom_servers opencode "$BOM_CONFIG/opencode/opencode.json" .mcp
  _bom_servers agy "$HOME/.gemini/settings.json" .mcpServers
  _bom_servers qwen "$HOME/.qwen/settings.json" .mcpServers
}

# bom_known: what dot knows of the servers it installs: by the last word of
# their command, the package with its version, and the lock's digest.
bom_known() {
  local dir
  dir="$(resolve_chezmoi_source_dir)/dot_config/dotfiles"
  [[ -f "$dir/mcp-lock.json" && -f "$dir/mcp-registry.json" ]] || {
    echo '{}'
    return
  }
  jq -c --slurpfile lock "$dir/mcp-lock.json" '
    (.servers | map_values({command: .launcher, package})) * $lock[0].packages
    | [.[] | select(.command and .package) | {key: (.command | split("/")[-1]), value: {package, ecosystem, integrity}}]
    | from_entries' "$dir/mcp-registry.json"
}

# bom_skills: "name<TAB>version<TAB>digest<TAB>agents" of each skill.
bom_skills() {
  local name dir agents digest version
  while IFS=$'\t' read -r name dir agents digest; do
    [[ -n "$name" ]] || continue
    version="$(skill_field "$dir/SKILL.md" version)"
    printf '%s\t%s\t%s\t%s\n' "$name" "${version:--}" "$digest" "$agents"
  done <<<"$(skill_list)"
}

# _bom_packages: {agent: its mise package}, from the roster.
_bom_packages() {
  local i package
  for i in "${!AI_ROSTER_NAMES[@]}"; do
    package="$(ai_roster_package "${AI_ROSTER_BINS[$i]}")" || continue
    printf '%s\t%s\n' "${AI_ROSTER_NAMES[$i]}" "$package"
  done | jq -Rn '[inputs | split("\t") | {key: .[0], value: .[1]}] | from_entries'
}

# _bom_serial: a serial number for the document on stdin, from its content and
# the time in it, in the form of a version 8 UUID.
_bom_serial() {
  { shasum -a 256 2>/dev/null || sha256sum; } |
    sed -E 's/^(.{8})(.{4}).(.{3}).(.{3})(.{12}).*/urn:uuid:\1-\2-8\3-8\4-\5/'
}

# _bom_dot ARG...: dot, or the one that BOM_DOT names.
_bom_dot() {
  if [[ -n "${BOM_DOT:-}" ]]; then bash "$BOM_DOT" "$@"; else dot_ask "$@"; fi
}

bom_export() {
  local bom inventory
  has_command jq || die "dot agent export needs jq"
  inventory="$(_bom_dot ai inventory show --json </dev/null 2>/dev/null)" ||
    die "dot ai inventory show gave no answer"
  bom="$(bom_servers | jq -s --argjson inventory "$inventory" --argjson known "$(bom_known)" \
    --argjson packages "$(_bom_packages)" --arg models "$(bom_models)" --arg ollama "$(bom_ollama)" \
    --arg skills "$(bom_skills)" --arg home "$HOME" --arg dot "$(dotfiles_version)" \
    --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" -f "$BOM_DIR/aibom.jq")" || die "The bill of materials could not be written"
  jq --arg serial "$(_bom_serial <<<"$bom")" '{bomFormat, specVersion, serialNumber: $serial} + .' <<<"$bom"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  # shellcheck source=../../../lib/dot/ai-roster.sh
  source "${DOT_SDK:-$BOM_DIR/../../../lib/dot}/ai-roster.sh"
  bom_export
fi
