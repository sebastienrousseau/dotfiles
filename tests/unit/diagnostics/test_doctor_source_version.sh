#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot doctor says when dot is a newer release than the source that chezmoi
# gives the home its files from: a MacBook had 0.2.581 over files of 0.2.572.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/doctor-versions.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home/.dotfiles/defaults"
echo defaults >"$WORK/home/.dotfiles/.chezmoiroot"
printf '#!/bin/sh\n[ -n "$FAKE_SOURCE" ] && echo "$FAKE_SOURCE"\n' >"$WORK/bin/chezmoi"
chmod +x "${WORK:?}/bin/chezmoi"
OWN="$(bash "$REPO_ROOT/bin/dot" --version)"
OWN="${OWN#dot }"

# versions SOURCE-VERSION [SOURCE]: what the doctor says.
versions() {
  printf 'dotfiles_version = "%s"\n' "$1" >"$WORK/home/.dotfiles/defaults/.chezmoidata.toml"
  env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$WORK/bin:/usr/bin:/bin" TERM=dumb NO_COLOR=1 \
    FAKE_SOURCE="${2-$WORK/home/.dotfiles/defaults}" bash -c '
      set -euo pipefail
      source "$1/lib/dot/sdk.sh"
      source "$1/lib/dot/source-tree.sh"
      source "$1/plugins/doctor/libexec/diagnose/platform.sh"
      pretty_path() { local t="~"; printf "%s" "${1/#$HOME/$t}"; }
      _ok() { echo "ok|$1|$2"; }
      _warn() { echo "warn|$1|$2"; }
      _doctor_source_version' _ "$REPO_ROOT" 2>&1
}

test_start "a_source_that_stayed_behind_is_named"
assert_contains "warn|versions|dot is $OWN, but your files come from 0.2.572 in ~/.dotfiles" "$(versions 0.2.572)" "with both versions and the folder"

test_start "the_same_version_is_well"
assert_equals "ok|versions|dot and its files are both $OWN" "$(versions "$OWN")" "nothing to do"

test_start "no_source_is_no_fault"
assert_equals "" "$(versions 0.2.572 "")" "an image with ready-made files has none"
assert_equals "" "$(versions "")" "nor is a source that names no version"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
