#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# plugins/secret/libexec/ssh-cert.sh against stub ssh-keygen and step commands:
# issue signs with step-ca when a CA URL is set, else with the local CA key,
# and explains the choice when there is neither; status tells a valid
# certificate from an expired one; revoke tells the CA and deletes the file.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CERT_SCRIPT="$REPO_ROOT/plugins/secret/libexec/ssh-cert.sh"
WORK="$(mktemp -d -t dot-ssh-cert.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
SSH="$WORK/home/.ssh"
CERT="$SSH/id_ed25519-cert.pub"
STUBS="$WORK/stubs"
mkdir -p "$STUBS" "$SSH"

# The stubs log their arguments; ssh-keygen -L describes a certificate that
# is valid as $WORK/valid says, in ssh-keygen's words.
cat >"$STUBS/ssh-keygen" <<EOF
#!/usr/bin/env bash
printf 'ssh-keygen %s\n' "\$*" >>"$WORK/calls"
[[ "\$1" != -L ]] || printf '        Valid: %s\n' "\$(cat "$WORK/valid")"
EOF
cat >"$STUBS/step" <<EOF
#!/usr/bin/env bash
printf 'step %s\n' "\$*" >>"$WORK/calls"
[[ "\$2" != revoke ]] || exit 1
EOF
printf '#!/bin/sh\necho testhost\n' >"$STUBS/hostname"
chmod +x "$STUBS/ssh-keygen" "$STUBS/step" "$STUBS/hostname"
echo "from 2001-01-01T00:00:00 to 2099-01-01T00:00:00" >"$WORK/valid"

# cert [VAR=value...] -- ARGS...: run the script; sets OUT, RC and CALLS.
cert() {
  local -a vars=()
  while [[ "$1" != -- ]]; do
    vars+=("$1")
    shift
  done
  shift
  : >"$WORK/calls"
  RC=0
  OUT="$(env -i PATH="$STUBS:/usr/bin:/bin" HOME="$WORK/home" USER=alice NO_COLOR=1 \
    BASH_ENV="${BASH_ENV:-}" PS4="$PS4" COV_ROOT="${COV_ROOT:-}" COV_TRACE_FILE="${COV_TRACE_FILE:-}" \
    ${vars[@]+"${vars[@]}"} bash "$CERT_SCRIPT" "$@" 2>&1 </dev/null)" || RC=$?
  CALLS="$(cat "$WORK/calls")"
}

test_start "issue_needs_an_ssh_key"
cert -- issue
assert_equals "1" "$RC" "exits 1"
assert_contains "SSH key not found at $SSH/id_ed25519" "$OUT" "says where it looked"
assert_empty "$CALLS" "and signs nothing"
: >"$SSH/id_ed25519"

test_start "issue_without_a_ca_explains_the_options"
cert -- issue
assert_equals "1" "$RC" "exits 1"
assert_contains "No step-ca configured and no local CA key found" "$OUT" "says what is missing"
assert_contains "export SSH_CERT_CA_URL=" "$OUT" "how to use step-ca"
assert_contains "ssh-keygen -t ed25519 -f ~/.ssh/ca_key" "$OUT" "and how to use a local CA"
assert_empty "$CALLS" "nothing is signed"

test_start "issue_signs_with_the_local_ca_key"
: >"$SSH/ca_key"
cert -- issue
assert_equals "0" "$RC" "exits 0"
assert_contains "ssh-keygen -s $SSH/ca_key -I alice@testhost-" "$CALLS" "the CA key signs, the identity names user and host"
assert_contains " -n alice -V -16h:+16h $SSH/id_ed25519.pub" "$CALLS" "for the default principal and 16 hours"
assert_contains "Expires automatically after 16h" "$OUT" "and says when it ends"

test_start "issue_options_and_environment"
cert -- issue --ttl 2h --principal deploy
assert_contains " -n deploy -V -2h:+2h " "$CALLS" "--ttl and --principal are used"
cert SSH_CERT_TTL=30m SSH_CERT_PRINCIPAL=ci -- issue
assert_contains " -n ci -V -30m:+30m " "$CALLS" "as are SSH_CERT_TTL and SSH_CERT_PRINCIPAL"

test_start "issue_rejects_an_unknown_option"
cert -- issue --forever
assert_equals "1" "$RC" "exits 1"
assert_contains "Unknown option: --forever" "$OUT" "names it"
assert_empty "$CALLS" "and signs nothing"

