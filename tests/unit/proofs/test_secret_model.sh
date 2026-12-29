#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# proofs/Dotfiles/Secret.lean says what `dot secret set` leaves behind. Here
# the real dot_secrets_set stores each row's value with stand-ins for age and
# pass that fail where the row says so. Made-up values only.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-secret.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
BOX="${WORK:?}/box" BASE="${WORK:?}/base" ALL="${WORK:?}/all"
export WORK FAULT=""
mkdir -p "${BASE:?}" "${ALL:?}"
for tool in cat chmod head mkdir mktemp mv rm sh touch; do
  ln -s "$(type -P "$tool")" "${BASE:?}/$tool"
done

# stub NAME: the stand-in NAME, from stdin.
stub() {
  { printf '#!/bin/sh\necho "$0 $*" >>"$WORK/args"\n' && cat; } >"${ALL:?}/$1"
  chmod +x "${ALL:?}/$1"
}
# Half of the value is written before age fails, as on a full disk.
stub age <<'EOF'
while [ $# -gt 0 ]; do [ "$1" != -o ] || out="$2"; shift; done
[ "$FAULT" != wrote ] || { cat >/dev/null; printf ha >"$out"; exit 1; }
cat >"$out"
EOF
stub age-keygen <<'EOF'
[ "$FAULT" != recipient ] || exit 1
echo age1made-up
EOF
stub pass <<'EOF'
[ "$FAULT" != wrote ] || { cat >/dev/null; exit 1; }
cat >"$WORK/box/pass/${4#dotfiles/}"
EOF
# The disk is gone between looking at the list and adding to it. File modes
# would not do: the code sets them, and root ignores them.
real_grep="$(type -P grep)"
stub grep <<EOF
$real_grep "\$@" && exit 0
[ "\$FAULT" = list ] && mv "\$WORK/box/index.txt" "\$WORK/box/listed" && mkdir "\$WORK/box/index.txt"
exit 1
EOF

# file_of STORE NAME: where NAME's value is.
file_of() {
  case "$1" in pass) printf '%s' "$BOX/pass/$2" ;; *) printf '%s' "$BOX/store/$2.age" ;; esac
}

# held STORE NAME: "=" and the value on one line, or "none".
held() {
  local file value newline='\n'
  file="$(file_of "$1" "$2")"
  [[ -n "$2" && -f "$file" ]] || { printf none && return; }
  value="$(cat "$file" && printf x)" && value="${value%x}"
  [[ "$1" != pass ]] || value="${value%$'\n'}"
  value=${value//\\/\\\\}
  value=${value//$'\n'/"$newline"}
  printf '=%s' "$value"
}

# prepare STORE FAULT NAME WAS-THERE: the box before, and BIN with what is
# installed.
prepare() {
  rm -rf "${BOX:?}" "${WORK:?}/bin" "${WORK:?}/identity"
  mkdir -p "$BOX/store" "$BOX/pass" "${WORK:?}/bin"
  cp "${ALL:?}"/* "${WORK:?}/bin/"
  [[ "$2" == identity ]] || echo made-up >"$WORK/identity"
  [[ "$2" != program ]] || rm -f "${WORK:?}/bin/age" "${WORK:?}/bin/pass"
  [[ "$2" != keygen ]] || rm -f "${WORK:?}/bin/age-keygen"
  echo OTHER >"$BOX/index.txt"
  put_value "$1" OTHER kept
  [[ "$4" == no ]] || { echo "$3" >>"$BOX/index.txt" && put_value "$1" "$3" old; }
}
put_value() {
  if [[ "$1" == pass ]]; then printf '%s\n' "$3" >"$(file_of "$1" "$2")"; else printf '%s' "$3" >"$(file_of "$1" "$2")"; fi
}

# store STORE FAULT NAME VALUE: the real function, called as the command does.
store() {
  env -i HOME="$WORK/home" PATH="$WORK/bin:$BASE" WORK="$WORK" TMPDIR="$WORK" FAULT="$2" \
    DOTFILES_SECRETS_PROVIDER="$1" DOT_SECRETS_HOME="$BOX" DOT_SECRETS_AGE_KEY="$WORK/identity" \
    "${BASH:-bash}" -c 'source "$1"; dot_secrets_set "$2" "$3" || exit 1' _ \
    "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh" "$3" "$4" >/dev/null 2>&1
}

row() {
  local value rc=0 list="$BOX/index.txt" times
  printf -v value '%b' "$4"
  prepare "$1" "$2" "$3" "$5"
  store "$1" "$2" "$3" "$value" || rc=$?
  [[ ! -d "$list" ]] || list="$BOX/listed"
  times="$("$real_grep" -cxF -e "$3" "$list")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$rc" \
    "$(held "$1" "$3")" "$times" "$(held "$1" OTHER)"
  # Beside the values there is nothing: no half file, no plain copy.
  find "$BOX/store" "$BOX/pass" "$WORK" -maxdepth 1 -type f \( -name '.*' -o -name 'tmp.*' \) >>"$WORK/left"
}

test_start "storing_a_secret_goes_as_in_the_model"
: >"$WORK/left"
proof_replay secret-set row
assert_equals "" "$(cat "$WORK/left")" "no half file is left beside the values"

test_start "a_value_is_never_an_argument"
for provider in plain-enc pass; do
  : >"$WORK/args"
  prepare "$provider" "" DEMO no
  store "$provider" "" DEMO made-up-value-7
  assert_contains "made-up-value-7" "$(held "$provider" DEMO)" "$provider has the value"
  assert_not_contains "made-up-value-7" "$(cat "$WORK/args")" "no program was given it on its command line"
done

print_summary
