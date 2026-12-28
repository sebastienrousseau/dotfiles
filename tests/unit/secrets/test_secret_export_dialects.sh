#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# dot secret export prints code that a shell runs, so a value must come out
# of it as it went in, whatever quotes it holds: in each dialect, and
# without a key that is not a variable's name.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/secret-export.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" DOTFILES_SECRETS_PROVIDER=pass DOT_SECRETS_HOME="$WORK/secrets"
export DOTFILES_SHOW_LOGO=0 NO_COLOR=1
unset DOT_SECRETS_STORE_DIR DOT_SECRETS_INDEX_FILE
mkdir -p "$HOME" "$WORK/bin" "$WORK/store/dotfiles" "$WORK/source/defaults"
# pass(1), as far as `pass show NAME`.
printf '#!/bin/sh\n[ "$1" = show ] && cat "%s/store/$2"\n' "$WORK" >"$WORK/bin/pass"
chmod +x "${WORK:?}/bin/pass"
export PATH="$WORK/bin:$PATH"

cat >"$WORK/source/defaults/.chezmoidata.toml" <<'EOF'
[secrets.buckets]
ai = ["PLAIN", "ODD", "MISSING"]
ops = ["x;touch pwned", "PLAIN"]
EOF
cp "$WORK/source/defaults/.chezmoidata.toml" "$WORK/source/.chezmoidata.toml"
VALUE='it'\''s "a\b" $HOME `id` #'
printf 'plain' >"$WORK/store/dotfiles/PLAIN"
printf '%s' "$VALUE" >"$WORK/store/dotfiles/ODD"

# export_secrets ARGS...: `dot secret export ARGS` on that source: exit
# status, stdout and stderr in RC, OUT and ERR.
export_secrets() {
  RC=0
  OUT="$("$BASH" -c '
    source "$1/lib/dot/utils.sh"
    _DOT_SOURCE_DIR_CACHE="$2"
    file="$1/plugins/secret/libexec/secrets.sh"
    shift 2
    set -- env load "$@"
    source "$file"
  ' _ "$REPO_ROOT" "$WORK/source" "$@" 2>"$WORK/err")" || RC=$?
  ERR="$(cat "$WORK/err")"
}

test_start "secret_export_posix"
for dialect in "" posix sh bash zsh; do
  export_secrets ai ${dialect:+--shell "$dialect"}
  assert_equals "0 PLAIN ODD " "$RC $(sed -n 's/^export \([A-Z]*\)=.*/\1/p' <<<"$OUT" | tr '\n' ' ')" \
    "'$dialect': the two that have a value"
  assert_equals "plain|$VALUE" "$("$BASH" -c 'eval "$1"; printf "%s|%s" "$PLAIN" "$ODD"' _ "$OUT")" \
    "'$dialect': eval gives each back"
done

# To zsh, =ls after the = of an assignment is the path of ls, and =nothing an
# error that ends the eval, so that the secrets after it are lost.
test_start "secret_export_zsh_keeps_a_leading_equals_sign"
if command -v zsh >/dev/null 2>&1; then
  printf '=ls' >"$WORK/store/dotfiles/PLAIN"
  export_secrets ai
  assert_equals "=ls|$VALUE" "$(zsh -f -c 'eval "$1"; printf "%s|%s" "$PLAIN" "$ODD"' _ "$OUT")" "the value is not a command"
  printf 'plain' >"$WORK/store/dotfiles/PLAIN"
else
  echo "  - SKIP zsh is not installed"
fi

test_start "secret_export_fish"
export_secrets ai --shell fish
assert_equals "0 set -gx PLAIN 'plain'
set -gx ODD 'it\\'s \"a\\\\b\" \$HOME \`id\` #'" "$RC $OUT" "backslash and single quote are escaped"

test_start "secret_export_nu"
for dialect in nu nushell; do
  export_secrets ai "--shell=$dialect"
  assert_equals "0 {
  \"PLAIN\": \"plain\"
  \"ODD\": \"it's \\\"a\\\\b\\\" \$HOME \`id\` #\"
}" "$RC $OUT" "$dialect: backslash and double quote are escaped"
done

test_start "secret_export_skips_a_key_that_is_no_name"
export_secrets ops
assert_equals "0 export PLAIN='plain'" "$RC $OUT" "it would run as code"
assert_contains "skipping invalid key" "$ERR" "and says so"

test_start "secret_export_refuses"
export_secrets ai --shell klingon
assert_equals "1 " "$RC $OUT" "an unknown dialect prints nothing"
assert_contains "Unknown shell dialect: klingon" "$ERR" "and is named"
export_secrets nothing
assert_equals "1 " "$RC $OUT" "an unknown bucket prints nothing"
assert_contains "No secrets loaded for bucket: nothing" "$ERR" "and is named"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
