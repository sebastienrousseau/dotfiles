#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/ai/libexec/ai.sh.
# Version probing for `dot ai list`: run `<tool> --version` from a private
# scratch directory and pick the line that carries the version.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_AI_PROBE_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_AI_PROBE_LOADED=1

_AI_PROBE_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=../../../../lib/dot/probe.sh
source "${DOT_SDK:-$_AI_PROBE_DIR/../../../../lib/dot}/probe.sh" # dot_probe

# A version line: a standalone token such as 1.2, v0.94.2 or 2025.09.12-abc,
# not one embedded in a path or file name (crush_0.94.2_Darwin, /v0.94.2/).
AI_VERSION_RE='(^|[[:space:]])v?[0-9]+[.][0-9]+[^[:space:]/_]*([[:space:]]|[(]|$)'

# _ai_version_line — read `<tool> --version` output on stdin and print the
# line that carries the version: the last line with a standalone version
# token, else the first line. Install shims (the npm crush wrapper) print
# download and extraction progress before the real version line.
_ai_version_line() {
  awk -v re="$AI_VERSION_RE" 'NR == 1 { first = $0 } $0 ~ re { last = $0 }
    END { if (last != "") print last; else if (NR) print first }'
}

# _ai_probe_version <bin> — run `<bin> --version` from a private scratch
# directory (removed afterwards) and print its version line. Some shims unpack
# downloads into the current directory (archive-XXXXXX), which littered
# whatever directory `dot ai list` ran from. An agent that gives no answer in
# DOT_AI_PROBE_SECONDS (8) has none. The answer goes to a file, not a pipe:
# an updater that the agent leaves running would hold a pipe open, and `dot`
# waited for it.
_ai_probe_version() {
  local dir out=""
  dir="$(mktemp -d "${TMPDIR:-/tmp}/dot-ai-probe.XXXXXX")" || return 0
  (cd "$dir" && dot_probe "${DOT_AI_PROBE_SECONDS:-8}" "$1" --version >.dot-answer) || true
  out="$(_ai_version_line <"$dir/.dot-answer")" || true
  rm -rf "${dir:?}"
  [[ -n "$out" ]] && printf '%s\n' "$out"
  return 0
}

_ai_extract_version() {
  local bin="$1"
  local output version
  output=$(_ai_probe_version "$bin")
  version=$(printf '%s' "$output" | sed 's/^[^0-9]*//' | sed 's/[[:space:]]*$//' | sed 's/\.$//')
  [[ -n "$version" ]] && printf '%s\n' "$version" || printf 'installed\n'
}
