#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# ai_core status, download, start and query against stubs of curl, nc, gh
# and copilot: which provider answers, and what is installed. A mismatched
# download is in test_ai_core_download_verify.sh. No case reaches the
# network, and the "model" is a stub script.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

AI_CORE="$REPO_ROOT/defaults/dot_local/bin/executable_ai_core"
WORK="$(mktemp -d -t dot-aicore.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
HOST="$WORK/host"
BASE="$WORK/base"
MODELS="$WORK/data/ai/models"
MODEL="$MODELS/llava-v1.5-7b-q4.llamafile"
mkdir -p "$HOST" "$BASE" "$WORK/copilot" "$WORK/gh" "$WORK/shasum"
# Each tool runs with the PATH of this test: the one found may be a wrapper
# that looks there for the real one.
ln -s "$(type -P bash)" "$HOST/bash"
for tool in awk cat chmod mkdir mv rm; do
  printf '#!/bin/sh\nPATH=%q exec %q "$@"\n' "$PATH" "$(type -P "$tool")" >"$HOST/$tool"
  chmod +x "${HOST:?}/$tool"
done
# stub FILE BODY: a stub that logs its name and arguments, then runs BODY.
stub() {
  printf '#!/usr/bin/env bash\necho "${0##*/} $*" >>"%s"\n%s\n' "$WORK/calls" "$2" >"$1"
  chmod +x "$1"
}
# curl: a download writes a "model" that logs its arguments; a query answers.
stub "$BASE/curl" "$(
  cat <<EOF
