#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2030,SC2031,SC2034,SC2329
# proofs/Dotfiles/AiTools.lean says what `dot ai install`, `update`, `login`
# and `pattern edit` do and what they may say. Here the real functions do it
# on three made-up tools, whose installers only note that they were called.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/trace_env.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-tools.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOT_AI_RAW=1 DOTFILES_NONINTERACTIVE=1 TMPDIR="$WORK" WORK
unset DOTFILES_YES
mkdir -p "$HOME" "$XDG_CONFIG_HOME/ai/patterns" "$WORK/bin"

# ai.sh ends with the call of what it was asked; all of it but that.
AI="$REPO_ROOT/plugins/ai/libexec"
eval "$(sed -e '/^_ai_main "\$@"$/d' -e "s|^SCRIPT_DIR=.*|SCRIPT_DIR='$AI'|" "$AI/ai.sh")"
set +e

# --- install -----------------------------------------------------------------
# The three tools are one, two and six; STATES has a letter for each.
state_of() { case "$1" in one) echo "${STATES:0:1}" ;; two) echo "${STATES:1:1}" ;; six) echo "${STATES:2:1}" ;; esac; }
install_row() {
  local rc=0
  : >"$WORK/did"
  (
    STATES="$1"
    AI_ROSTER_BINS=(one two six)
    ai_roster_bin() { [[ -n "$(state_of "$1")" ]] && echo "$1"; }
    ai_roster_native() { [[ "$(state_of "$1")" == [nfb] ]] && echo an_installer; }
    _ai_mise_pkg() { [[ "$(state_of "$1")" != m ]] || echo "pkg:$1"; }
    _ai_tool_present() { [[ "$(state_of "$1")" == p ]] || grep -qw "$1" "$WORK/there" 2>/dev/null; }
    has_command() { _ai_tool_present "$1"; }
    ai_prepare() { :; }
    dot_consent() { [[ "$AGREED" == yes ]]; }
    # What works is there afterwards.
    an_installer() {
      note "$1"
      [[ "$(state_of "$1")" != b ]] || _ai_native_failed "$1" "stopped half way"
    }
    _ai_pins_load() { :; }
    ai_pinned_spec() { echo "$1@1"; }
    _ai_mise_install() { note "$(sed 's/^pkg://; s/@1$//' <<<"$1")"; }
    note() {
      printf '%s ' "$1" >>"$WORK/did"
      [[ "$(state_of "$1")" == f ]] || echo "$1" >>"$WORK/there"
    }
    mise() { :; }
    curl() { :; }
    AGREED="$3"
    rm -f "$WORK/there"
    cmd_ai_install "$2" >/dev/null 2>&1
  ) || rc=1
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(sed 's/ $//' "$WORK/did")" "$rc"
}
test_start "only_what_is_missing_is_installed_and_when_it_is_agreed"
proof_replay aitools-install install_row

