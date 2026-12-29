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
sandbox_dot secret status
assert_contains "✗    Provider" "$OUT$ERR" "a cross in the text"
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
sandbox_dot secret status
assert_contains "✓    Provider" "$OUT" "a tick in the text"

test_start "the_provider_dot_picks_by_itself"
SANDBOX_ENV=(_DOT_PLATFORM_ID=linux DOTFILES_SECRETS_PROVIDER=auto PASSWORD_STORE_DIR="$STORE" DOT_SECRETS_HOME="$SECRETS")
sandbox_dot secret status --json
assert_equals "0 pass" "$RC $(field .provider)" "pass, when it is there"

test_start "a_provider_that_needs_age"
SANDBOX_ENV=(_DOT_PLATFORM_ID=linux DOTFILES_SECRETS_PROVIDER=plain-enc DOT_SECRETS_HOME="$SECRETS" DOT_SECRETS_AGE_KEY="$WORK/identity")
sandbox_dot secret status --json
assert_equals "false age is not installed" "$(field '"\(.ready) \(.detail)"')" "the program first"
sandbox_stub age </dev/null
sandbox_dot secret status --json
assert_equals "age is not installed" "$(field .detail)" "both of its programs"
sandbox_stub age-keygen </dev/null
sandbox_dot secret status --json
assert_equals "false no age key: dot secret init" "$(field '"\(.ready) \(.detail)"')" "then the key"
echo "not a key" >"$WORK/identity"
sandbox_dot secret status --json
assert_equals "0 true" "$RC $(field .ready)" "with both it is ready"

test_start "the_keychain"
SANDBOX_ENV=(_DOT_PLATFORM_ID=macos DOTFILES_SECRETS_PROVIDER=macos-keychain DOT_SECRETS_HOME="$SECRETS")
sandbox_dot secret status --json
assert_equals "false needs macOS's security command" "$(field '"\(.ready) \(.detail)"')" "is macOS's"
sandbox_stub security </dev/null
sandbox_dot secret status --json
assert_equals "true the login keychain" "$(field '"\(.ready) \(.detail)"')" "and always there on it"
SANDBOX_ENV=(_DOT_PLATFORM_ID=linux DOTFILES_SECRETS_PROVIDER=pass PASSWORD_STORE_DIR="$STORE" DOT_SECRETS_HOME="$SECRETS")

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

test_start "the_table_says_what_is_missing"
cp "$SANDBOX_HOME/.ssh/id_ed25519" "$SANDBOX_HOME/.ssh/alone"
sandbox_dot secret key list
row() { grep -a "^ *$1 " <<<"$OUT" | sed 's/  */ /g; s/^ //; s/ $//'; }
assert_equals "id_ed25519 ssh-ed25519 SHA256:print-of-id_ed25519.pub" "$(row id_ed25519)" "a whole pair has no note"
assert_equals "alone - unknown no public half" "$(row alone)" "one without a public half"
rm "$SANDBOX_HOME/.ssh/alone"

test_start "a_public_half_that_is_none"
echo "<html>x AAAA" >"$SANDBOX_HOME/.ssh/page.pub"
sandbox_dot secret key list --json
assert_equals "null" "$(field '.keys[] | select(.name == "page") | .type')" "has no type"
rm "$SANDBOX_HOME/.ssh/page.pub"

test_start "the_key_git_signs_with"
sandbox_stub git <<'EOF'
case "$*" in
  *gpg.format) cat "$WORK/format" ;;
  *user.signingkey) echo "$HOME/.ssh/id_ed25519.pub" ;;
esac
EOF
signs() { echo "$1" >"$WORK/format" && sandbox_dot secret key list --json && field '[.keys[] | select(.signs_commits) | .name] | join(" ")'; }
assert_equals "id_ed25519" "$(signs ssh)" "is marked"
assert_equals "" "$(signs openpgp)" "and none is when git signs with GPG"
sandbox_unstub git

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
sandbox_dot secret status
assert_contains "one (dot secret cert list)" "$OUT" "and in words"
rm "$SANDBOX_HOME/.ssh/id_ed25519-cert.pub"
sandbox_dot secret status
assert_not_contains "one (dot secret cert list)" "$OUT" "none when it is gone"

test_start "refusals"
sandbox_dot secret status --frob
assert_equals "64" "$RC" "an option it does not have"
sandbox_dot secret key list extra
assert_equals "64" "$RC" "an argument it does not take"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
