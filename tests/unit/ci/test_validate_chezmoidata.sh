#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/ci/validate-chezmoidata.sh, which has taplo check .chezmoidata.toml
# against its schema: the wrapper with a stand-in, the schema with taplo
# itself where it is installed.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

SCRIPT_FILE="$REPO_ROOT/tools/ci/validate-chezmoidata.sh"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/chezmoidata.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT

test_start "validate_says_that_taplo_is_missing"
mkdir -p "$WORK/bin"
for tool in bash dirname cat; do ln -s "$(command -v "$tool")" "$WORK/bin/$tool"; done
RC=0
OUT="$(PATH="$WORK/bin" "$SCRIPT_FILE" 2>&1)" || RC=$?
assert_equals "127" "$RC" "and fails"
assert_contains "taplo not found" "$OUT" "with how to get it"

test_start "validate_runs_taplo_with_our_config"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >"%s/args"\nexit "${TAPLO_RC:-0}"\n' "$WORK" >"$WORK/bin/taplo"
chmod +x "${WORK:?}/bin/taplo"
RC=0
PATH="$WORK/bin" "$SCRIPT_FILE" >/dev/null 2>&1 || RC=$?
assert_equals "0|check --config config/taplo.toml" "$RC|$(cat "$WORK/args")" "and passes when it does"
RC=0
TAPLO_RC=1 PATH="$WORK/bin" "$SCRIPT_FILE" >/dev/null 2>&1 || RC=$?
assert_equals "1" "$RC" "and fails when it does"

test_start "taplo_configs_agree_on_the_schema"
rule='[(r["include"], r["schema"]["path"]) for r in d["rule"]]'
assert_equals "defaults/.chezmoidata.toml
config/chezmoidata.schema.json" "$(config_query "$REPO_ROOT/config/taplo.toml" "$rule")" "the one CI uses"
assert_equals "$(config_query "$REPO_ROOT/config/taplo.toml" 'd')" "$(config_query "$REPO_ROOT/.taplo.toml" 'd')" "and the one editors find"

# A copy of the repository's data, schema and configuration to break.
cp -R "$REPO_ROOT/config" "$WORK/config"
mkdir -p "$WORK/tools/ci" "$WORK/defaults"
cp "$SCRIPT_FILE" "$WORK/tools/ci/"
# checked SED-SCRIPT: RC and OUT of the check of our data changed that way.
checked() {
  sed "$1" "$REPO_ROOT/defaults/.chezmoidata.toml" >"$WORK/defaults/.chezmoidata.toml"
  RC=0
  OUT="$(HOME="$WORK" "$WORK/tools/ci/validate-chezmoidata.sh" 2>&1)" || RC=$?
}

test_start "schema_refuses_data_that_is_wrong"
if command -v taplo >/dev/null 2>&1; then
  checked ''
  assert_equals "0" "$RC" "our own is right"
  for key in dotfiles_version previous_dotfiles_version profile; do
    checked "/^$key = /d"
    assert_equals "1" "$RC" "no $key"
    assert_contains "\"$key\" is a required property" "$OUT" "for that reason"
  done
  checked 's/^opencode = .*/opencode = "yes"/'
  assert_equals "1" "$RC" "a provider override that is not yes or no"
  assert_contains 'is not of type "boolean"' "$OUT" "for that reason"
else
  assert_equals "dotfiles_version
previous_dotfiles_version
profile" "$(config_query "$REPO_ROOT/config/chezmoidata.schema.json" 'd["required"]')" "taplo not installed; what the schema requires"
fi

print_summary
