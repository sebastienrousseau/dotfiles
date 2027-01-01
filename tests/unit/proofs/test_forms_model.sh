#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/Forms.lean says what each form of a reading command answers:
# with each option, word and variable. Here the real `dot` is given every one
# of them, from a copy of the checkout, and again without the options.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-forms.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/tree" "$WORK/homes"
(cd "$REPO_ROOT" && tar -cf - bin defaults docs install.sh lib/dot plugins schemas scripts security/registry.pub tools \
  ./*.json ./*.md ./*.toml .chezmoiroot .well-known) | tar -xf - -C "$WORK/tree"

# replay ROWS: what the real commands answer to the first four columns.
replay() {
  python3 "$REPO_ROOT/tests/framework/read_forms.py" "$BASH" "$WORK/tree" "$WORK/homes" "$1" \
    --allow "$REPO_ROOT/tests/fixtures/read-only-allowed.tsv"
}

test_start "each_form_of_a_reading_command_answers_as_proved"
replay "$PROOF_VECTORS/forms.tsv" >"$WORK/actual"
proof_differences forms "$WORK/actual"

# An option that is taken and does nothing, and a file nobody asked for.
test_start "an_option_without_effect_is_noticed"
grep "^shell alias status.*--tiers" "$PROOF_VECTORS/forms.tsv" | head -n 1 >"$WORK/one"
assert_equals "$(cat "$WORK/one")" "$(replay "$WORK/one")" "the real one is as proved"
# shellcheck disable=SC2016 # the command expands it
printf '#!/usr/bin/env bash\necho "Alias Tiers"\necho x >"$HOME/made"\n' >"$WORK/tree/plugins/shell/dot-shell"
assert_equals "$(cut -f 1-4 "$WORK/one")"$'\tyes\ttext\tyes\tno\t+ made' "$(replay "$WORK/one" | cut -f 1-9)" \
  "the same answer without the option, and a file"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
