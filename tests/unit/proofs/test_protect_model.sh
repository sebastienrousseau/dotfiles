#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2030,SC2031,SC2329
# proofs/Dotfiles/Protect.lean says what `dot security <setting> apply` and
# `dot system settings apply` run, and what they may say they have set. Here
# the real scripts do it with a sudo, a ufw and a gsettings of this test's
# own: they note what they are asked and change nothing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

mkdir -p "$WORK/settings/ufw" "$WORK/settings/default"

# Each command that changes something counts; number $WORK/fails fails, and
# with 9 all of them.
cat >"$WORK/change" <<'EOF'
echo "$*" >>"$WORK/changes"
n="$(wc -l <"$WORK/changes" | tr -d ' ')"
fails="$(cat "$WORK/fails")"
[ "$fails" != 9 ] && [ "$fails" != "$n" ]
EOF
sandbox_stub sudo <<'EOF'
[ "$1" != tee ] || cat >"$WORK/kept"
[ "$1" != sysctl ] || { echo "$3" >>"$WORK/tried"; case " $(cat "$WORK/bad") " in *" ${3%%=*} "*) exit 1 ;; esac; exit 0; }
. "$WORK/change"
EOF
sandbox_stub ufw <<<'exit 0'
# What the desktop answers: on, off, or nothing.
sandbox_stub gsettings <<'EOF'
[ "$1" = get ] || { . "$WORK/change"; exit; }
case "$(cat "$WORK/seen"):$3" in
  on:lock-enabled | off:automount*) echo true ;;
  off:lock-enabled | on:automount*) echo false ;;
  *:idle-delay) echo "uint32 300" ;;
  *:lock-delay) echo "uint32 0" ;;
esac
EOF
# systemd: the unit of the setting, as it was seen.
sandbox_stub systemctl <<'EOF'
[ "$1" = show ] || exit 0
case "$(cat "$WORK/seen"):$(cat "$WORK/setting")" in
  unknown:*) exit 1 ;;
  on:firewall | off:telemetry) printf 'LoadState=loaded\nActiveState=active\nUnitFileState=enabled\n' ;;
  *) printf 'LoadState=loaded\nActiveState=inactive\nUnitFileState=disabled\n' ;;
esac
EOF

# script NAME VARIABLE: the script behind the setting, as on Linux.
script_of() {
  case "$1" in
    firewall) echo "firewall.sh DOTFILES_FIREWALL" ;;
    lock) echo "lock-screen.sh DOTFILES_LOCK" ;;
    usb) echo "usb-safety.sh DOTFILES_USB_SAFETY" ;;
    telemetry) echo "telemetry-kill.sh DOTFILES_TELEMETRY" ;;
  esac
}

# sealed SCRIPT ARGS...: run it with the stubs alone; SANDBOX_ENV is added.
sealed() {
  env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" WORK="$WORK" DOT_ETC="$WORK/settings" NO_COLOR=1 TMPDIR="$WORK" \
    ${COV_ENV[@]+"${COV_ENV[@]}"} ${SANDBOX_ENV[@]+"${SANDBOX_ENV[@]}"} "$BASH" "$@" 2>&1 </dev/null
}

apply_row() {
  local script variable out rc=0 says
  read -r script variable <<<"$(script_of "$1")"
  printf '%s' "$1" >"$WORK/setting"
  printf '%s' "$4" >"$WORK/fails"
  printf '%s' "$5" >"$WORK/seen"
  : >"$WORK/changes"
  printf 'ENABLED=yes\n' >"$WORK/settings/ufw/ufw.conf"
  printf 'DEFAULT_INPUT_POLICY="DROP"\n' >"$WORK/settings/default/ufw"
  SANDBOX_ENV=(_DOT_PLATFORM_ID=linux XDG_CURRENT_DESKTOP=GNOME)
  [[ "$3" == no ]] || SANDBOX_ENV+=("$variable=1")
  if [[ "$2" == yes ]]; then
    out="$(sealed "$REPO_ROOT/scripts/security/$script" --dry-run)" || rc=$?
  else
    out="$(sealed "$REPO_ROOT/scripts/security/$script")" || rc=$?
  fi
  case "$out" in
    *"Not set"*) says="not set" ;;
    *"Not confirmed"*) says=unconfirmed ;;
    *"✓ Set"* | *"[OK] Set"* | *" Set "*) says=set ;;
    *) says=nothing ;;
  esac
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" \
    "$(wc -l <"$WORK/changes" | tr -d ' ')" "$says" "$rc"
}
test_start "an_apply_says_what_the_model_lets_it_say"
proof_replay protect-apply apply_row

tuned_row() {
  local rc=0 out tried key failed="" complete=no
  printf '%s' "$1" >"$WORK/bad"
  printf 0 >"$WORK/fails"
  : >"$WORK/changes" && : >"$WORK/tried"
  SANDBOX_ENV=(DOTFILES_TUNING=1 DOTFILES_PROFILE=laptop)
  out="$(sealed "$REPO_ROOT/scripts/tuning/linux.sh")" || rc=$?
  tried=""
  # The model's four settings, of those that dot sets.
  for key in vm.swappiness vm.dirty_ratio net.ipv4.tcp_syncookies fs.file-max; do
    ! grep -q "^$key=" "$WORK/tried" || tried="$tried $key"
    [[ "$out" != *"not set:"*" $key"* ]] || failed="$failed $key"
  done
  [[ "$rc:$out" != 0:*complete* ]] || complete=yes
  printf '%s\t%s\t%s\t%s\n' "$1" "${tried# }" "${failed# }" "$complete"
}
test_start "tuning_is_complete_when_the_model_says_so"
proof_replay protect-tuned tuned_row

resolver_row() {
  local stays=no
  sandbox_stub sudo <<EOF
case "\$1" in
  tee) cat >"\$WORK/kept" ;;
  rm) rm -f "\$WORK/kept" ;;
  systemctl) [ "$1" = yes ] || [ ! -e "\$WORK/kept" ] ;;
esac
EOF
  rm -f "$WORK/kept"
  SANDBOX_ENV=(_DOT_PLATFORM_ID=linux DOTFILES_DOH=1)
  sealed "$REPO_ROOT/scripts/security/dns-doh.sh" >/dev/null
  [[ ! -e "$WORK/kept" ]] || stays=yes
  printf '%s\t%s\n' "$1" "$stays"
}
test_start "a_resolver_that_does_not_start_loses_the_setting"
proof_replay protect-resolver resolver_row

print_summary
