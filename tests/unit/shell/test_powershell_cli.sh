#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

DISPATCHER="$REPO_ROOT/bin/dot.ps1"
MODULE="$REPO_ROOT/scripts/dot/powershell/Dot.psm1"
SMOKE="$REPO_ROOT/tools/ci/windows-smoke-test.ps1"

test_start "powershell_dispatcher_exists"
assert_file_exists "$DISPATCHER" "native dispatcher exists"
test_start "powershell_module_exists"
assert_file_exists "$MODULE" "native module exists"
test_start "powershell_smoke_exists"
assert_file_exists "$SMOKE" "Windows smoke test exists"

for function in Get-DotVersion Invoke-DotHelp Test-DotAgentsSync \
  Invoke-DotChezmoi Get-DotStatus Get-DotSourcePath Invoke-DotDoctor \
  Get-DotEnvironment Get-DotAgents Get-DotFleetStatus; do
  test_start "powershell_exports_${function}"
  assert_file_contains "$MODULE" "$function" "module exposes $function"
done

test_start "powershell_ci_analyzes_module"
assert_file_contains "$SMOKE" "scripts/dot/powershell/Dot.psm1" \
  "PSScriptAnalyzer covers the native module"
test_start "powershell_ci_analyzes_dispatcher"
assert_file_contains "$SMOKE" "bin/dot.ps1" \
  "PSScriptAnalyzer covers the native dispatcher"

pwsh_version="$(pwsh -NoProfile -Command '$PSVersionTable.PSVersion.Major' 2>/dev/null || true)"
if [[ "$pwsh_version" =~ ^[0-9]+$ ]]; then
  for file in "$DISPATCHER" "$MODULE" "$SMOKE"; do
    test_start "powershell_parses_$(basename "$file" | tr '.-' '__')"
    if DOT_PS_FILE="$file" pwsh -NoProfile -Command '
      $tokens = $errors = $null
      [System.Management.Automation.Language.Parser]::ParseFile(
        $env:DOT_PS_FILE, [ref]$tokens, [ref]$errors) | Out-Null
      if ($errors.Count -gt 0) { exit 1 }
    ' >/dev/null 2>&1; then
      ((TESTS_PASSED++)) || true
      printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
    else
      ((TESTS_FAILED++)) || true
      printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST"
    fi
  done
fi

PS_WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-ps1.XXXXXX")"
trap 'rm -rf "${PS_WORK:?}"' EXIT
mkdir -p "$PS_WORK/home"

# Routing, run for real: only ADR-020 spellings are native; old names and
# `dot update` go to bin/dot, so they behave as on macOS and Linux.
if [[ "$pwsh_version" =~ ^[0-9]+$ ]]; then
  ps1() { CHEZMOI_SOURCE_DIR="$REPO_ROOT" pwsh -NoProfile -File "$DISPATCHER" "$@" 2>&1; }
  test_start "powershell_routes_new_spellings_natively"
  assert_equals "$(bash "$REPO_ROOT/bin/dot" -V)" "$(ps1 -V)" "-V prints the same line"
  assert_equals "$(bash "$REPO_ROOT/bin/dot" -V)" "dot $(ps1 version)" "version alone prints the number"
  assert_contains "[OK] AGENTS.md in sync with CLAUDE.md" "$(ps1 agent context check)" "agent context check is native"
  test_start "powershell_sends_old_names_to_bin_dot"
  assert_contains "'dot agents' was removed; use 'dot agent context'" "$(ps1 agents check)" \
    "an old name is refused, as bin/dot refuses it"
  assert_contains "dot update is short for dot system update" "$(ps1 update --help)" \
    "dot update is dot system update, not chezmoi update"

  # A native view must not swallow what it does not know: `dot doctor score
  # show`, `dot apply --help` and the like ran the bare command before.
  test_start "powershell_gives_bin_dot_every_word_it_does_not_answer_itself"
  export HOME="$PS_WORK/home" XDG_CONFIG_HOME="$PS_WORK/home/.config" XDG_STATE_HOME="$PS_WORK/home/.state" \
    XDG_CACHE_HOME="$PS_WORK/home/.cache" XDG_DATA_HOME="$PS_WORK/home/.data"
  for line in "doctor --help" "doctor score show --help" "doctor no-such-word" "apply --help" "diff -h" \
    "status --help" "cd --help" "tool list --help" "fleet status --help" "agent context check --help" \
    "help no-such-topic"; do
    read -ra words <<<"$line"
    want="$(bash "$REPO_ROOT/bin/dot" "${words[@]}" 2>&1)" && want_rc=0 || want_rc=$?
    got="$(ps1 "${words[@]}")" && rc=0 || rc=$?
    assert_equals "$want_rc:$want" "$rc:$got" "dot $line"
  done

  # Stand-ins for the tools the native views call.
  STUBS="$PS_WORK/stubs"
  mkdir -p "$STUBS"
  printf '#!/bin/sh\necho "$*" >>"%s/calls"\n' "$PS_WORK" >"$STUBS/chezmoi"
  cat >"$STUBS/mise" <<'SH'
