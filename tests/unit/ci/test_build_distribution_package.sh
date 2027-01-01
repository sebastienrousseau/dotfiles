#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/ci/build-distribution-package.sh, as far as it goes without the
# distribution: install-routes.yml runs the rest in Alpine, CachyOS and Nix.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/distribution-package.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/tmp"
ARCHIVE="$WORK/dot-1.2.3.tar.gz"
printf 'an archive\n' >"$ARCHIVE"
# The first program of each route is a stand-in that refuses.
printf '#!/bin/sh\necho "${0##*/} $*" >>"%s/calls"\ncat "%s"/tmp/*/package.nix >"%s/recipe" 2>/dev/null\nexit 9\n' "$WORK" "$WORK" "$WORK" >"$WORK/bin/apk"
cp "$WORK/bin/apk" "$WORK/bin/nix-store"
chmod +x "${WORK:?}/bin/apk" "${WORK:?}/bin/nix-store"
build() {
  : >"$WORK/calls"
  RC=0
  OUT="$(PATH="$WORK/bin:$PATH" TMPDIR="$WORK/tmp" bash "$REPO_ROOT/tools/ci/build-distribution-package.sh" "$@" 2>&1)" || RC=$?
}

test_start "it_takes_a_distribution_and_an_archive"
for words in "" "alpine" "alpine $WORK/none.tar.gz" "gentoo $ARCHIVE"; do
  # shellcheck disable=SC2086
  build $words
  assert_equals "2|" "$RC|$(cat "$WORK/calls")" "'$words' builds nothing"
  assert_contains "usage: build-distribution-package.sh <alpine|cachyos|nixpkgs> <dot-X.Y.Z.tar.gz>" "$OUT" "and says what it takes"
done

test_start "a_step_that_fails_ends_it"
build alpine "$ARCHIVE"
assert_equals "9|apk add --quiet alpine-sdk atools graphviz python3" "$RC|$(cat "$WORK/calls")" "nothing after it is tried"
assert_not_contains ": OK" "$OUT" "and it is not called good"
assert_equals "" "$(ls "$WORK/tmp")" "its folder is gone"

test_start "nix_gets_the_recipe_for_this_archive"
build nixpkgs "$ARCHIVE"
assert_equals "9|nix-store --add-fixed sha256 $ARCHIVE" "$RC|$(cat "$WORK/calls")" "and the archive by its hash"
assert_contains 'version = "1.2.3"' "$(cat "$WORK/recipe")" "the version in the recipe is the archive's"

print_summary
