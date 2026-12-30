#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/Reads.lean gives each command that only reads its contract:
# it leaves every file as it was, and it succeeds exactly when all that it
# needs is there. Here the real `dot` runs each of them, from a copy of the
# checkout, in a home that has everything, one that has only its needs, and
# one without each of them; and with an option that does not exist.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-reads.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/tree" "$WORK/homes"
(cd "$REPO_ROOT" && tar -cf - bin defaults docs install.sh lib/dot plugins schemas scripts security/registry.pub tools \
  ./*.json ./*.md ./*.toml .chezmoiroot .well-known) | tar -xf - -C "$WORK/tree"

# replay ROWS: what the real commands do with the first three columns.
replay() {
  python3 "$REPO_ROOT/tests/framework/read_status.py" "$BASH" "$WORK/tree" "$WORK/homes" "$1" \
    --allow "$REPO_ROOT/tests/fixtures/read-only-allowed.tsv"
}

test_start "a_read_command_succeeds_only_with_what_it_needs"
replay "$PROOF_VECTORS/reads.tsv" >"$WORK/actual"
proof_differences reads "$WORK/actual"

test_start "a_broken_contract_is_noticed"
grep "^shell alias check.*no aliases" "$PROOF_VECTORS/reads.tsv" >"$WORK/one"
assert_equals "$(cat "$WORK/one")" "$(replay "$WORK/one")" "it fails without the aliases"
# shellcheck disable=SC2016 # the command expands it
printf '#!/usr/bin/env bash\necho x >"$HOME/made"\n' >"$WORK/tree/plugins/shell/dot-shell"
assert_equals $'shell alias check\t\tno aliases\tno\tyes' "$(replay "$WORK/one")" "one that writes and hides a failure"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
