#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# grep is ripgrep where nobody can tell, and grep everywhere else.
#
# Each line is typed on a terminal in bash, zsh and fish, with the real
# programs. What it prints has to be what grep prints, whichever of them ran.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! rg --version >/dev/null 2>&1; then
  echo "SKIP: ripgrep is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-grep.XXXXXX")" && pwd)"
trap 'rm -rf "${W:?}"' EXIT
mkdir -p "$W/bin" "$W/home" "$W/files/d/.hidden" "$W/files/d/build" "$W/files/e"
# A ripgrep that says it ran. mise's shim would not start from another home.
RG="$(mise which rg 2>/dev/null || command -v rg)"
printf '#!/bin/sh\necho rg >>"%s"\nexec "%s" "$@"\n' "$W/ran" "$RG" >"$W/bin/rg"
chmod 755 "${W:?}/bin/rg"
(
  cd "$W/files" || exit 1
  git init -q . 2>/dev/null
  printf 'an apple\npear ERROR\nplain error\nf(x) apple\tz\napple-tart, pine apple\n' >f.txt
  printf 'apple 2\npear\n' >g.txt
  echo 'build/' >.gitignore
  echo 'apple in an ignored folder' >d/build/o.txt
  echo 'apple in a hidden one' >d/.hidden/h.txt
  echo 'an apple' >d/a.txt
  echo apple >package-lock.json
)

BASH_CODE='. "$1"; cd "$2"; eval "dot_$3"'
FISH_CODE='source $argv[1]; cd $argv[2]; eval $argv[3]'
# on_terminal <shell> <line>: what the line prints there, without colours.
on_terminal() {
  local code="$BASH_CODE" file="$REPO_ROOT/defaults/.chezmoitemplates/aliases/modern/modern.aliases.sh" shell=("$1" -c)
  case "$1" in
    fish) code="$FISH_CODE" file="$REPO_ROOT/defaults/dot_config/fish/functions/grep.fish" shell=(fish --no-config -c) ;;
    zsh) shell=(zsh -f -c) ;;
  esac
  [[ "$1" == fish ]] || shell+=("$code" _)
  [[ "$1" != fish ]] || shell+=("$code")
  : >"$W/ran"
  env HOME="$W/home" TERM=xterm-256color LC_ALL=C PATH="$W/bin:$(dirname "$(command -v "$1")"):/usr/bin:/bin" \
    python3 -I "$REPO_ROOT/tests/framework/pty_run.py" --cols 200 --timeout 20 -- "${shell[@]}" "$file" "$W/files" "$2" >"$W/out"
  echo "status $?" >>"$W/out"
  tr -d '\r' <"$W/out" | sed $'s/\033\\[[0-9;]*[mK]//g' | LC_ALL=C sort
}

# as_grep <line>: what grep itself prints.
as_grep() {
  (
    cd "$W/files" && eval "LC_ALL=C command $1" 2>&1
    echo "status $?"
  ) | LC_ALL=C sort
}

for shell in bash zsh fish; do
  command -v "$shell" >/dev/null 2>&1 || continue
  while IFS='|' read -r who line; do
    test_start "${shell}_$who: $line"
    assert_equals "$(as_grep "$line")" "$(on_terminal "$shell" "$line")" "prints what grep prints"
    assert_equals "$who" "$([[ -s "$W/ran" ]] && echo rg || echo grep)" "by $who"
  done <<'EOF'
rg|grep apple f.txt
rg|grep error f.txt
rg|grep ERROR f.txt
rg|grep nowhere f.txt
rg|grep -i error f.txt
rg|grep -n apple f.txt
rg|grep -in Error f.txt
rg|grep -v apple f.txt
rg|grep -w apple f.txt
rg|grep -l apple f.txt g.txt
rg|grep -H apple f.txt
rg|grep apple f.txt g.txt
rg|grep apple package-lock.json
rg|grep 'pine apple' f.txt
rg|grep -r apple d
rg|grep -rn apple d
rg|grep -r -i APPLE d e
rg|grep -rl apple .
grep|grep 'apple\|pear' f.txt
grep|grep -E 'apple#pear' f.txt
grep|grep 'f(x' f.txt
grep|grep -c apple f.txt
grep|grep -A1 apple f.txt
grep|grep -e apple f.txt
grep|grep apple d
grep|grep apple none.txt
grep|grep -r apple f.txt
grep|grep apple f.txt -n
EOF

  test_start "${shell}_in_a_pipe_it_is_grep"
  on_terminal "$shell" "grep apple f.txt | sort" >/dev/null
  assert_equals "" "$(cat "$W/ran")" "ripgrep did not run"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
