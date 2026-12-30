#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A closed sandbox for tests that run `dot` commands end to end: a temporary
# HOME with every XDG directory in it, and a PATH of two folders, so a system
# tool the test did not write is missing whatever this machine has.
#
#   source .../cli_sandbox.sh      sets WORK, SANDBOX_HOME and STUBS
#   sandbox_stub NAME <<'EOF'      write the stub NAME (a sh script body)
#   sandbox_unstub NAME...         they are missing again
#   sandbox_dot ARGS...            run bin/dot; sets RC, OUT (stdout), ERR
#   sandbox_valid SCHEMA           "valid" when OUT fits schemas/cli/SCHEMA
#
# The bash that runs the test runs dot too, so running a test with bash 3.2
# tests the commands under 3.2. SANDBOX_ENV (an array) adds NAME=VALUE words.

: "${REPO_ROOT:?source cli_sandbox.sh with REPO_ROOT set}"

# cd: macOS's TMPDIR ends in a slash and lies below a link, and a program that
# asks where it is answers with one slash and the real folder.
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-sandbox.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
SANDBOX_HOME="$WORK/home" STUBS="$WORK/stubs"
SANDBOX_ENV=()
# The coverage runner's tracing, when it is on: env -i would drop it.
COV_ENV=()
for _name in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!_name:-}" ]] || COV_ENV+=("$_name=${!_name}")
done
unset _name
mkdir -p "$SANDBOX_HOME" "$STUBS" "$WORK/base" "$WORK/runtime"

# What the scripts themselves are written with; everything else is a stub.
for _tool in awk basename cat chmod cksum cmp cp cut date diff dirname env find grep gzip head id jq ln ls \
  mkdir mktemp mv paste perl ps python3 readlink realpath rm rmdir sed sh sha256sum shasum sleep sort stat tail tar \
  touch tr uname uniq wc xargs; do
  _path="$(type -P "$_tool" 2>/dev/null)" || continue
  ln -s "$_path" "$WORK/base/$_tool"
done
ln -s "$BASH" "$WORK/base/bash"
unset _tool _path

sandbox_stub() {
  { printf '#!/bin/sh\n' && cat; } >"$STUBS/$1"
  chmod +x "${STUBS:?}/$1"
}

sandbox_unstub() {
  local name
  for name in "$@"; do rm -f "${STUBS:?}/$name"; done
}

# shellcheck disable=SC2034 # RC, OUT and ERR are the test's
sandbox_dot() {
  RC=0
  OUT="$(env -i HOME="$SANDBOX_HOME" ZDOTDIR="$SANDBOX_HOME" XDG_CONFIG_HOME="$SANDBOX_HOME/.config" \
    XDG_DATA_HOME="$SANDBOX_HOME/.local/share" XDG_STATE_HOME="$SANDBOX_HOME/.local/state" \
    XDG_CACHE_HOME="$SANDBOX_HOME/.cache" XDG_RUNTIME_DIR="$WORK/runtime" WORK="$WORK" \
    PATH="$STUBS:$WORK/base" NO_COLOR=1 TERM=dumb TMPDIR="$WORK" USER=tester \
    ${COV_ENV[@]+"${COV_ENV[@]}"} ${SANDBOX_ENV[@]+"${SANDBOX_ENV[@]}"} \
    "$BASH" "$REPO_ROOT/bin/dot" "$@" 2>"$WORK/err" </dev/null)" || RC=$?
  ERR="$(cat "$WORK/err")"
}

# sandbox_valid SCHEMA: without jsonschema in python3, OUT must still be one
# JSON object that names the schema.
sandbox_valid() {
  printf '%s' "$OUT" | python3 -c '
import json, sys
schema, doc = json.load(open(sys.argv[1])), json.load(sys.stdin)
try:
    from jsonschema import Draft202012Validator
    errors = [e.message for e in Draft202012Validator(schema).iter_errors(doc)]
except ImportError:
    want = schema["properties"]["schema"]["const"]
    errors = [] if doc.get("schema") == want else ["not " + want]
print("; ".join(errors) or "valid")' "$REPO_ROOT/schemas/cli/$1" 2>&1
}