# --- update ------------------------------------------------------------------
CHECKOUT="$WORK/checkout"
DATA="$CHECKOUT/defaults/.chezmoidata.toml"
CONF="$CHECKOUT/defaults/dot_config/mise/conf.d/00-dotfiles.toml"
mkdir -p "${CONF%/*}"
pin_in() { sed -n 's/^"pkg:tool" = "1\.0\.\([0-9]*\)"$/\1/p' "$1"; }
# The real one, but the WRITES-th may fail.
eval "real$(declare -f _ai_pin_rewrite)"
GLOBAL="$XDG_CONFIG_HOME/mise/config.toml"
DEPLOYED="$XDG_CONFIG_HOME/mise/conf.d/00-dotfiles.toml"
mkdir -p "${DEPLOYED%/*}"
# mise as far as an update uses it: `use -g` writes the user's own pin.
stand_in_mise() {
  local release="${!#}"
  release="${release##*.}"
  case "$1" in
    unuse) : >"$GLOBAL" ;;
    install | use)
      [[ "$INSTALLS" == yes ]] || return 1
      echo "$release" >"$WORK/installed"
      [[ "$1" == install ]] || printf '[tools]\n"pkg:tool" = "1.0.%s"\n' "$release" >"$GLOBAL"
      ;;
  esac
}
update_row() {
  local own="" says=failed
  printf '[ai_tools]\n"pkg:tool" = "1.0.2"\n"pkg:other" = "3.1.4"\n' >"$DATA"
  printf '[tools]\n"pkg:tool" = "1.0.2"\n"pkg:other" = "3.1.4"\n' | tee "$DEPLOYED" >"$CONF"
  [[ "$1" == 0 ]] && : >"$GLOBAL" || printf '[tools]\n"pkg:tool" = "1.0.%s"\n' "$1" >"$GLOBAL"
  echo 1 >"$WORK/installed"
  (
    LATEST="$2" CHECK="$3" LUCK="$4 $5" DEPLOYS="$6" INSTALLS="$7" WRITES=0 _AI_SAYS=""
    _ai_pin_checkout() { [[ "$CHECK" == yes ]] && echo "$CHECKOUT"; }
    _ai_pinned_version() { echo "1.0.$(pin_in "$DATA")"; }
    _ai_latest() { [[ "$LATEST" == "?" ]] || echo "1.0.$LATEST"; }
    _ai_pin_rewrite() {
      WRITES=$((WRITES + 1))
      [[ "$(cut -d' ' -f"$WRITES" <<<"$LUCK")" != no ]] && real_ai_pin_rewrite "$@"
    }
    _ai_conf_d_deploy() { [[ "$DEPLOYS" == yes ]] && cp "$1/defaults/dot_config/mise/conf.d/00-dotfiles.toml" "$DEPLOYED"; }
    mise() { stand_in_mise "$@"; }
    _ai_update_mise pkg:tool >/dev/null 2>&1 && echo "${_AI_SAYS%% *}" >"$WORK/says"
  ) && says="$(cat "$WORK/says")"
  own="$(pin_in "$GLOBAL")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t' "${@:1:7}"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(pin_in "$DATA")" "$(pin_in "$CONF")" "${own:-0}" "$(cat "$WORK/installed")" "$says"
}
test_start "a_pin_moves_in_both_places_or_in_none"
proof_replay aitools-update update_row
assert_equals "0" "$(find "$WORK" -maxdepth 1 -name 'dot-pins.*' | wc -l | tr -d ' ')" "and no copy is left behind"
assert_equals '"pkg:other" = "3.1.4"' "$(grep other "$DATA")" "another tool's pin is not touched"

kill_row() {
  local files
  printf '[ai_tools]\n"pkg:tool" = "1.0.2"\n' >"$DATA"
  printf '[tools]\n"pkg:tool" = "1.0.2"\n' | tee "$WORK/deployed" >"$CONF"
  # move KILLED: an update that dies before its step KILLED + 1.
  move() (
    LEFT="$1"
    step() { [[ "$LEFT" -gt 0 ]] && LEFT=$((LEFT - 1)) || exit 137; }
    _ai_pin_checkout() { echo "$CHECKOUT"; }
    _ai_pinned_version() { echo "1.0.$(pin_in "$DATA")"; }
    _ai_latest() { echo 1.0.3; }
    _ai_pin_rewrite() { step && real_ai_pin_rewrite "$@"; }
    _ai_conf_d_deploy() { step && cp "$CONF" "$WORK/deployed"; }
    _ai_drop_global_pin() { :; }
    _ai_mise_install() { :; }
    _ai_update_mise pkg:tool >/dev/null 2>&1
  )
  files() { printf '\t%s\t%s\t%s' "$(pin_in "$CONF")" "$(pin_in "$WORK/deployed")" "$(pin_in "$DATA")"; }
  move "$1"
  files="$(files)"
  move 9
  printf '%s%s%s\n' "$1" "$files" "$(files)"
}
test_start "an_update_that_was_killed_is_finished_by_the_next"
proof_replay aitools-kill kill_row
rm -f "${WORK:?}"/dot-pins.*

update_one_row() {
  local rc=0
  (
    KNOWN="$1" THERE="$2" RAN="$3" AFTER="$4"
    ai_roster_bin() { [[ "$KNOWN" == yes ]] && echo tool; }
    _ai_tool_present() { [[ "$THERE" == yes ]]; }
    _ai_tool_dangling() { return 1; }
    ai_install_method() { echo native:an_installer; }
    ai_prepare() { :; }
    curl() { :; }
    # The way each vendor's installer is run, on a file of this test's own.
    an_installer() {
      printf '[ %s = yes ]\n' "$RAN" >"$WORK/installer"
      THERE="$AFTER"
      _ai_run_vendor_installer "$1" "$WORK/installer" bash
    }
    _ai_update tool >/dev/null 2>&1
  ) || rc=1
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$rc"
}
test_start "an_update_that_did_not_happen_is_no_success"
proof_replay aitools-single update_one_row
(
  perplexity() { return 1; }
  _AI_NATIVE_FAILED=0
  install_perplexity_native >/dev/null 2>&1
  [[ "$_AI_NATIVE_FAILED" == 1 ]]
)
assert_equals 0 "$?" "Perplexity's own update says so too"

