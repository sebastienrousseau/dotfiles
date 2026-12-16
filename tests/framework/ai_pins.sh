#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Pinned AI tool versions for tests.
#
# Tests that assert an install command (`mise use -g codex@X`) read X from
# [ai_tools] in defaults/.chezmoidata.toml instead of a literal, so a pin
# bump does not have to edit every suite that names the tool.

# ai_tool_pin TOOL [DATA_FILE]
# Prints the version [ai_tools] pins for TOOL (its key, e.g. codex or
# npm:@qwen-code/qwen-code). Returns 1 when the key is absent.
ai_tool_pin() {
  local tool="$1"
  local data="${2:-${REPO_ROOT:?REPO_ROOT must be set}/defaults/.chezmoidata.toml}"
  awk -v key="\"$tool\"" '
    /^\[/ { in_section = ($0 == "[ai_tools]"); next }
    in_section && $1 == key && $2 == "=" {
      v = $3; gsub(/"/, "", v); print v; found = 1; exit
    }
    END { exit !found }
  ' "$data"
}
