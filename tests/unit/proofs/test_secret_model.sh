#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# proofs/Dotfiles/Secret.lean says what `dot secret set` leaves behind. Here
# the real dot_secrets_set stores each row's value with stand-ins for age, pass
# and the macOS keychain that fail where the row says so. Made-up values only.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-secret.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
BOX="${WORK:?}/box" BASE="${WORK:?}/base" ALL="${WORK:?}/all"
export WORK FAULT=""
# People have a UTF-8 locale, where a character is not always one byte.
UTF8="$(locale -a 2>/dev/null | grep -iE '^(C|en_US)\.utf-?8$' | head -n 1)"
mkdir -p "${BASE:?}" "${ALL:?}"
for tool in cat chmod date head mkdir mktemp mv python3 rm sed sh sleep touch; do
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

stub security <<EOF
exec python3 "$REPO_ROOT/tests/framework/fake_keychain.py" "\$@"
EOF

# file_of STORE NAME: where NAME's value is.
file_of() {
  case "$1" in
    pass) printf '%s' "$BOX/pass/$2" ;;
    macos-keychain) printf '%s' "$BOX/keychain/dotfiles.secret.$2" ;;
    *) printf '%s' "$BOX/store/$2.age" ;;
  esac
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
  mkdir -p "$BOX/store" "$BOX/pass" "$BOX/keychain/.dates" "${WORK:?}/bin"
  cp "${ALL:?}"/* "${WORK:?}/bin/"
  [[ "$2" == identity ]] || echo made-up >"$WORK/identity"
  [[ "$2" != program ]] || rm -f "${WORK:?}/bin/age" "${WORK:?}/bin/pass"
  [[ "$2" != keygen ]] || rm -f "${WORK:?}/bin/age-keygen"
  echo OTHER >"$BOX/index.txt"
  put_value "$1" OTHER kept
  [[ "$4" == no ]] || { echo "$3" >>"$BOX/index.txt" && put_value "$1" "$3" old; }
}
put_value() {
  # An item of long ago, so that the code need not wait for the next second.
  [[ "$1" != macos-keychain ]] || printf 20200101000000Z >"$BOX/keychain/.dates/dotfiles.secret.$2"
  if [[ "$1" == pass ]]; then printf '%s\n' "$3" >"$(file_of "$1" "$2")"; else printf '%s' "$3" >"$(file_of "$1" "$2")"; fi
}

# store STORE FAULT NAME VALUE: the real function, called as the command does.
store() {
  env -i HOME="$WORK/home" PATH="$WORK/bin:$BASE" WORK="$WORK" TMPDIR="$WORK" FAULT="$2" \
    FAKE_KEYCHAIN="$BOX/keychain" REACTION="$2" USER=tester LC_ALL="${UTF8:-C}" \
    DOTFILES_SECRETS_PROVIDER="$1" DOT_SECRETS_HOME="$BOX" DOT_SECRETS_AGE_KEY="$WORK/identity" \
    "${BASH:-bash}" -c 'source "$1"; dot_secrets_set "$2" "$3" || exit 1' _ \
    "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh" "$3" "$4" >"$WORK/said" 2>&1
}

row() {
  local value rc=0 list="$BOX/index.txt" times
  printf -v value '%b' "$4"
  [[ "$2" != long ]] || value="$(printf '%05000d' 7)"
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
for provider in plain-enc pass macos-keychain; do
  : >"$WORK/args"
  prepare "$provider" "" DEMO no
  store "$provider" "" DEMO made-up-value-7
  assert_contains "made-up-value-7" "$(held "$provider" DEMO)" "$provider has the value"
  assert_not_contains "made-up-value-7" "$(cat "$WORK/args")" "no program was given it on its command line"
done

verdict_row() {
  local rc=0 before="$1" after="$2" status=0 said=""
  [[ "$1" != none ]] || before=""
  [[ "$2" != none ]] || after=""
  verdict() { "${BASH:-bash}" -c 'source "$1"; dot_secrets_keychain_verdict "${@:2}"' _ \
    "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh" "$before" "$after" "$status" "$said"; }
  if [[ "$3" == yes ]]; then
    verdict || rc=$?
  else
    # A status or a message: either is enough not to be clean.
    status=1
    verdict || rc=$?
    status=0 said="a message"
    local again=0
    verdict || again=$?
    [[ "$again" == "$rc" ]] || rc="$rc or $again"
  fi
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$rc"
}
test_start "what_became_of_a_keychain_item_is_judged_as_in_the_model"
proof_replay secret-verdict verdict_row

test_start "the_keychain_s_message_is_shown_without_the_value"
prepare macos-keychain "" DEMO yes
store macos-keychain echoes DEMO 'made-up "value" \7'
said="$(cat "$WORK/said")"
assert_contains "returned -61" "$said" "what security says is shown"
assert_contains "DEMO still has its old value" "$said" "and that the old value is there"
assert_not_contains 'made-up "value" \7' "$said" "the value is not"
assert_not_contains 'made-up \"value\"' "$said" "nor as it was sent"
store macos-keychain halfway DEMO new
assert_contains "changed DEMO and then reported a failure" "$(cat "$WORK/said")" "a change with a failure is said as it is"

# security -i reads 4095 bytes of a line, and the command around the value counts.
test_start "a_value_goes_whole_or_not_at_all"
around="$(printf 'add-generic-password -U -a "tester" -s "dotfiles.secret.DEMO" -w "" -T ""')"
fits="$(printf "%0$((4095 - ${#around}))d" 7)"
prepare macos-keychain "" DEMO yes
store macos-keychain "" DEMO "$fits" || true
assert_equals "=$fits" "$(held macos-keychain DEMO)" "the longest that can be read is stored whole"
prepare macos-keychain "" DEMO yes
: >"$WORK/args"
store macos-keychain "" DEMO "${fits%7}é" || true
assert_equals "=old" "$(held macos-keychain DEMO)" "one byte more is refused, also when it is no character more"
assert_equals "" "$(cat "$WORK/args")" "and security is not even started"
assert_contains "too long for the keychain: nothing was changed" "$(cat "$WORK/said")" "which is said"

test_start "two_changes_in_one_second_are_told_apart"
prepare macos-keychain "" DEMO no
store macos-keychain "" DEMO first
rc=0
store macos-keychain "" DEMO second || rc=$?
assert_equals "0:=second" "$rc:$(held macos-keychain DEMO)" "the second one is seen"

print_summary
