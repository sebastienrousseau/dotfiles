#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# ai-update runs every updater even when one fails, reports each failure,
# and exits 1 if any failed. Every external command is a stub in a sandbox
# (sudo only records), so nothing is updated for real.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

AIU="$REPO_ROOT/defaults/dot_local/bin/executable_ai-update"
REAL_BASH="$(command -v bash)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# The tools each case stubs as present are missing from the base system.
SYS="$(host_path_without "$WORK/sys" brew claude goose lms mise node npm ollama pipx)"

# aiu <os> "<present tools>" "<failing tools>": run ai-update; sets rc/out.
aiu() {
  local os="$1" present="$2" failing="$3" t p d="$WORK/case"
  shift 3
  rm -rf "$d" && mkdir -p "$d/home" "$d/stubs" "$d/tools"
  for t in awk sed grep tr head tail cat mktemp rm chmod printf dirname basename env; do
    p="$(command -v "$t" 2>/dev/null || true)"
    [[ -n "$p" && "$p" == /* ]] && ln -s "$p" "$d/tools/$t"
  done
  mk() {
    {
      printf '#!%s\n' "$REAL_BASH"
      printf 'printf "%%s\\n" "%s $*" >>"%s/calls"\n' "$1" "$d"
      [[ " $failing " == *" $1 "* ]] && printf 'exit 1\n'
      printf '%s\n' "$2"
    } >"$d/stubs/$1"
    chmod +x "$d/stubs/$1"
  }
  mk chezmoi "echo '$REPO_ROOT/defaults'"
  mk uname "case \"\${1:-}\" in -m) echo ${AIU_ARCH:-x86_64} ;; *) echo $os ;; esac"
  mk sudo 'exit 0'
  mk curl 'exit 1'
  for t in $present; do
    # shellcheck disable=SC2016 # stub bodies are scripts the stub runs; they expand there
    case "$t" in
      node) mk node 'echo v24.1.0' ;;
      mise) mk mise '[ "${1:-}" = --version ] && echo "2026.9.9 macos-arm64"; exit 0' ;;
      ollama) mk ollama 'echo "ollama version is 0.9.1"' ;;
      # With no server running, ollama --version prints two warnings.
      ollama-noserver) mk ollama 'echo "Warning: could not connect to a running Ollama instance"
          echo "Warning: client version is 0.40.3"' ;;
      # An ollama mise manages: on PATH from a mise shims directory.
      mise-ollama) mk ollama 'echo "ollama version is 0.9.1"' && mkdir -p "$d/mise/shims" &&
        mv "$d/stubs/ollama" "$d/mise/shims/ollama" ;;
      # Homebrew with ollama as a formula only, or as a cask only.
      brew-formula) mk brew 'case "$1 ${2:-}" in "list --cask") exit 1 ;; esac; exit 0' ;;
      brew-cask) mk brew 'case "$1 ${2:-}" in "list --formula") exit 1 ;; esac; exit 0' ;;
      # pipx whose venvs lost their Python: upgrade-all fails until
      # reinstall-all has run.
      stale-pipx) mk pipx 'case "$1" in upgrade-all) [ -f "$HOME/reinstalled" ] && exit 0
          echo "Not upgrading ruff. It has an invalid python interpreter /x/bin/python."; exit 1 ;;
        reinstall-all) : >"$HOME/reinstalled" ;; esac' ;;
      local-goose) mkdir -p "$d/home/.local/bin" && printf '#!/bin/sh\n' >"$d/home/.local/bin/goose" &&
        chmod +x "$d/home/.local/bin/goose" ;;
      # The run would otherwise end, and kill the keepalive, before its
      # first round: mise (called after the keepalive starts) waits up to
      # 10 s for a refresh. /bin/sleep, as `sleep` is the stub.
      sleep-short) mk sleep 'exit 0' && mk mise "for _ in {1..1000}; do grep -q '^sudo -n true' '$d/calls' && break; /bin/sleep 0.01; done; exit 0" ;;
      # A source whose download helper hands over a canned file, so the
      # steps after a verified download run without the network.
      fake-verifier) mkdir -p "$d/src/lib/dot" && mk chezmoi "echo '$d/src/defaults'" &&
        printf '%s\n' "download_verified_script() { echo \"script \$1 \${3:-}\" >>'$d/calls'; echo 'echo ran CONFIGURE=\$CONFIGURE >>\"$d/calls\"; exit ${AIU_INSTALLER_RC:-0}' >\"\$2\"; }" \
          "download_verified_asset() { echo \"asset \$1 \$3\" >>'$d/calls'; echo archive >\"\$4\"; }" \
          >"$d/src/lib/dot/verified-download.sh" ;;
      no-verifier) mk chezmoi "echo '$d/gone/defaults'" ;;
      # GitHub's answer to "which release is the latest".
      release) mk curl "printf 'HTTP/2 302\r\nlocation: https://github.com/ollama/ollama/releases/tag/v9.8.7\r\n'" ;;
      # sudo that authenticates but fails one command.
      sudo-notar) mk sudo 'case "$1" in tar) exit 1 ;; esac; cat >/dev/null; exit 0' ;;
      sudo-noapt) mk sudo 'case "$*" in "apt install"*) exit 1 ;; esac; exit 0' ;;
      *) mk "$t" 'exit 0' ;;
    esac
  done
  rc=0
  out="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$d/home" PATH="$d/stubs:$d/mise/shims:$d/tools:$SYS" TERM=dumb TMPDIR="$d" \
    "$REAL_BASH" "$AIU" "$@" </dev/null 2>&1)" || rc=$?
}

# env -i would drop the coverage run's tracer as well: pass it on.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
test_start "ai_update_clean_run_exits_0"
aiu Darwin "mise brew node pipx claude" ""
assert_equals "0" "$rc" "every updater succeeded"

# It took any word for a start: --help updated everything, with sudo.
test_start "ai_update_help_and_unknown_words_update_nothing"
aiu Linux "mise brew node pipx claude" "" --help
assert_equals "0" "$rc" "--help succeeds"
assert_contains "Usage: ai-update" "$out" "and says what the command does"
assert_file_not_exists "$WORK/case/calls" "without starting anything"
aiu Linux "mise brew node pipx claude" "" --dry-run
assert_equals "1 Unknown option: --dry-run (usage: ai-update)" "$rc $out" "an unknown word is refused"
assert_file_not_exists "$WORK/case/calls" "before anything starts"

aiu Darwin "mise brew node pipx claude" ""
test_start "ai_update_clean_run_says_ready"
assert_contains "Dotfiles Environment Ready" "$out" "the ready banner"

test_start "ai_update_brew_failure_is_reported_not_done"
aiu Darwin "mise brew pipx" "brew"
assert_contains "brew update/upgrade failed" "$out" "a failing brew is an error, not 'done'"

test_start "ai_update_continues_after_a_failure"
assert_contains "Pipx tools" "$out" "later updaters still run"

test_start "ai_update_exits_1_when_anything_failed"
assert_equals "1" "$rc" "the run reports the failure in its status"

test_start "ai_update_summary_counts_failures"
assert_contains "1 update(s) failed" "$out" "the summary names the count"

test_start "ai_update_npm_failure_does_not_abort"
aiu Darwin "mise claude" "mise"
assert_contains "Claude Code" "$out" "a failing npm update no longer ends the run"

test_start "ai_update_pipx_failure_does_not_abort"
aiu Darwin "pipx lms" "pipx lms"
assert_contains "2 update(s) failed" "$out" "pipx and lms both counted"

test_start "ai_update_pipx_stale_interpreter_is_rebuilt"
aiu Darwin "stale-pipx" ""
assert_equals "0" "$rc" "the run succeeds once the venvs are rebuilt"
assert_equals "pipx upgrade-all|pipx reinstall-all|pipx upgrade-all" \
  "$(grep -E '^pipx (upgrade|reinstall)' "$WORK/case/calls" | paste -sd'|' -)" "upgrade, rebuild, upgrade again"

test_start "ai_update_pipx_other_failure_is_not_rebuilt"
aiu Darwin "pipx" "pipx"
assert_equals "1" "$rc" "a plain failure still fails"
assert_equals "pipx upgrade-all" "$(grep -E '^pipx (upgrade|reinstall)' "$WORK/case/calls" | paste -sd'|' -)" \
  "no reinstall without the stale-interpreter message"

test_start "ai_update_version_report_shows_na_for_missing_tools"
aiu Darwin "node" ""
assert_contains "N/A" "$(printf '%s\n' "$out" | grep 'Mise:')" "a missing mise reads N/A, not blank"

test_start "ai_update_version_report_shows_present_versions"
assert_contains "v24.1.0" "$(printf '%s\n' "$out" | grep 'Node:')" "node's version is shown"

test_start "ai_update_linux_sudo_failure_stops_early"
aiu Linux "mise" "sudo"
assert_equals "1:yes" "$rc:$([[ "$out" == *"Sudo required"* ]] && echo yes)" "no sudo, no system updates"

# The keepalive sleeps between refreshes of the sudo timestamp; a sleep
# stub that returns at once lets it go round while the run lasts.
test_start "ai_update_linux_keepalive_sleeps_then_refreshes_sudo"
aiu Linux "mise sleep-short" ""
assert_file_contains "$WORK/case/calls" "sleep 60" "the keepalive waits between refreshes"
assert_file_contains "$WORK/case/calls" "sudo -n true" "the keepalive refreshes sudo without a prompt"
assert_equals "sleep 60" "$(grep -E '^(sleep|sudo -n)' "$WORK/case/calls" | head -1)" \
  "it sleeps before its first refresh"

# A native tool installed only under ~/.local/bin (not on PATH) is still
# updated; one that is nowhere is left alone.
test_start "ai_update_reinstalls_a_tool_found_only_in_local_bin"
aiu Darwin "local-goose" ""
assert_contains "Goose" "$out" "the ~/.local/bin copy is found"

test_start "ai_update_skips_a_native_tool_that_is_not_installed"
aiu Darwin "" ""
assert_equals "no" "$([[ "$out" == *Goose* ]] && echo yes || echo no)" "no goose, no goose step"

test_start "ai_update_macos_ollama_upgrades_through_brew"
aiu Darwin "ollama brew-cask" ""
assert_file_contains "$WORK/case/calls" "brew upgrade --cask ollama" "brew is asked to upgrade the cask"
assert_contains "done" "$(printf '%s\n' "$out" | grep -A1 'Ollama (macOS)')" "the cask upgrade is reported done"

test_start "ai_update_macos_ollama_formula_upgrades_the_formula"
aiu Darwin "ollama brew-formula" ""
assert_equals "brew upgrade ollama" "$(grep 'upgrade.*ollama' "$WORK/case/calls")" \
  "brew upgrades the formula, not a cask"
assert_contains "done" "$(printf '%s\n' "$out" | grep -A1 'Ollama (macOS)')" "the formula upgrade is reported done"

test_start "ai_update_macos_ollama_from_mise_is_left_to_its_pin"
aiu Darwin "mise-ollama brew-formula" ""
assert_equals "0" "$rc" "a pinned ollama is not a failure"
assert_contains "pinned by mise" "$(printf '%s\n' "$out" | grep -A1 'Ollama (macOS)')" "the mise pin owns the version"
assert_equals "no" "$(grep -q 'brew upgrade.*ollama' "$WORK/case/calls" && echo yes || echo no)" \
  "a shadowed brew copy is not what runs, so it is not the update"

test_start "ai_update_macos_ollama_brew_failure_falls_back_to_the_app"
aiu Darwin "ollama brew-cask" "brew"
assert_contains "Update via App" "$(printf '%s\n' "$out" | grep -A1 'Ollama (macOS)')" "a failed brew upgrade is not reported as done"

test_start "ai_update_version_report_ignores_ollama_warnings"
aiu Darwin "ollama-noserver" ""
report="$(printf '%s\n' "$out" | tr -d '\033' | sed 's/\[[0-9;]*m//g' | grep -A1 '^Ollama:' | paste -sd'|' -)"
assert_equals "Ollama:      0.40.3|Pipx:        N/A" "$report" \
  "one line, the client version, not the word 'instance'"

test_start "ai_update_linux_ollama_from_mise_is_left_to_its_pin"
aiu Linux "mise-ollama" ""
assert_equals "0" "$rc" "a pinned ollama on Linux is not a failure"
assert_contains "pinned by mise" "$(printf '%s\n' "$out" | grep -A1 'Ollama (Manual Deployment)')" "the mise pin owns the version on Linux too"

test_start "ai_update_linux_ollama_unsupported_arch_is_skipped"
AIU_ARCH=riscv64 aiu Linux "ollama" ""
assert_equals "0:yes" "$rc:$([[ "$out" == *"unsupported arch"* ]] && echo yes)" "an unknown arch skips ollama and the run succeeds"

test_start "ai_update_linux_ollama_unsupported_arch_does_not_stop_the_run"
assert_contains "Dotfiles Environment Ready" "$out" "the summary still prints"

test_start "ai_update_without_the_download_helper_stops"
aiu Darwin "no-verifier brew" ""
assert_equals "1" "$rc" "exits 1"
assert_contains "verified installer helper not found; run dot sync first" "$out" "says what to do"
assert_equals "" "$(grep '^brew' "$WORK/case/calls")" "and updates nothing"

test_start "ai_update_linux_mise_from_apt"
aiu Linux "mise pacman dpkg" "pacman"
assert_file_contains "$WORK/case/calls" "sudo apt install --only-upgrade -y mise" "apt upgrades the package it installed"
assert_equals "0" "$rc" "the run succeeds"
aiu Linux "mise pacman dpkg sudo-noapt" "pacman"
assert_equals "1" "$rc" "a failed apt upgrade fails the run"
assert_contains "apt could not upgrade mise" "$out" "and is named"

test_start "ai_update_reruns_the_verified_installer"
aiu Darwin "local-goose fake-verifier" ""
assert_file_contains "$WORK/case/calls" "script https://github.com/block/goose/releases/download/stable/download_cli.sh" "goose's installer is fetched"
assert_file_contains "$WORK/case/calls" "ran CONFIGURE=false" "and run without its setup questions"
AIU_INSTALLER_RC=1 aiu Darwin "local-goose fake-verifier" ""
assert_contains "installer failed" "$out" "an installer that fails is reported"

test_start "ai_update_linux_ollama_deploys_the_latest_release"
AIU_ARCH=aarch64 aiu Linux "ollama release fake-verifier zstd systemctl" ""
base=https://github.com/ollama/ollama/releases/download/v9.8.7
assert_equals "0" "$rc" "the run succeeds"
assert_file_contains "$WORK/case/calls" "asset $base/ollama-linux-arm64.tar.zst ollama-linux-arm64.tar.zst" "the archive for this machine is verified"
assert_equals "sudo systemctl stop ollama
sudo tar -x -C /usr/local
sudo chmod +x /usr/local/bin/ollama
sudo systemctl daemon-reload
sudo systemctl start ollama" "$(grep -E '^sudo (systemctl|tar|chmod)' "$WORK/case/calls")" \
  "the service stops, the archive is unpacked, the service starts"

test_start "ai_update_linux_ollama_reports_a_failed_unpack"
aiu Linux "ollama release fake-verifier zstd systemctl sudo-notar" ""
assert_equals "1" "$rc" "the run fails"
assert_contains "Ollama installation failed" "$out" "and says why"
assert_equals "" "$(grep 'systemctl start' "$WORK/case/calls")" "the service is not started on a broken install"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