test_start "issue_prefers_step_ca_when_a_url_is_set"
cert SSH_CERT_CA_URL=https://ca.invalid -- issue --ttl 1h
assert_equals "0" "$RC" "exits 0"
assert_equals "step ssh certificate alice $SSH/id_ed25519 --sign --not-after 1h --ca-url https://ca.invalid --force
step ssh inspect $CERT" "$CALLS" "step-ca signs; the local CA key is not used"
cert SSH_CERT_CA_URL=https://ca.invalid SSH_CERT_CA_PROVISIONER=admin -- issue
assert_contains "--force --provisioner admin" "$CALLS" "the provisioner is passed on"

test_start "commands_without_a_certificate"
cert -- status
assert_equals "0" "$RC" "status exits 0"
assert_contains "No SSH certificate found at $CERT" "$OUT" "status says so"
cert -- revoke
assert_equals "0" "$RC" "revoke exits 0"
assert_contains "No certificate to revoke" "$OUT" "revoke says so"
: >"$CERT"

test_start "status_of_a_valid_certificate"
cert -- status
assert_equals "0" "$RC" "exits 0"
assert_contains "ssh-keygen -L -f $CERT" "$CALLS" "reads the certificate"
assert_true '[[ "$OUT" =~ valid\ for\ ~[1-9][0-9]*h ]]' "says how long is left"

test_start "status_of_an_expired_certificate"
for valid in "from 2001-01-01T00:00:00 to 2002-01-01T00:00:00" "before 2002-01-01T00:00:00"; do
  echo "$valid" >"$WORK/valid"
  cert -- status
  assert_equals "1" "$RC" "valid $valid exits 1"
  assert_contains "Certificate has EXPIRED" "$OUT" "says so"
done

# The end was taken for a date and read as 1970: "valid for ~-499575h".
test_start "status_of_a_certificate_without_an_end"
for valid in forever "after 2001-01-01T00:00:00"; do
  echo "$valid" >"$WORK/valid"
  cert -- status
  assert_equals "0" "$RC" "valid $valid exits 0"
  assert_contains "Certificate has no expiry date" "$OUT" "says so"
  assert_not_contains "valid for" "$OUT" "and counts no hours"
done

test_start "status_of_a_date_it_cannot_read"
echo "from 2001-01-01T00:00:00 to 20XX" >"$WORK/valid"
cert -- status
assert_equals "1" "$RC" "is not taken for valid"
assert_contains "Cannot read the expiry date: 20XX" "$OUT" "and is shown"

test_start "revoke_deletes_the_certificate"
cert -- revoke
assert_equals "0" "$RC" "exits 0"
assert_file_not_exists "$CERT" "the file is gone"
assert_empty "$CALLS" "no CA is asked without a CA URL"
assert_file_exists "$SSH/id_ed25519" "the key stays"

test_start "revoke_tells_the_ca"
: >"$CERT"
cert SSH_CERT_CA_URL=https://ca.invalid -- revoke
assert_equals "step ssh revoke $CERT --ca-url https://ca.invalid" "$CALLS" "step-ca is told"
assert_equals "1" "$RC" "a CA that fails is a failure"
assert_contains "The CA did not revoke it: it is valid until it expires" "$OUT" "and is said"
assert_file_not_exists "$CERT" "the file is gone all the same"

# Both went on without a word: the local key signed, and nobody told the CA.
test_start "a_named_ca_that_cannot_be_asked"
rm -f "${STUBS:?}/step"
cert SSH_CERT_CA_URL=https://ca.invalid -- issue
assert_equals "1" "$RC" "issue fails without step"
assert_contains "step is not installed: nothing was signed" "$OUT" "and says why"
assert_empty "$CALLS" "the local key does not sign instead"
: >"$CERT"
cert SSH_CERT_CA_URL=https://ca.invalid -- revoke
assert_equals "1" "$RC" "revoke fails too"
assert_contains "The CA did not revoke it" "$OUT" "and says that it stays valid"
assert_file_not_exists "$CERT" "the file here is gone"

test_start "usage"
cert --
assert_equals "0" "$RC" "exits 0"
assert_contains "Usage: dot secret cert new|list|remove" "$OUT" "prints the usage"

print_summary
