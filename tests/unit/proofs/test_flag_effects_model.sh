#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# proofs/Dotfiles/Effects.lean says what each feature flag brings: the files of
# a home, what is installed, and the AI tools that get the theme. Here chezmoi
# lists and renders the real source for Linux and macOS with no flag, each flag
# alone, all but each, and all.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi
WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-effects.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

test_start "a_flag_brings_what_the_model_says"
python3 "$REPO_ROOT/tests/framework/flag_effects.py" "$REPO_ROOT" "$WORK/homes" \
  "$PROOF_VECTORS/effects.tsv" >"$WORK/effects"
assert_equals "0" "$?" "every home could be listed"
proof_differences effects "$WORK/effects"

print_summary
