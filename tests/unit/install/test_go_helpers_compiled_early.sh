#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install/provision/run_onchange_27-go-tools.sh.tmpl gets dot's compiled helpers ready
# beside the packages, so the last step of a first setup has them at once: 26 s
# of a Mac's setup, with nothing else running. It downloads the release's
# binaries, or compiles into the cache of go or cargo. Stand-ins for both record what
# they build.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/go-helpers.XXXXXX")"
trap 'chmod -R u+w "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/stubs" "$WORK/cz"
dot_fixture_basebin "$WORK/base"
: >"$WORK/cz/chezmoi.toml"
printf '#!/bin/sh\n[ "$1" = build ] || exit 0\necho "$(basename "$PWD"): $* [$GOTOOLCHAIN]" >>"$CALLS"\n[ "$(basename "$PWD")" != "$BROKEN" ]\n' >"$WORK/stubs/go"
printf '#!/bin/sh\necho "$(basename "$PWD"): $* [$DOT_VERSION in $CARGO_TARGET_DIR]" >>"$CALLS"\n' >"$WORK/stubs/cargo"
chmod +x "${WORK:?}/stubs/go" "${WORK:?}/stubs/cargo"
env -i HOME="$WORK/cz" PATH="$PATH" chezmoi --config "$WORK/cz/chezmoi.toml" \
  --source "$REPO_ROOT/defaults" --persistent-state "$WORK/cz/state" \
  execute-template <"$REPO_ROOT/install/provision/run_onchange_27-go-tools.sh.tmpl" >"$WORK/go.sh"

H="$WORK/home"
for name in dot-ui dot-ai-tui dot-mcp dot-policy; do
  mkdir -p "$H/.local/share/$name"
  case "$name" in
    dot-ui | dot-ai-tui) : >"$H/.local/share/$name/Cargo.toml" ;;
    *) : >"$H/.local/share/$name/main.go" ;;
  esac
done
mkdir -p "$H/.local/bin"
# run [VAR=value...]: the rendered script; sets RC, OUT and BUILT.
run() {
  : >"$WORK/calls"
  RC=0
  OUT="$(env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/stubs:$WORK/base" CALLS="$WORK/calls" "$@" bash "$WORK/go.sh" 2>&1 </dev/null)" || RC=$?
  BUILT="$(sed 's/:.*//' "$WORK/calls" | tr '\n' ' ')"
}

test_start "a_first_setup_compiles_every_helper"
run
assert_equals "0" "$RC" "exit 0"
assert_equals "dot-ui dot-ai-tui dot-mcp dot-policy " "$BUILT" "all four"
assert_contains "dot-mcp: build -o /dev/null . [local]" "$(cat "$WORK/calls")" "into the cache only, with the go that is there"
version="$(sed -n 's/^DOT_VERSION="\(.*\)"$/\1/p' "$WORK/go.sh")"
assert_contains "dot-ui: build --quiet --release --locked [$version in $H/.cache/dot/rust/dot-ui]" "$(cat "$WORK/calls")" "and dot-ui as the last step compiles it"

# mise's settings move go's cache, and only its shim applies them: compiled
# with the go behind it, the last step found nothing and took as long again.
test_start "go_is_called_as_the_last_step_calls_it"
mkdir -p "$H/.local/share/mise/shims"
printf '#!/bin/sh\necho "shim $*" >>"$CALLS"\n' >"$H/.local/share/mise/shims/go"
chmod +x "${H:?}/.local/share/mise/shims/go"
run
assert_equals "2" "$(grep -c '^shim build' "$WORK/calls")" "through mise's shim, both times"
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

# A verified archive of the release is in the cache: ready for the version the
# script was rendered with, holding dot-mcp built from this very source.
test_start "release_binaries_are_not_compiled"
source "$REPO_ROOT/lib/dot/install-go-helper.sh"
cache="$H/.cache/dot/go-helpers/$version-$(_dot_helper_platform)"
mkdir -p "$cache"
for tool in sha256sum shasum; do
  ! command -v "$tool" >/dev/null || ln -sf "$(command -v "$tool")" "$WORK/base/$tool"
done
: >"$cache/dot-mcp"
printf '%s  dot-mcp\n' "$(dot_helper_source_digest "$H/.local/share/dot-mcp")" >"$cache/SOURCES"
run
assert_equals "0" "$RC" "exit 0"
assert_equals "dot-ai-tui dot-policy " "$BUILT" "only what the release does not have"
assert_contains "dot-mcp: the signed release binary is ready" "$OUT" "the other is named"
assert_contains "was built from other source" "$OUT" "and why the rest is compiled is said"

test_start "without_go_only_the_rust_helpers_are_compiled"
rm "$H/.local/bin/dot-ui"
mkdir -p "$WORK/cargo-only"
ln -s "$WORK/stubs/cargo" "$WORK/cargo-only/cargo"
run PATH="$WORK/cargo-only:$WORK/base"
assert_equals "0 dot-ui dot-ai-tui " "$RC $BUILT" "by cargo"
assert_contains "dot-policy: nothing here compiles it yet" "$OUT" "the others wait"
assert_contains "Skipping Go tools: go is not installed" "$OUT" "and so do the Go tools"

test_start "no_compiler_and_containers_are_skipped"
run PATH="$WORK/base"
assert_equals "0 " "$RC $BUILT" "no compiler"
run DOTFILES_CONTAINER=1
assert_equals "0 " "$RC $BUILT" "a container"

print_summary
