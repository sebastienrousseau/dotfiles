#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2030,SC2031,SC2329
# proofs/Dotfiles/Seal.lean says which encrypted file is there after `dot
# secret new` and `dot secret key new`. Here the real scripts make it in a
# home of this test, with an age and a key that are stand-ins.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

KEYS="$SANDBOX_HOME/.config/chezmoi"

# age writes half of what it should before it fails, on stdout or to -o.
sandbox_stub age <<'EOF'
[ "$1" = -R ] && [ "$(cat "$2")" = age1standin ] || exit 3
[ "$3" != -o ] || { exec <"$5" >"$4"; }
cat >"$WORK/plain"
case "$(cat "$WORK/ends")" in
  killed) echo half; kill -9 "$PPID" ;;
  fails) echo half; exit 1 ;;
  writes) echo new ;;
esac
EOF
sandbox_stub age-keygen <<'EOF'
[ "$(cat "$WORK/recipient")" = yes ] && echo age1standin
EOF

# script NAME ARGS...: one of plugins/secret/libexec/, with the stubs.
script() {
  env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" WORK="$WORK" TMPDIR="$WORK" \
    ${COV_ENV[@]+"${COV_ENV[@]}"} "$BASH" "$REPO_ROOT/plugins/secret/libexec/$1" "${@:2}" </dev/null >"$WORK/out" 2>&1
}

# home READY RECIPIENT ENDS: an empty one, with a key when READY.
home() {
  rm -rf "${KEYS:?}" "$WORK/plain" && mkdir -p "$KEYS"
  [[ "$1" == no ]] || : >"$KEYS/key.txt"
  printf '%s' "$2" >"$WORK/recipient"
  printf '%s' "$3" >"$WORK/ends"
}

make_row() {
  local file="$KEYS/encrypted_secrets.env.age" after=none fails=no
  home "$2" "$3" "$5"
  mkdir -p "$SANDBOX_HOME/keys" && echo private >"$SANDBOX_HOME/keys/one"
  [[ "$1" == new ]] || file="$KEYS/encrypted_one.age"
  [[ "$4" == none ]] || printf '%s\n' "$4" >"$file"
  if [[ "$1" == new ]]; then
    script create-secrets-file.sh || fails=yes
  else
    script encrypt-ssh-key.sh "$SANDBOX_HOME/keys/one" || fails=yes
  fi
  [[ ! -e "$file" ]] || after="$(cat "$file")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$after" "$fails"
}
test_start "a_secret_said_to_be_encrypted_is"
proof_replay seal-make make_row

test_start "age_gets_the_whole_key_and_only_you_may_read_the_file"
home yes yes writes
script encrypt-ssh-key.sh "$SANDBOX_HOME/keys/one"
assert_equals "private -rw-------" "$(cat "$WORK/plain") $(ls -l "$KEYS/encrypted_one.age" | cut -c1-10)" "as it is written"

name_row() {
  home yes yes writes
  mkdir -p "$SANDBOX_HOME/$(dirname "$1")" && echo private >"$SANDBOX_HOME/$1"
  script encrypt-ssh-key.sh "$SANDBOX_HOME/$1"
  rm "$KEYS/key.txt"
  printf '%s\t%s\n' "$1" "$(ls "$KEYS")"
}
test_start "every_ssh_key_has_a_file_of_its_name"
proof_replay seal-name name_row

edit_row() {
  home "$1" yes writes
  [[ "$2" == no ]] || echo sealed >"$KEYS/encrypted_secrets.env.age"
  [[ "$3" == no ]] || echo sealed >"$KEYS/encrypted_secrets.age"
  sandbox_dot secret edit
  case "$OUT$ERR" in
    *"No age key found"*) OUT="no key" ;;
    *"no secrets file to edit"*) OUT="no file" ;;
    *) OUT="${OUT#"edit-encrypted $KEYS/"}" ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$OUT"
}
sandbox_stub chezmoi <<<'echo "$*"'
test_start "edit_opens_the_file_that_new_made"
proof_replay seal-edit edit_row

test_start "a_second_ssh_key_is_encrypted_too"
home yes yes writes
echo private >"$SANDBOX_HOME/keys/two"
script encrypt-ssh-key.sh "$SANDBOX_HOME/keys/one" && script encrypt-ssh-key.sh "$SANDBOX_HOME/keys/two"
assert_contains "written to" "$(cat "$WORK/out")" "it is not said to exist already"

print_summary
