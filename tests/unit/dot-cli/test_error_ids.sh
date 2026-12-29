#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# The error ids of schemas/cli/errors.json: each error is caused for real and
# must end its first line with its id and exit as listed. The page they are
# documented on (tools/docs/gen_error_reference.py) must match them.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-error-ids.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
IDS="$REPO_ROOT/schemas/cli/errors.json"
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache"
export XDG_DATA_HOME="$WORK/data" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1
unset DOTFILES_INSECURE DOT_LOCKED DOT_LOCK_WAIT CHEZMOI_SOURCE_DIR
mkdir -p "$HOME" "$WORK/none" "$XDG_STATE_HOME/dot/theme"
SEEN=""

# raises ID COMMAND...: COMMAND fails with ID at the end of its first line of
# stderr, and with the exit code the registry gives.
raises() {
  local id="$1" rc=0 first want
  shift
  SEEN="$SEEN $id"
  test_start "error_id_$id"
  "$@" >/dev/null 2>"$WORK/err" </dev/null || rc=$?
  first="$(head -n 1 "$WORK/err")"
  assert_equals "[$id]" "${first##* }" "it ends: $first"
  want="$(jq -r --arg id "$id" '.errors[] | select(.id == $id) | .exit // "any"' "$IDS")"
  [[ "$want" == any && "$rc" -ne 0 ]] || assert_equals "$want" "$rc" "and exits $want"
}

dot() { bash "$REPO_ROOT/bin/dot" "$@"; }
# lib FILE COMMAND...: COMMAND of lib/dot/FILE, in a shell of its own.
lib() { bash -euo pipefail -c 'source "$1/lib/dot/$2"; shift 2; "$@"' _ "$REPO_ROOT" "$@"; }

raises dot.cli.E0001 dot no-such-command
raises dot.cli.E0001 dot tool no-such-word
raises dot.cli.E0001 dot secret no-such-word
raises dot.cli.E0002 dot mode
planned="$(awk -F'|' '$1 == "cmd" && $3 == "" { print $2; exit }' "$REPO_ROOT/lib/dot/data/commands.txt")"
if [[ -n "$planned" ]]; then
  read -ra words <<<"$planned"
  raises dot.cli.E0003 dot "${words[@]}"
fi
raises dot.cli.E0004 dot tool list --no-such-option
raises dot.cli.E0004 lib sdk.sh dot_check_options "dot x" "--yes" --no-such-option
raises dot.cli.E0005 dot help no-such-topic
ln -s "$$" "$XDG_STATE_HOME/dot/theme/lock"
raises dot.cli.E0006 lib lock.sh dot_lock theme
raises dot.cli.E0007 lib platform.sh dot_require_platform no-such-system
cp -R "$REPO_ROOT/lib/dot" "$WORK/sdk"
mv "$WORK/sdk/ui.sh" "$WORK/sdk/ui.keep"
raises dot.cli.E0008 bash -c '
  cp "$1/ui.keep" "$1/ui.sh"
  source "$1/sdk.sh"
  require_source_dir' _ "$WORK/sdk"
raises dot.cli.E0009 lib sdk.sh dot_need_tool no-such-tool "dot x"

printf '#!/bin/sh\necho hi\n' >"$WORK/script"
printf '%064d  https://example.com/pinned.sh\n' 0 >"$WORK/pins"
export DOTFILES_INSTALLER_MANIFEST="$WORK/pins"
# fetched SCRIPT_URL: download_verified_script, with curl giving $WORK/script.
fetched() {
  bash -euo pipefail -c '
    source "$1/lib/dot/verified-download.sh"
    _dot_fetch() { cp "$SCRIPT" "$2"; }
    download_verified_script "$2" "$3"' _ "$REPO_ROOT" "$1" "$WORK/got"
}
export SCRIPT="$WORK/script"
raises dot.security.E0001 fetched https://example.com/pinned.sh
raises dot.security.E0002 fetched https://example.com/unknown.sh
raises dot.security.E0003 fetched http://example.com/pinned.sh
raises dot.security.E0004 lib source-verify.sh _dot_source_refuse "nobody signed it"

test_start "every_id_is_raised_here"
missing=""
while IFS= read -r id; do
  [[ " $SEEN " == *" $id "* ]] || missing="$missing $id"
done < <(jq -r '.errors[] | select(has("retired") | not) | .id' "$IDS")
assert_equals "" "${missing# }" "no id is listed without a case"

GEN="$REPO_ROOT/tools/docs/gen_error_reference.py"
ROOT="$WORK/tree"
mkdir -p "$ROOT/schemas/cli" "$ROOT/docs/reference" "$ROOT/bin" "$ROOT/lib/dot"
# gen ARGS...: run the generator on the copy; sets rc and out.
gen() {
  rc=0
  out="$(python3 "$GEN" --root "$ROOT" "$@" 2>&1)" || rc=$?
}
# listed IDS...: the registry of the copy; an id ending in - is retired.
listed() {
  local id sep="" extra
  for id in "$@"; do
    extra=""
    [[ "$id" != *- ]] || extra=',"retired":"9.9.9"'
    printf '%s{"id":"%s","name":"n","meaning":"m","fix":"f"%s}' "$sep" "${id%-}" "$extra"
    sep=","
  done | sed 's/^/{"errors":[/; s/$/]}/' >"$ROOT/schemas/cli/errors.json"
}

test_start "the_error_page_is_held_to_the_code"
echo 'echo "x [dot.cli.E0001]"' >"$ROOT/bin/dot"
listed dot.cli.E0001
gen --check
assert_equals "1" "$rc" "a page that is not there is stale"
gen
gen --check
assert_equals "0:" "$rc:$out" "written, it is current"
listed dot.cli.E0001 dot.cli.E0001
gen
assert_contains "lists dot.cli.E0001 twice" "$out" "an id used for two errors"
listed dot.cli.E0002
gen
assert_contains "bin/dot prints dot.cli.E0001, which schemas/cli/errors.json does not list" "$out" "an unlisted id"
assert_contains "nothing prints dot.cli.E0002" "$out" "an id nobody prints"
listed dot.cli.E0001-
gen
assert_contains "bin/dot prints dot.cli.E0001, which was retired" "$out" "a retired id that is used again"
listed dot.cli.E0001 dot.cli.E0002-
gen
assert_equals "0:" "$rc:$out" "a retired id may stay on the page"

test_start "the_error_page_is_current"
rc=0
out="$(python3 "$GEN" --check 2>&1)" || rc=$?
assert_equals "0:" "$rc:$out" "docs/reference/ERRORS.md matches schemas/cli/errors.json"

print_summary
