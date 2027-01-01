#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/DryRuns.lean has each command that offers a dry run. Here the
# real one is run with it and without, each in a home of its own in which the
# real run has something to do. Programs that change a computer are stand-ins.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-dry.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/tree" "$WORK/homes"
(cd "$REPO_ROOT" && tar -cf - bin defaults docs install.sh lib/dot plugins schemas scripts security/registry.pub tools \
  ./*.json ./*.md ./*.toml .chezmoiroot .well-known) | tar -xf - -C "$WORK/tree"

# replay ROWS: what the real commands did with the first five columns.
replay() {
  python3 "$REPO_ROOT/tests/framework/dry_runs.py" "$BASH" "$WORK/tree" "$WORK/homes" "$1" \
    --allow "$REPO_ROOT/tests/fixtures/read-only-allowed.tsv"
}

test_start "a_dry_run_changes_nothing_and_the_real_run_does"
replay "$PROOF_VECTORS/dry-runs.tsv" >"$WORK/actual"
proof_differences dry-runs "$WORK/actual"

# one ROW: its columns, with the real answers in the last four.
one() {
  grep "^$1"$'\t' "$PROOF_VECTORS/dry-runs.tsv" | head -n 1 >"$WORK/one"
  replay "$WORK/one" | cut -f 6-9
}

test_start "a_preview_that_acts_is_noticed"
# shellcheck disable=SC2016 # the command expands it
printf '#!/usr/bin/env bash\necho "no SSH connections opened"\necho x >"$HOME/made"\nssh box true\n' >"$WORK/tree/plugins/fleet/dot-fleet"
assert_equals $'yes\tyes\t+ made, ssh box true\tyes' "$(one "fleet apply")" "a file, and a call to another computer"

test_start "a_real_run_with_nothing_to_do_proves_nothing"
printf '#!/usr/bin/env bash\necho "no SSH connections opened"\n' >"$WORK/tree/plugins/fleet/dot-fleet"
assert_equals $'yes\tyes\t\tno' "$(one "fleet apply")" "and is noticed"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
