#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/Scenes.lean says what a line that somebody types comes to.
# Here each is typed at the real command, in a home that holds what the scene
# says: how it ends, what it says and what it changes have to be as told.
# Programs that change a computer are stand-ins (tests/framework/dry_runs.py).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-scenes.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/tree" "$WORK/homes"
(cd "$REPO_ROOT" && tar -cf - bin defaults docs install.sh lib/dot plugins schemas scripts security/registry.pub tools \
  ./*.json ./*.md ./*.toml .chezmoiroot .well-known) | tar -xf - -C "$WORK/tree"

# replay ROWS: how the real lines end.
replay() {
  python3 "$REPO_ROOT/tests/framework/scenes.py" "$BASH" "$WORK/tree" "$WORK/homes" "$1" \
    --allow "$REPO_ROOT/tests/fixtures/read-only-allowed.tsv"
}

test_start "each_line_ends_as_told"
replay "$PROOF_VECTORS/scenes.tsv" >"$WORK/actual"
proof_differences scenes "$WORK/actual"

test_start "another_end_is_noticed"
printf '#!/usr/bin/env bash\ntouch "$HOME/made"\n' >"$WORK/tree/plugins/fleet/dot-fleet"
grep "^fleet apply"$'\t'"--jobs 0" "$PROOF_VECTORS/scenes.tsv" >"$WORK/one"
assert_equals $'0\tnot said\t+ made' "$(replay "$WORK/one" | cut -f 4-6)" "the status, the words and the change are looked at"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
