#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install/provision/run_onchange_27-go-tools.sh.tmpl compiles dot's Go helpers
# beside the packages, so the last step of a first setup finds them in go's
# cache: 26 s of a Mac's setup, with nothing else running. A stand-in for go
# records what it builds.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is needed to render the template"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/go-helpers.XXXXXX")"
trap 'chmod -R u+w "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/stubs" "$WORK/cz" "$WORK/cosign"
dot_fixture_basebin "$WORK/base"
: >"$WORK/cz/chezmoi.toml"
printf '#!/bin/sh\necho "$(basename "$PWD"): $* [$GOTOOLCHAIN]" >>"$CALLS"\n[ "$(basename "$PWD")" != "$BROKEN" ]\n' >"$WORK/stubs/go"
printf '#!/bin/sh\n' >"$WORK/cosign/cosign"
chmod +x "${WORK:?}/stubs/go" "${WORK:?}/cosign/cosign"
env -i HOME="$WORK/cz" PATH="$PATH" chezmoi --config "$WORK/cz/chezmoi.toml" \
  --source "$REPO_ROOT/defaults" --persistent-state "$WORK/cz/state" \
  execute-template <"$REPO_ROOT/install/provision/run_onchange_27-go-tools.sh.tmpl" >"$WORK/go.sh"

H="$WORK/home"
for name in dot-ui dot-ai-tui dot-mcp dot-policy; do
  mkdir -p "$H/.local/share/$name"
  : >"$H/.local/share/$name/main.go"
done
mkdir -p "$H/.local/bin"
# run [VAR=value...]: the rendered script; sets RC, OUT and BUILT.
run() {
  : >"$WORK/calls"
  RC=0
  OUT="$(env -i HOME="$H" PATH="$WORK/stubs:$WORK/base" CALLS="$WORK/calls" "$@" bash "$WORK/go.sh" 2>&1 </dev/null)" || RC=$?
  BUILT="$(sed 's/:.*//' "$WORK/calls" | tr '\n' ' ')"
}

test_start "a_first_setup_compiles_every_helper"
run
assert_equals "0" "$RC" "exit 0"
assert_equals "dot-ui dot-ai-tui dot-mcp dot-policy " "$BUILT" "all four"
assert_file_contains "$WORK/calls" "dot-ui: build -o /dev/null . [local]" "into the cache only, with the go that is there"

# mise's settings move go's cache, and only its shim applies them: compiled
# with the go behind it, the last step found nothing and took as long again.
test_start "go_is_called_as_the_last_step_calls_it"
mkdir -p "$H/.local/share/mise/shims"
printf '#!/bin/sh\necho "shim $*" >>"$CALLS"\n' >"$H/.local/share/mise/shims/go"
chmod +x "${H:?}/.local/share/mise/shims/go"
run
assert_equals "4" "$(grep -c '^shim build' "$WORK/calls")" "through mise's shim, all four times"
rm -rf "${H:?}/.local/share/mise"

test_start "a_helper_that_is_there_is_not_compiled"
printf '#!/bin/sh\n' >"$H/.local/bin/dot-ui"
chmod +x "${H:?}/.local/bin/dot-ui"
run
assert_equals "dot-ai-tui dot-mcp dot-policy " "$BUILT" "the other three"

test_start "one_that_fails_stops_nothing"
run BROKEN=dot-mcp
assert_equals "0" "$RC" "exit 0"
assert_equals "dot-ai-tui dot-mcp dot-policy " "$BUILT" "the one after it is compiled"
assert_contains "Could not compile dot-mcp yet" "$OUT" "and it is named"

test_start "with_cosign_they_are_downloaded_instead"
run PATH="$WORK/cosign:$WORK/stubs:$WORK/base"
assert_equals "0 " "$RC $BUILT" "nothing is compiled"

test_start "no_go_and_containers_are_skipped"
run PATH="$WORK/base"
assert_equals "0 " "$RC $BUILT" "no go"
run DOTFILES_CONTAINER=1
assert_equals "0 " "$RC $BUILT" "a container"

print_summary
