#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Example: the `dot ai` fleet — command surface, steering styles, gateway.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

printf 'The dot ai command surface:\n'
cat <<'SURFACE'
  dot ai                      open the screen of threads
  dot ai "fix the bug"        one-shot on Claude
  dot ai codex "add tests"    one-shot on a named tool
  dot ai start [tool]         interactive session
  dot ai list                 what is installed
  dot ai install [all|<tool>] install fleet tools
  dot ai gateway serve        local Claude gateway, and route the fleet through it
  dot ai cost show            spend report
  dot ai login [tool]         authenticate
  dot ai check                health-check fleet + gateway
SURFACE

printf '\nAI identity: %s\n' "$repo_root/dot_config/ai/identity.md"
printf '\nSteering styles (use with --style <name>):\n'
for pattern in "$repo_root"/dot_config/ai/patterns/*.md; do
  [[ -f "$pattern" ]] || continue
  name="$(basename "$pattern" .md)"
  printf '  %-14s %s\n' "$name" "$pattern"
done

printf '\nLocal Claude gateway (dot ai gateway serve):\n'
printf '  Serves Claude, on your ANTHROPIC_API_KEY, over the Anthropic (/v1/messages)\n'
printf '  and OpenAI (/v1/chat/completions) protocols at http://127.0.0.1:3456.\n'

# Verify the AI command modules parse.
for f in \
  "plugins/ai/libexec/ai.sh" \
  "plugins/ai/libexec/ai/ai-commands.sh" \
  "plugins/ai/libexec/ai/ai-install.sh" \
  "plugins/ai/libexec/ai/ai-probe.sh" \
  "plugins/ai/libexec/ai-setup.sh"; do
  bash -n "$repo_root/$f" || {
    printf 'FAIL: %s\n' "$f" >&2
    exit 1
  }
done
printf '\nAI scripts pass syntax check.\n'