#!/bin/sh
echo '{"go":[{"version":"1.26.1","requested_version":"1.26","installed":true,"active":true,"source":{"type":"mise.toml","path":"/x"}},{"version":"1.25.0","installed":true,"active":false}]}'
SH
  chmod +x "${STUBS:?}/chezmoi" "${STUBS:?}/mise"
  with_tools() { PATH="$STUBS:$PATH" "$@"; }

  test_start "powershell_prints_the_same_json"
  assert_equals "$(bash "$REPO_ROOT/bin/dot" version --json | jq -S .)" "$(ps1 version --json | jq -S .)" "version --json"
  assert_equals "$(with_tools bash "$REPO_ROOT/bin/dot" tool list --json | jq -S .)" \
    "$(with_tools ps1 tool list --json | jq -S .)" "tool list --json, item by item"
  assert_equals "$(with_tools bash "$REPO_ROOT/bin/dot" fleet status --json | jq -c 'keys')" \
    "$(with_tools ps1 fleet status --json | jq -c 'keys')" "fleet status --json has the same fields"

  # Without an answer from chezmoi, both say unknown and end with 1.
  test_start "powershell_ends_a_fleet_status_as_bin_dot_does"
  ANSWERS="$PS_WORK/answers"
  mkdir -p "$ANSWERS"
  for answer in "true" "echo ' M .zshrc'" "exit 3"; do
    printf '#!/bin/sh\n[ "$1" != status ] || %s\n' "$answer" >"$ANSWERS/chezmoi"
    chmod +x "$ANSWERS/chezmoi"
    for form in "fleet status --json" "fleet status"; do
      read -ra words <<<"$form"
      want_rc=0 rc=0
      want="$(PATH="$ANSWERS:$PATH" bash "$REPO_ROOT/bin/dot" "${words[@]}" 2>&1)" || want_rc=$?
      got="$(PATH="$ANSWERS:$PATH" ps1 "${words[@]}")" || rc=$?
      state() { grep -oE "clean|drifted|unknown" <<<"$1"; }
      assert_equals "$want_rc $(state "$want")" "$rc $(state "$got")" "dot $form, where chezmoi status is: $answer"
    done
  done
  assert_equals "1 unknown" "$rc $(state "$got")" "no answer is no success"

  test_start "powershell_hands_options_to_chezmoi"
  : >"$PS_WORK/calls"
  with_tools ps1 apply --dry-run --verbose >/dev/null
  assert_equals "apply --dry-run --verbose" "$(cat "$PS_WORK/calls")" "apply keeps its options"

  test_start "powershell_without_bash_says_so"
  mkdir -p "$PS_WORK/nobash"
  pwsh_path="$(command -v pwsh)"
  rc=0
  out="$(PATH="$PS_WORK/nobash" "$pwsh_path" -NoProfile -File "$DISPATCHER" doctor score show 2>&1)" || rc=$?
  assert_equals 2 "$rc" "it exits 2"
  assert_contains "'dot doctor score show' needs bash" "$out" "and names the command and what it needs"
else
  test_skip "PowerShell is not installed"
fi

print_summary
