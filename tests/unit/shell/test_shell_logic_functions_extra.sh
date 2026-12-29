#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# The shared shell layers as bash and zsh source them. macOS runs this with its
# bash 3.2, which stops at syntax that newer ones accept: `&!` is zsh's, and
# bash 5 takes it for `&` and an empty `!`.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is needed to render the layers"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/shell-layers.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home" "$WORK/bin"
: >"$WORK/chezmoi.toml"
LAYERS="$REPO_ROOT/defaults/dot_config/shell"
SYSTEM_BASH=/bin/bash
[[ -x "$SYSTEM_BASH" ]] || SYSTEM_BASH="$BASH"

test_start "every_layer_parses_in_the_system_s_bash_and_zsh"
for layer in "$LAYERS"/[0-9]*.sh "$LAYERS"/[0-9]*.sh.tmpl; do
  name="$(basename "$layer")"
  if [[ "$layer" == *.tmpl ]]; then
    env -i HOME="$WORK/home" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" \
      --source "$REPO_ROOT/defaults" --persistent-state "$WORK/state" \
      execute-template <"$layer" >"$WORK/$name"
  else
    cp "$layer" "$WORK/$name"
  fi
  assert_equals "" "$("$SYSTEM_BASH" -n "$WORK/$name" 2>&1)" "$name in $("$SYSTEM_BASH" -c 'echo "bash $BASH_VERSION"')"
  ! command -v zsh >/dev/null 2>&1 || assert_equals "" "$(zsh -fn "$WORK/$name" 2>&1)" "$name in zsh"
done

test_start "notify_run_tells_when_the_task_is_done"
cat >"$WORK/bin/pueue" <<'EOF'
#!/bin/sh
[ "$1" = add ] && echo 7
[ "$1" = wait ] && sleep 0.3
exit 0
EOF
chmod +x "${WORK:?}/bin/pueue"
for shell in bash zsh; do
  command -v "$shell" >/dev/null 2>&1 || continue
  out="$(HOME="$WORK/home" PATH="$WORK/bin:$PATH" "$shell" -c \
    "source '$WORK/51-logic-functions-extra.sh.tmpl'; notify-run make; echo prompt" 2>&1)"
  assert_equals "Task 7 submitted: make|prompt|✅ Task 7 finished: make" "$(paste -sd '|' - <<<"$out")" "$shell goes on, and the message follows"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
