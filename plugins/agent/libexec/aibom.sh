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

BOM_LIBEXEC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=skill.sh
source "$BOM_LIBEXEC/skill.sh"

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

# The bill of materials. A digest in base64 (npm's) becomes the hexadecimal
# CycloneDX wants; components that are the same are one, with every agent
# that uses it as a dependency.
read -r -d '' BOM_JSON <<'EOF' || true
def lines: split("\n") | map(select(. != "") | split("\t"));
def hex: "0123456789abcdef" as $h | [range(0; length; 2) as $i | (.[$i] * 64 + .[$i + 1])
  | (. / 256 | floor), (. / 16 | floor) % 16, . % 16 | $h[.:. + 1]] | add;
def unbase64: ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/" | explode) as $a
  | sub("=+$"; "") | length as $n | [explode[] as $c | $a | index($c)] + [0, 0, 0]
  | .[:($n + 3) / 4 | floor * 4] | hex | .[:($n * 6 / 8 | floor) * 2];
def hashes: capture("^(?<alg>sha256|sha384|sha512)[:-](?<v>.+)$")
  | [{alg: (.alg | sub("sha"; "SHA-")), content: (if .v | test("^([0-9a-f]{64}|[0-9a-f]{96}|[0-9a-f]{128})$") then .v else .v | unbase64 end)}];
def properties: with_entries(select(.value)) | to_entries | map({name: "dot:\(.key)", value: (.value | tostring)});
def safe: strings | select(test("^[A-Za-z0-9][^\\s~\\\\]*$") and (contains("//") or contains($home) | not));
# A package as the lock, the registry or mise writes it: name, version, purl.
def package($ecosystem):
  (capture("^(?<name>((npm|pipx):)?.[^@=\\[]*)(\\[[^\\]]*\\])?((@|==)(?<version>.+))?$") // {name: .}) as $p
  | ($p.name | if startswith("npm:") then ["npm", .[4:]] elif startswith("pipx:") then ["pypi", .[5:]]
       elif test("^(aqua|github):[^/]+/[^/]+$") then ["github", sub("^[a-z]+:"; "")]
       elif startswith("github.com/") then ["github", .[11:]] else [$ecosystem, .] end) as [$type, $name]
  | {name: $name, version: $p.version, type: $type};
def purl: if .type and .version then "pkg:\(.type)/\(.name | gsub("@"; "%40"))@\(.version)" else null end;
def drop_nulls: with_entries(select(.value != null and .value != []));

($inventory.agents | map(.version as $version | {"bom-ref": "agent:\(.name)", type: "application", name, version,
   purl: (if $packages[.name] then $packages[.name] | package(null) | .version = $version | purl else null end),
   properties: ({kind: "agent", pin, hooks} | properties)} | drop_nulls)) as $agents
| [($models | lines[] | {agent: .[0], model: (.[1] | safe)}),
   ($ollama | lines[] | {agent: "ollama", model: .[0], version: .[1], sha: .[2]})] as $named
| [$servers[] | ($known[.command] // null) as $k
   | (if $k then ($k.package | package($k.ecosystem)) + {hashes: ($k.integrity // "" | hashes? // [])}
      else {name: .package, version, type: ({npx: "npm", bunx: "npm", pnpm: "npm", uvx: "pypi", pipx: "pypi"}[.command])} end) as $p
   | {agent, component: ({"bom-ref": "mcp:\(.name):\($p.name // .host // .command)@\($p.version // "unpinned")", type: "application",
      name, version: $p.version, purl: (if $p.name then $p | purl else null end), hashes: $p.hashes,
      properties: ({kind: "mcp-server", package: $p.name, host, pinned: (if $p.version then "yes" else "no" end)} | properties)} | drop_nulls)}] as $mcp
| [$skills | lines[] | {agents: (.[3] | split(" ")), component: {"bom-ref": "skill:\(.[0]):\(.[2][:12])", type: "data", name: .[0],
      version: (if .[1] == "-" then null else .[1] end), hashes: [{alg: "SHA-256", content: .[2]}],
      properties: ({kind: "skill"} | properties)} | drop_nulls}] as $skill
| [$named[] | {agent, component: ({"bom-ref": "model:\(.model)\(if .version then ":\(.version)" else "" end)", type: "machine-learning-model",
      name: .model, version, hashes: (if .sha // "" | test("^[0-9a-f]{64}$") then [{alg: "SHA-256", content: .sha}] else null end),
      properties: ({kind: "model"} | properties)} | drop_nulls)}] as $model
| ([$mcp[], $model[], ($skill[] | .component as $c | .agents[] | {agent: ., component: $c})]) as $uses
| ($agents | map(.["bom-ref"])) as $refs
| ([$uses[].component] | unique_by(.["bom-ref"])) as $parts
| ($refs | map(. as $ref | {ref: $ref, dependsOn: ([$uses[] | select("agent:" + .agent == $ref).component["bom-ref"]] | unique)})) as $links
| {bomFormat: "CycloneDX", specVersion: "1.6", version: 1,
   metadata: {timestamp: $time, tools: {components: [{type: "application", name: "dot", version: $dot}]},
     component: {"bom-ref": "workstation", type: "device", name: "workstation",
       properties: ({kind: "workstation", policy_sha256: $inventory.policy.sha256} | properties)}},
   components: ($agents + $parts),
   dependencies: ([{ref: "workstation", dependsOn: ($refs + ([$parts[]["bom-ref"]] - [$links[].dependsOn[]]))}]
     + $links + ($parts | map({ref: .["bom-ref"]})))}
EOF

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

bom_export() {
  local bom inventory
  has_command jq || die "dot agent export needs jq"
  inventory="$(bash "${BOM_DOT:-$BOM_LIBEXEC/../../../bin/dot}" ai inventory show --json </dev/null 2>/dev/null)" ||
    die "dot ai inventory show gave no answer"
  bom="$(bom_servers | jq -s --argjson inventory "$inventory" --argjson known "$(bom_known)" \
    --argjson packages "$(_bom_packages)" --arg models "$(bom_models)" --arg ollama "$(bom_ollama)" \
    --arg skills "$(bom_skills)" --arg home "$HOME" --arg dot "$(dotfiles_version)" \
    --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ". as \$servers | $BOM_JSON")" || die "The bill of materials could not be written"
  jq --arg serial "$(_bom_serial <<<"$bom")" '{bomFormat, specVersion, serialNumber: $serial} + .' <<<"$bom"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  # shellcheck source=../../../lib/dot/ai-roster.sh
  source "${DOT_SDK:-$BOM_LIBEXEC/../../../lib/dot}/ai-roster.sh"
  bom_export
fi
