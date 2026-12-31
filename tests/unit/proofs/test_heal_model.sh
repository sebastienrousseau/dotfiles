#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016,SC2030,SC2031,SC2329
# proofs/Dotfiles/Heal.lean says what `dot doctor fix` mends, counts and says.
# Here the real plugins/doctor/libexec/heal.sh does it in a home of this test. chezmoi,
# brew and every tool are stand-ins, and rm refuses the link that is not to go.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/terminal.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

for tool in zsh starship rg bat fzf zoxide atuin yazi zellij nu pueue wasmtime sops hyperfine; do
  sandbox_stub "$tool" <<<'exit 0'
done
export WORK REAL_RM="$WORK/base/rm"
# $WORK/<thing> holds the letter of the model for each thing.
sandbox_stub brew <<'EOF'
[ "$(cat "$WORK/tool")" = w ] && : >"$WORK/installed"
EOF
sandbox_stub chezmoi <<'EOF'
drift="$(cat "$WORK/drift")"
case "$1:$drift" in
  status:u) exit 1 ;;
  status:s) echo "M  .config/x" ;;
  status:[wx]) echo " M .config/x" ;;
  apply:x) exit 1 ;;
  apply:*)
    [ "$drift" != w ] || echo f >"$WORK/drift"
    [ "$(cat "$WORK/file")" != w ] || : >"$HOME/.profile" ;;
esac
EOF
sandbox_stub rm <<'EOF'
case "$*" in *"$HOME/dead"*) [ "$(cat "$WORK/link")" = w ] || exit 1 ;; esac
exec "$REAL_RM" "$@"
EOF

# home LETTERS: a home with these things in it.
home() {
  local name i=0
  "$REAL_RM" -rf "${SANDBOX_HOME:?}" "$WORK/installed"
  mkdir -p "$SANDBOX_HOME/.config/shell" "$SANDBOX_HOME/.config/git"
  : | tee "$SANDBOX_HOME/.zshrc" "$SANDBOX_HOME/.bashrc"
  for name in tool mise drift link file folder; do
    printf '%s\n' "${1:i:1}" >"$WORK/$name"
    i=$((i + 1))
  done
  sandbox_stub age <<<'exit 0'
  sandbox_unstub mise
  [[ "${1:0:1}" == f ]] || sandbox_unstub age
  [[ "${1:1:1}" == f ]] || sandbox_stub mise <<<"[ \"\$1\" != install ] || [ '${1:1:1}' = W ]"
  [[ "${1:3:1}" == f ]] || ln -s "$WORK/gone" "$SANDBOX_HOME/dead"
  [[ "${1:4:1}" != f ]] || : >"$SANDBOX_HOME/.profile"
  case "${1:5:1}" in
    f) mkdir "$SANDBOX_HOME/.config/nvim" ;;
    x) : >"$SANDBOX_HOME/.config/nvim" ;;
  esac
}

# letters_now LETTERS: the same, with f for what is fine now.
letters_now() {
  local tool="${1:0:1}" link="${1:3:1}" file="${1:4:1}" folder="${1:5:1}"
  [[ ! -e "$WORK/installed" ]] || tool=f
  [[ -L "$SANDBOX_HOME/dead" ]] || link=f
  [[ ! -e "$SANDBOX_HOME/.profile" ]] || file=f
  [[ ! -d "$SANDBOX_HOME/.config/nvim" ]] || folder=f
  printf '%s%s%s%s%s%s\n' "$tool" "${1:1:1}" "$(cat "$WORK/drift")" "$link" "$file" "$folder"
}

# fix ARGS...: heal.sh, with the stand-ins; at a terminal when the link is to
# be declined.
fix() {
  local run=(env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" WORK="$WORK" REAL_RM="$REAL_RM" TMPDIR="$WORK"
    XDG_RUNTIME_DIR="$WORK/runtime" NO_COLOR=1 TERM=dumb DOTFILES_ACCESSIBILITY=1 "DOTFILES_HEAL_MISE_INSTALL=$mise"
    ${COV_ENV[@]+"${COV_ENV[@]}"} "$BASH" "$REPO_ROOT/plugins/doctor/libexec/heal.sh")
  if [[ "$(cat "$WORK/link")" == d ]]; then
    at_terminal "y n" "${run[@]}" >"$WORK/out" 2>&1
  else
    "${run[@]}" "$@" >"$WORK/out" 2>&1 </dev/null
  fi
}

# number PATTERN: the number that the output has there, or 0.
number() {
  local n
  n="$(sed -n "s/.*$1.*/\\1/p" "$WORK/out" | head -n 1)"
  printf '%s\n' "${n:-0}"
}

heal_row() {
  local rc=0 says=nothing out mise=0 option=--force
  home "$2"
  [[ "${2:1:1}" == f ]] || mise=1
  [[ "$1" == no ]] || option=--dry-run
  fix "$option" || rc=$?
  out="$(cat "$WORK/out")"
  case "$out" in
    *Healthy.*) says=healthy ;;
    *"Run without --dry-run"*) says=preview ;;
    *"Done!"*) says="done" ;;
    *"no fixes could"*) says="no fix" ;;
  esac
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$(letters_now "$2")" "$(grep -c 'Would: ' "$WORK/out")" \
    "$(number '[^0-9]\([0-9][0-9]*\) issue(s)')" "$(number 'Applied \([0-9][0-9]*\) fix')" \
    "$(number '[^0-9]\([0-9][0-9]*\) repair(s) failed')" "$says" "$rc"
}
test_start "what_is_said_to_be_mended_is"
proof_replay heal-report heal_row

test_start "the_log_keeps_where_a_removed_link_led"
heal_row no fffwff >/dev/null
assert_contains "dead -> $WORK/gone" "$(cat "$SANDBOX_HOME/.local/state/dot/doctor/heal.log")" "so that it can be made again"

print_summary
