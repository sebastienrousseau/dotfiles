#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# proofs/Dotfiles/Dispatch.lean says what `dot WORD...` starts. Here the real
# bin/dot, names.sh, help.sh and command table answer the same command lines,
# in a tree whose handlers only print what they were given.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/trace_env.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-dispatch.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
TREE="$WORK/tree"
export HOME="$WORK/home" ZDOTDIR="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" XDG_RUNTIME_DIR="$WORK/run"
export NO_COLOR=1 DOTFILES_NO_TUI=1 DOT_ALLOW_PATH_PLUGINS=1
unset DOT_LOCKED DOT_LOG_DOMAIN

# stub FILE KIND NAME ...: a handler that says how it was started. The words
# before the arguments are those bin/dot does not pass on.
stub() {
  local file="$1"
  shift
  mkdir -p "${file%/*}"
  {
    printf '#!/usr/bin/env bash\nIFS="|"\nset -- '
    printf '%q ' "$@"
    # shellcheck disable=SC2016
    printf '"$@"\nprintf "RAN\\t%%s\\t%%s\\n" "$*" "${DOT_LOCKED:--}"\n'
  } >"$file"
  chmod +x "$file"
}

mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$TREE/bin" "$TREE/lib"
trace_copy "$REPO_ROOT/bin/dot" "$TREE/bin/dot"
trace_copy "$REPO_ROOT/lib/dot" "$TREE/lib/dot"
for plugin in "$REPO_ROOT"/plugins/*/; do
  name="$(basename "$plugin")"
  [[ -f "$plugin/commands.txt" ]] || continue
  stub "$TREE/plugins/$name/dot-$name" entry "$name"
  cp "$plugin/commands.txt" "$TREE/plugins/$name/"
done
for name in meta diagnostics manual; do
  stub "$TREE/scripts/dot/commands/$name.sh" module "$name"
done
for name in user-word ui; do
  stub "$TREE/bin/dot-$name" user "$name"
done

# answer WORDS: the row the real dispatcher gives for `dot WORDS`, with |
# between the words.
answer() {
  local out rc=0 rest="$1"
  local -a argv=()
  while [[ "$rest" == *'|'* ]]; do
    argv+=("${rest%%|*}")
    rest="${rest#*|}"
  done
  argv+=("$rest")
  out="$(bash "$TREE/bin/dot" "${argv[@]}" 2>/dev/null </dev/null)" || rc=$?
  if [[ "$out" == *$'RAN\t'* ]]; then
    printf '%s\t%s\n' "$1" "${out#*$'RAN\t'}"
  elif ((rc == 0)); then
    printf '%s\tshown\t-\n' "$1"
  else
    printf '%s\trefused|%s\t-\n' "$1" "$rc"
  fi
}

test_start "the_dispatcher_starts_what_the_model_says"
bash "$TREE/bin/dot" help >/dev/null 2>&1 # builds the table cache once
lanes=4
for ((lane = 0; lane < lanes; lane++)); do
  awk -F'\t' -v n="$lanes" -v lane="$lane" 'NR % n == lane { print NR "\t" $1 }' \
    "$PROOF_VECTORS/dispatch.tsv" >"$WORK/in.$lane"
  # A state directory each: the lanes would refuse each other the locks.
  while IFS= read -r line; do
    printf '%s\t%s\n' "${line%%$'\t'*}" "$(XDG_STATE_HOME="$WORK/state.$lane" answer "${line#*$'\t'}")"
  done <"$WORK/in.$lane" >"$WORK/out.$lane" &
done
wait
sort -n "$WORK"/out.* | cut -f2- >"$WORK/actual"
proof_differences dispatch "$WORK/actual"

print_summary
