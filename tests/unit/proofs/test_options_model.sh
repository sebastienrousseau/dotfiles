#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/Options.lean says what an option brings about. Here the real
# command is run with it and without, each in a home of its own, and the phrase
# has to be there in the first run only. Programs that change a computer are
# stand-ins (tests/framework/dry_runs.py).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-options.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/tree" "$WORK/homes"
(cd "$REPO_ROOT" && tar -cf - bin defaults docs install.sh lib/dot plugins schemas scripts security/registry.pub tools \
  ./*.json ./*.md ./*.toml .chezmoiroot .well-known) | tar -xf - -C "$WORK/tree"

# replay ROWS: what the real commands did with the first five columns.
replay() {
  python3 "$REPO_ROOT/tests/framework/option_effects.py" "$BASH" "$WORK/tree" "$WORK/homes" "$1" \
    --allow "$REPO_ROOT/tests/fixtures/read-only-allowed.tsv"
}

test_start "each_option_brings_about_what_it_says"
replay "$PROOF_VECTORS/options.tsv" >"$WORK/actual"
proof_differences options "$WORK/actual"

test_start "an_option_that_does_nothing_is_noticed"
printf '#!/usr/bin/env bash\necho "Parallel 2"\n' >"$WORK/tree/plugins/fleet/dot-fleet"
grep "^fleet apply"$'\t'".*--jobs 2" "$PROOF_VECTORS/options.tsv" >"$WORK/one"
assert_equals $'yes\tyes' "$(replay "$WORK/one" | cut -f 6-7)" "the phrase is there without it too"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
