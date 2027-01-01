#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# `dot tool export` — render a portable workstation-environment
# manifest. The output is the canonical "what is installed on this
# machine + at what version + from which source" record that
# downstream tooling (CycloneDX SBOM aggregators, AgentSpec /
# AAIF agents, EU CRA compliance reports) consumes.
#
# v1 schema at docs/schema/dot-env-v1.json. Conforming to a fixed
# schema lets us re-render this manifest into any downstream format
# (AGENTS.md, devcontainer-feature.json, Brewfile, mise.toml) from
# a single source of truth — see docs/operations/MANIFEST.md.
#
# Usage:
#   dot tool export                       # default: json
#   dot tool export --format json
#   dot tool export --output env.json
#   dot tool export --pretty              # default; --compact for one-line
#
# Exit codes:
#   0  manifest written / printed
#   1  bad usage
#   2  jq or mise missing
#   3  mise call failed

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"

_env_emit_usage() {
  cat <<-EOF
	Usage: dot tool export [--format <fmt>] [--output <path>] [--pretty|--compact]

	  Render the workstation-environment manifest (v1 schema).

	Formats:
	  json     (default) v1 canonical form per docs/schema/dot-env-v1.json
	  ndjson   one JSON object per tool — easier to grep / pipe

	Output:
	  --output FILE   write to FILE (atomic mktemp + mv)
	  default, or -   stdout

	Examples:
	  dot tool export                     # print to stdout
	  dot tool export --output env.json   # write atomically
	  dot tool export --format ndjson | grep '^{"name":"node"'
	EOF
}

# _env_emit_parse <args>: read the arguments into dot_env_emit's locals
# (bash's dynamic scope): format, output, pretty, and help once the usage was
# printed.
_env_emit_parse() {
  while (($#)); do
    case "$1" in
      --format=* | --output=*)
        set -- "${1%%=*}" "${1#*=}" "${@:2}"
        ;;
      --format | --output | -o)
        (($# > 1)) || {
          ui_err "${1/#-o/--output} needs a value"
          return 1
        }
        if [[ "$1" == "--format" ]]; then format="$2"; else output="$2"; fi
        shift 2
        ;;
      --pretty | --compact)
        [[ "$1" == "--pretty" ]] && pretty=1 || pretty=0
        shift
        ;;
      -h | --help)
        _env_emit_usage
        help=1
        return 0
        ;;
      *)
        ui_err "unknown flag: $1"
        return 1
        ;;
    esac
  done
}

# _env_emit_version: this checkout's release, else "unknown".
_env_emit_version() {
  grep -E '^dotfiles_version[[:space:]]*=' \
    "$(resolve_chezmoi_source_dir)/.chezmoidata.toml" 2>/dev/null |
    head -1 | sed -E 's/.*"([^"]+)".*/\1/' || echo "unknown"
}

# _env_emit_manifest <mise ls --json>: the v1 manifest. jq does the heavy
# lifting: take the raw `mise ls --json` shape (an object keyed by tool name
# → array of installed versions) and flatten to a normalised array of tool
# records. Each record carries: name, version, source (config file or
# "orphan"), requested (semver/range/latest spec), and install_path
# (auditable absolute path). The static fields are the schema version, emit
# timestamp, emitter version, repo URL and the host fingerprint bits chezmoi
# already records (os, machine).
_env_emit_manifest() {
  local version timestamp os_type machine_arch hostname
  version="$(_env_emit_version)"
  timestamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  os_type="$(uname -s 2>/dev/null || echo unknown)"
  machine_arch="$(uname -m 2>/dev/null || echo unknown)"
  hostname="$(uname -n 2>/dev/null || echo unknown)"
  printf '%s' "$1" | jq --arg ev "$version" \
    --arg ts "$timestamp" \
    --arg os "$os_type" \
    --arg arch "$machine_arch" \
    --arg host "$hostname" '
    {
      schema_version: "https://sebastienrousseau.github.io/dotfiles/schema/dot-env-v1.json",
      manifest_version: "1.0.0",
      emitted_at: $ts,
      emitter: {
        name: "dot tool export",
        version: $ev,
        repo: "github.com/sebastienrousseau/dotfiles"
      },
      host: {
        hostname: $host,
        os: $os,
        arch: $arch
      },
      tools: [
        to_entries[] as $t
        | $t.value[]
        | {
            name: $t.key,
            version: (.version // null),
            source: (.source.path // "orphan"),
            source_type: (.source.type // null),
            requested_version: (.requested_version // null),
            install_path: (.install_path // null),
            active: (.active // false)
          }
      ]
    }
  '
}

# _env_emit_render <format> <pretty> <manifest>. NDJSON is the header object
# on line 1, then one tool per line.
_env_emit_render() {
  if [[ "$1" == "ndjson" ]]; then
    printf '%s' "$3" | jq -c '
        ({schema_version, manifest_version, emitted_at, emitter, host}),
        (.tools[])'
  elif (($2)); then
    printf '%s' "$3" | jq '.'
  else
    printf '%s' "$3" | jq -c '.'
  fi
}

# _env_emit_save <path> <rendered manifest>: replace the file in one step.
_env_emit_save() {
  local tmp
  tmp="$(mktemp "${1}.XXXXXX")"
  printf '%s\n' "$2" >|"$tmp"
  mv "$tmp" "$1"
  ui_ok "manifest" "wrote $(printf '%s' "$2" | jq -r '.tools | length' 2>/dev/null || echo '?') tools → $1"
}

dot_env_emit() {
  local format="json" output="" pretty=1 help=0 mise_raw body rendered
  _env_emit_parse "$@" || return $?
  ((help == 0)) || return 0

  case "$format" in
    json | ndjson) ;;
    *)
      ui_err "unsupported format: $format (json, ndjson)"
      return 1
      ;;
  esac
  has_command jq || {
    ui_err "jq required (brew install jq / apt install jq)"
    return 2
  }
  has_command mise || {
    ui_err "mise required (the manifest's source of truth)"
    return 2
  }
  mise_raw="$(MISE_OFFLINE=1 mise ls --json 2>/dev/null)" || {
    ui_err "mise ls --json failed"
    return 3
  }

  body="$(_env_emit_manifest "$mise_raw")"
  rendered="$(_env_emit_render "$format" "$pretty" "$body")"
  if [[ -n "$output" && "$output" != - ]]; then
    _env_emit_save "$output" "$rendered"
  else
    printf '%s\n' "$rendered"
  fi
}
