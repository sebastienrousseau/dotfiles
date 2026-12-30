#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
#
# Gateway-token contracts of defaults/dot_local/bin/executable_dot-ai-proxy
# (`local on` → _gateway_token). The mutation gate found these unprotected:
#
#   * a freshly minted token file is exactly 43 URL-safe characters plus
#     one trailing newline, so dot-ai-serve's line reader and `read -r`
#     agree on the token (the `&& echo >>` after the random draw);
#   * a token file that exists but holds no token is a failure: `local on`
#     exits 1 and writes no routing env, instead of routing the fleet with
#     an empty key (the `[[ -n "$tok" ]] || return 1` guard);
#   * when mktemp cannot create the token's temp file nothing is written
#     and `local on` fails the same way.
#
# HOME, XDG state and config all live in a mktemp dir; PATH is stub-only,
# so nothing is started and nothing reaches the real ~/.local/state.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

PROXY="$REPO_ROOT/defaults/dot_local/bin/executable_dot-ai-proxy"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/aiproxy-token.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

BASE="$WORK/base"
NOMKTEMP="$WORK/nomktemp"
mkdir -p "$BASE" "$NOMKTEMP"
ln -sf "${BASH:-$(command -v bash)}" "$BASE/bash"
for tool in sh mkdir mktemp tr head base64 ln rm cat kill; do
  resolved="$(command -v "$tool" 2>/dev/null || true)"
  [[ -n "$resolved" ]] && ln -sf "$resolved" "$BASE/$tool"
done
printf '#!/usr/bin/env bash\necho "mktemp: refused" >&2\nexit 1\n' >"$NOMKTEMP/mktemp"
chmod +x "$NOMKTEMP/mktemp"

OUT=""
RC=0
# px <home> <path> <args…> — run the proxy against a private HOME on a PATH
# of nothing but the given directories; sets OUT / RC.
px() {
  local home="$1" path="$2"
  shift 2
  RC=0
  mkdir -p "$home"
  OUT="$(env -u DOT_AI_API_KEY HOME="$home" XDG_STATE_HOME="$home/.local/state" \
    XDG_CONFIG_HOME="$home/.config" PATH="$path" NO_COLOR=1 DOT_AI_PORT=59997 \
    "${BASH:-bash}" "$PROXY" "$@" 2>&1 </dev/null)" || RC=$?
}

test_start "ai_proxy_new_token_is_43_chars_and_one_newline"
H="$WORK/fresh"
px "$H" "$BASE" local on
TOKEN="$H/.local/state/dot/ai/serve/gateway.token"
assert_equals 0 "$RC" "local on succeeds"
assert_file_exists "$TOKEN" "token file created"
assert_equals 44 "$(wc -c <"$TOKEN" | tr -d ' ')" "token file is 43 chars + newline"
assert_equals "0a" "$(tail -c 1 "$TOKEN" | od -An -tx1 | tr -d ' \n')" "the last byte is a newline"
tok="$(head -n 1 "$TOKEN")"
assert_true "[[ '$tok' =~ ^[A-Za-z0-9_-]{43}$ ]]" "token is 43 URL-safe characters"
assert_file_contains "$H/.config/dotfiles/ai-local.env" "ANTHROPIC_AUTH_TOKEN=\"$tok\"" "routing env carries the token"

# A folder stands where each file goes: `rm -f` and `>` both fail on it.
for file in ai-local.env ai-local.fish; do
  test_start "ai_proxy_says_when_it_cannot_write_${file//[^a-z]/_}"
  H="$WORK/unwritable-$file"
  mkdir -p "$H/.config/dotfiles/$file"
  px "$H" "$BASE" local on
  assert_equals 1 "$RC" "local on fails"
  assert_contains "Could not write" "$OUT" "and says why"
  assert_not_contains "Routing ON" "$OUT" "and does not claim to route"
done

test_start "ai_proxy_empty_token_file_fails_local_on"
H="$WORK/empty"
mkdir -p "$H/.local/state/dot/ai/serve"
printf '\n' >"$H/.local/state/dot/ai/serve/gateway.token"
px "$H" "$BASE" local on
assert_equals 1 "$RC" "local on fails on an empty token"
assert_contains "Could not read or create the gateway token" "$OUT" "the failure is reported"
assert_false "[[ -e '$H/.config/dotfiles/ai-local.env' ]]" "no routing env is written with an empty key"
assert_false "[[ -e '$H/.config/dotfiles/ai-local.fish' ]]" "no fish routing env either"

test_start "ai_proxy_mktemp_failure_writes_no_token"
H="$WORK/nomk"
px "$H" "$NOMKTEMP:$BASE" local on
assert_equals 1 "$RC" "local on fails when the temp file cannot be made"
assert_contains "Could not read or create the gateway token" "$OUT" "the failure is reported"
assert_false "[[ -e '$H/.local/state/dot/ai/serve/gateway.token' ]]" "no token file appears"
assert_false "[[ -e '$H/.config/dotfiles/ai-local.env' ]]" "no routing env is written"

# ── Minting must not depend on SIGPIPE ───────────────────────────────
# GitHub's runners start every step with SIGPIPE ignored. The old draw,
# `tr -dc … </dev/urandom | head -c 43`, relied on head's exit killing tr;
# with the signal ignored BSD tr read /dev/urandom until the job died,
# and every macOS reliability lane hung for hours. Mint with the signal
# ignored under a bound: it must finish, and the token must be whole.
test_start "ai_proxy_mints_a_token_with_sigpipe_ignored"
SIGPIPE_HOME="$WORK/sigpipe-home"
mkdir -p "$SIGPIPE_HOME"
rc=0
run_with_timeout 15 bash -c '
  trap "" PIPE
  HOME="$1" XDG_STATE_HOME="$1/.local/state" XDG_CONFIG_HOME="$1/.config" \
    PATH="$2:/usr/bin:/bin" bash "$3" local on' _ "$SIGPIPE_HOME" "$BASE" "$PROXY" >/dev/null 2>&1 || rc=$?
assert_not_equals "124" "$rc" "minting finishes with SIGPIPE ignored (124 = hung until the bound)"
assert_equals "0" "$rc" "local on succeeds"
sigpipe_token="$SIGPIPE_HOME/.local/state/dot/ai/serve/gateway.token"
assert_file_exists "$sigpipe_token" "token file written"
assert_equals "44" "$(wc -c <"$sigpipe_token" | tr -d ' ')" "43 characters plus one newline"
assert_true "LC_ALL=C grep -qE '^[A-Za-z0-9_-]{43}\$' '$sigpipe_token'" "token is 43 URL-safe characters"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