[[ -z "\${CURL_FAILS:-}" ]] || exit 22
while [[ \$# -gt 0 ]]; do
  if [[ "\$1" == -o ]]; then
    printf '#!/usr/bin/env bash\necho "model \$*" >>"%s"\n' "$WORK/calls" >"\$2"
    exit 0
  fi
  shift
done
echo '{"content": "the answer"}'
EOF
)"
stub "$BASE/nc" '[[ -n "${SERVER_UP:-}" ]]'
JQ="$(type -P jq || true)"
[[ -z "$JQ" ]] || ln -s "$JQ" "$BASE/jq"
stub "$WORK/copilot/copilot" 'echo "copilot says"'
stub "$WORK/gh/gh" '[[ "$*" != "copilot --version" || -z "${NO_EXTENSION:-}" ]] && echo "gh says"'
printf '#!/bin/sh\necho "$SUM  $1"\n' >"$BASE/sha256sum"
printf '#!/bin/sh\necho "$SUM  $3"\n' >"$WORK/shasum/shasum"
chmod +x "$BASE/sha256sum" "$WORK/shasum/shasum"

# core ANSWER VAR=value... -- ARGS...: sets OUT, RC and CALLS.
core() {
  local answer="$1" envs=()
  shift
  while [[ "$1" != -- ]]; do
    envs+=("$1")
    shift
  done
  shift
  : >"$WORK/calls"
  RC=0
  OUT="$(printf '%s' "$answer" | env HOME="$WORK" XDG_DATA_HOME="$WORK/data" PATH="$BASE:$HOST" SUM=wrong \
    ${envs[@]+"${envs[@]}"} bash "$AI_CORE" "$@" 2>&1)" || RC=$?
  CALLS="$(cat "$WORK/calls")"
}

test_start "usage"
core "" -- --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "{status|download|start|query}" "$OUT" "and lists the commands"
core "" -- frobnicate
assert_equals "1" "$RC" "an unknown command exits 1"
core "" -- query
assert_equals "1" "$RC" "a query without a prompt exits 1"
assert_contains "query <prompt>" "$OUT" "and shows how to ask"

test_start "status_without_any_provider"
core "" -- status
assert_contains "Local LLM: Not installed" "$OUT" "no model"
assert_contains "GitHub Copilot CLI: Not available" "$OUT" "no Copilot"

test_start "status_with_copilot"
core "" "PATH=$WORK/copilot:$BASE:$HOST" -- status
assert_contains "GitHub Copilot CLI: Available" "$OUT" "the copilot command"
core "" "PATH=$WORK/gh:$BASE:$HOST" -- status
assert_contains "GitHub Copilot CLI: Available" "$OUT" "or gh with its extension"
core "" "PATH=$WORK/gh:$BASE:$HOST" NO_EXTENSION=1 -- status
assert_contains "GitHub Copilot CLI: Not available" "$OUT" "but not gh alone"

test_start "download_declined_or_failed"
core n -- download
assert_equals "1" "$RC" "a no exits 1"
assert_contains "Skipping download" "$OUT" "says so"
assert_empty "$CALLS" "and downloads nothing"
core y CURL_FAILS=1 -- start
assert_equals "1" "$RC" "a failed download ends start"
assert_contains "Download failed." "$OUT" "says so"
assert_equals "" "$(ls "$MODELS")" "and leaves no file"

test_start "download_of_the_pinned_model"
core y -- download
pin="$(sed -n 's/.*expected \([0-9a-f]*\),.*/\1/p' <<<"$OUT")"
assert_equals "64" "${#pin}" "the pinned SHA-256 is known"
core y "SUM=$pin" -- download
assert_equals "0" "$RC" "matching bytes are installed"
assert_contains "Download verified. Model saved to $MODEL" "$OUT" "says where"
assert_contains "--proto =https --tlsv1.2 -fL -o $MODEL.partial https://" "$CALLS" "over https only"
assert_equals "${MODEL##*/}" "$(ls "$MODELS")" "no partial file is left"
core "" -- status
assert_contains "Local LLM: Installed ($MODEL)" "$OUT" "status sees it"

test_start "start_runs_the_model"
core "" -- start
assert_equals "0" "$RC" "exits 0"
assert_contains "Server started on port 8080" "$OUT" "names the port"
tries=0
until [[ -s "$WORK/calls" || "$tries" -ge 50 ]]; do
  tries=$((tries + 1))
  sleep 0.1
done
assert_equals "model --server --nobrowser --port 8080" "$(cat "$WORK/calls")" "the model is the server"

test_start "download_checks_the_sum_with_shasum"
rm -f "$MODEL" "$BASE/sha256sum"
core y "SUM=$pin" "PATH=$BASE:$WORK/shasum:$HOST" -- download
assert_equals "0" "$RC" "where there is no sha256sum"
assert_file_exists "$MODEL" "the model is installed"

all="PATH=$WORK/copilot:$WORK/gh:$BASE:$HOST"
if [[ -n "$JQ" ]]; then
  test_start "query_asks_the_local_server"
  core "" "$all" SERVER_UP=1 -- query "list files"
  assert_equals "the answer" "$OUT" "its content is printed"
  assert_contains 'http://localhost:8080/completion -H Content-Type: application/json -d {' "$CALLS" "it gets JSON"
  assert_not_contains "copilot" "$CALLS" "and nobody else is asked"

  # The prompt was pasted into the JSON, where a quote ended the string.
  test_start "query_sends_any_prompt_as_it_is"
  prompt='say "hi", \n is not a newline
but this is", "n_predict": 9, "x": "'
  core "" "$all" SERVER_UP=1 -- query "$prompt"
  body="${CALLS#* -d }"
  assert_equals "$prompt" "$("$JQ" -r .prompt <<<"$body" 2>&1)" "quotes, backslashes and lines"
  assert_equals "128 2" "$("$JQ" -r '"\(.n_predict) \(length)"' <<<"$body" 2>&1)" "and it cannot set another field"
else
  echo "  (skip) the local server: jq not available, which ai_core needs for it"
fi

test_start "query_asks_the_next_provider_there_is"
core "" "$all" -- query "list files"
assert_contains "copilot -p list files" "$CALLS" "no server: Copilot"
assert_contains "Local server not running" "$OUT" "and the user is told"
core "" "PATH=$WORK/gh:$BASE:$HOST" -- query "list files"
assert_contains "gh copilot explain list files" "$CALLS" "then gh's extension"
core "" -- query "list files"
assert_contains "No AI provider available" "$OUT" "none: says what to do"

print_summary