# --- login -------------------------------------------------------------------
# ai-setup.sh beside a roster of two tools; both sign in with "BIN login".
TREE="$WORK/tree"
mkdir -p "$TREE/plugins/ai/libexec" "$TREE/lib"
trace_copy "$REPO_ROOT/plugins/ai/libexec/ai-setup.sh" "$TREE/plugins/ai/libexec/"
trace_copy "$REPO_ROOT/lib/dot" "$TREE/lib/dot"
login_row() {
  local rc=0 i bin state logins="" out ready names=()
  rm -f "${WORK:?}"/bin/*
  for i in 0 1; do
    bin="t$i" state="${1:$i:1}"
    [[ "$state" != [lx] ]] || logins="$logins$bin=$bin login"$'\n'
    [[ "$state" != a ]] || continue
    printf '#!/bin/sh\n[ %s != x ] && [ %s != v ]\n' "$state" "$state" >"$WORK/bin/$bin"
    chmod +x "${WORK:?}/bin/$bin"
  done
  {
    printf 'AI_ROSTER_STATUS=('
    [[ "${1:0:1}" == e ]] || printf '"a|b|Tool 0|t0|x" '
    [[ "${1:1:1}" == e ]] || printf '"a|b|Tool 1|t1|x"'
    printf ')\n'
    printf 'AI_ROSTER_BIN_OF=%q\n' $'t0=t0\nt1=t1\n'
    printf 'AI_ROSTER_LOGIN_OF=%q\n' "$logins"
  } >"$TREE/lib/dot/data/ai-roster.sh"
  [[ "$2" == no ]] || names=(t0 t1)
  if [[ "$3" == yes ]]; then
    # A terminal is not to be had in a test: what it decides is asked once.
    sed 's/! -t 0/! -e \/dev\/null/' "$REPO_ROOT/plugins/ai/libexec/ai-setup.sh" >"$TREE/plugins/ai/libexec/ai-setup.sh"
  else
    trace_copy "$REPO_ROOT/plugins/ai/libexec/ai-setup.sh" "$TREE/plugins/ai/libexec/ai-setup.sh"
  fi
  out="$(DOT_SDK="$TREE/lib/dot" PATH="$WORK/bin:$PATH" bash "$TREE/plugins/ai/libexec/ai-setup.sh" ${names[@]+"${names[@]}"} 2>&1 </dev/null)" || rc=$?
  ready="$(sed -n 's/.*[^0-9]\([0-9]*\) of [12] tools ready.*/\1/p' <<<"$out")"
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${ready:-0}" "$rc"
}
test_start "as_many_are_said_to_be_ready_as_are"
proof_replay aitools-login login_row

# --- pattern -----------------------------------------------------------------
printf '#!/bin/sh\nprintf "%%s" "$1" >"$WORK/edited"\n' >"$WORK/editor"
chmod +x "${WORK:?}/editor"
pattern_row() {
  local file=refused
  rm -f "$WORK/edited"
  EDITOR="$WORK/editor" bash "$AI/patterns.sh" edit "$1" >/dev/null 2>&1 </dev/null
  [[ ! -e "$WORK/edited" ]] || file="$(cat "$WORK/edited")"
  printf '%s\t%s\n' "$1" "${file#"$XDG_CONFIG_HOME/ai/patterns/"}"
}
test_start "a_pattern_is_a_file_in_the_folder_of_patterns"
proof_replay aitools-pattern pattern_row
printf 'secret' >"$XDG_CONFIG_HOME/ai/notes.md"
assert_not_contains "secret" "$(bash "$AI/patterns.sh" view ../notes 2>&1 </dev/null)" "dot ai pattern show"
assert_not_contains "exported" "$(bash "$AI/patterns.sh" export --hc ../notes 2>&1 </dev/null && echo exported)" "dot ai pattern export"
out="$(run_ai_with_context claude --style ../notes hello 2>&1 </dev/null)"
assert_contains "Pattern not found" "$out" "dot ai run --style"

print_summary
