#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2034 # SANDBOX_ENV is cli_sandbox.sh's
# `dot secret status` and `dot secret key list`
# (plugins/secret/libexec/secret/inventory.sh): what is there, what is
# missing, and that no value or key material is ever printed.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

STORE="$WORK/store"
SECRETS="$WORK/secrets"
SANDBOX_ENV=(_DOT_PLATFORM_ID=linux DOTFILES_SECRETS_PROVIDER=pass PASSWORD_STORE_DIR="$STORE" DOT_SECRETS_HOME="$SECRETS")
field() { jq -r "$1" <<<"$OUT"; }

test_start "a_provider_that_is_missing"
sandbox_dot secret status --json
assert_equals "1" "$RC" "a provider that cannot be used is exit 1"
assert_equals "valid" "$(sandbox_valid secret-status.v1.schema.json)" "valid"
assert_equals "pass environment false 0" "$(field '"\(.provider) \(.chosen_by) \(.ready) \(.secrets)"')" "pass, not usable"
assert_equals "pass is not installed" "$(field .detail)" "and why"
if [[ -e "$SECRETS" ]]; then created=yes; else created=no; fi
assert_equals "no" "$created" "asking creates nothing"

test_start "a_provider_that_works"
sandbox_stub pass <<'EOF'
echo "pass was run" >&2
exit 1
EOF
sandbox_dot secret status --json
assert_contains "no password store" "$(field .detail)" "pass without a store"
mkdir -p "$STORE"
echo someone >"$STORE/.gpg-id"
sandbox_dot secret status --json
assert_equals "0" "$RC" "a usable provider is exit 0"
assert_equals "true" "$(field .ready)" "ready"
assert_equals "" "$ERR" "without asking pass for anything"

test_start "keys"
sandbox_dot secret key list --json
assert_equals "0" "$RC" "no key is no failure"
assert_equals "valid" "$(sandbox_valid secret-keys.v1.schema.json)" "valid"
assert_equals "0 absent" "$(field '"\(.keys | length) \(.age_key)"')" "none"
mkdir -p "$SANDBOX_HOME/.ssh"
printf -- '-----BEGIN %s-----\nMATERIAL-NOT-TO-PRINT\n' "OPENSSH PRIVATE KEY" >"$SANDBOX_HOME/.ssh/id_ed25519"
echo "ssh-ed25519 AAAAPUBLIC me@host" >"$SANDBOX_HOME/.ssh/id_ed25519.pub"
echo "ssh-ed25519 AAAAOTHER me@host" >"$SANDBOX_HOME/.ssh/elsewhere.pub"
echo "ssh-ed25519-cert-v01@openssh.com AAAACERT me" >"$SANDBOX_HOME/.ssh/id_ed25519-cert.pub"
echo "Host *" >"$SANDBOX_HOME/.ssh/config"
sandbox_stub ssh-keygen <<'EOF'
echo "256 SHA256:print-of-${2##*/} me@host (ED25519)"
EOF
sandbox_dot secret key list --json
assert_equals "valid" "$(sandbox_valid secret-keys.v1.schema.json)" "valid"
assert_equals "elsewhere:false:SHA256:print-of-elsewhere.pub id_ed25519:true:SHA256:print-of-id_ed25519.pub" \
  "$(field '[.keys[] | "\(.name):\(.private_half):\(.fingerprint)"] | join(" ")')" "each key, not the certificate or the config"
assert_equals "0" "$(grep -c 'MATERIAL\|AAAA' <<<"$OUT$ERR")" "no key material"
sandbox_dot secret key list
assert_contains "private half not here" "$OUT" "the table says which half is missing"
assert_equals "0" "$(grep -c 'MATERIAL\|AAAA' <<<"$OUT$ERR")" "no key material in the table"

test_start "ssh_keygen_that_cannot_answer"
sandbox_stub ssh-keygen <<'EOF'
exit 1
EOF
sandbox_dot secret key list --json
assert_equals "null" "$(field '.keys[1].fingerprint')" "an unknown fingerprint is null"
assert_equals "valid" "$(sandbox_valid secret-keys.v1.schema.json)" "valid"

test_start "status_counts_them"
sandbox_dot secret status --json
assert_equals "2 true" "$(field '"\(.ssh_keys) \(.ssh_certificate)"')" "two keys and a certificate"

test_start "refusals"
sandbox_dot secret status --frob
assert_equals "64" "$RC" "an option it does not have"
sandbox_dot secret key list extra
assert_equals "64" "$RC" "an argument it does not take"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
