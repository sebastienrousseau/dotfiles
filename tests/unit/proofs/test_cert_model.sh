#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# proofs/Dotfiles/Cert.lean says who signs an SSH certificate and when its
# removal is a success. Here the real `issue` and `revoke` run in each state,
# with stand-ins for step and ssh-keygen. No real key or certificate is used.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-cert.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
SSH="${WORK:?}/home/.ssh" BIN="${WORK:?}/bin"
mkdir -p "${BIN:?}" "${SSH:?}"
for tool in cat date dirname env id mkdir rm sed tr uname; do
  ln -s "$(type -P "$tool")" "${BIN:?}/$tool"
done
printf '#!/bin/sh\necho made-up-host\n' >"${BIN:?}/hostname"
cat >"${BIN:?}/ssh-keygen" <<'EOF'
#!/bin/sh
[ "$1" != -s ] || { echo local >>"$WORK/signed"; exit "$FAILS"; }
EOF
cat >"${WORK:?}/step" <<'EOF'
#!/bin/sh
case "$2" in
  certificate) echo step >>"$WORK/signed"; exit "$FAILS" ;;
  revoke) echo yes >>"$WORK/asked"; exit "$FAILS" ;;
esac
EOF
chmod +x "${BIN:?}/hostname" "${BIN:?}/ssh-keygen" "${WORK:?}/step"

# run STATE issue|revoke: the real script in that state; prints yes on success.
run() {
  local state=" $1 " url="" fails=1
  rm -f "${SSH:?}"/* "${BIN:?}/step" "${WORK:?}/signed" "${WORK:?}/asked"
  [[ "$state" != *" step "* ]] || cp "$WORK/step" "$BIN/step"
  [[ "$state" != *" url "* ]] || url=https://ca.invalid
  [[ "$state" != *" works "* ]] || fails=0
  [[ "$state" != *" ca-key "* ]] || echo made-up >"$SSH/ca_key"
  [[ "$state" != *" key "* ]] || echo made-up >"$SSH/id_ed25519"
  [[ "$state" != *" cert "* ]] || echo made-up >"$SSH/id_ed25519-cert.pub"
  if env -i HOME="$WORK/home" PATH="$BIN" WORK="$WORK" FAILS="$fails" USER=tester NO_COLOR=1 \
    SSH_CERT_CA_URL="$url" "${BASH:-bash}" "$REPO_ROOT/plugins/secret/libexec/ssh-cert.sh" "$2" >/dev/null 2>&1; then
    printf yes
  else
    printf no
  fi
}
said() { if [[ -s "$1" ]]; then cat "$1"; else echo "$2"; fi; }

row() {
  local new signed gone asked
  new="$(run "$1" issue)"
  signed="$(said "$WORK/signed" none)"
  gone="$(run "$1" revoke)"
  asked="$(said "$WORK/asked" no)"
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$new" "$signed" "$gone" "$asked"
  # Whatever the CA said, the file here is gone and the key is not.
  [[ ! -e "$SSH/id_ed25519-cert.pub" ]] || echo "$1: the certificate is still here" >>"$WORK/wrong"
  [[ " $1 " != *" key "* || -e "$SSH/id_ed25519" ]] || echo "$1: the key is gone" >>"$WORK/wrong"
}

test_start "certificates_are_signed_and_removed_as_in_the_model"
: >"$WORK/wrong"
proof_replay cert row
assert_equals "" "$(cat "$WORK/wrong")" "remove deletes the certificate and never the key"

print_summary
