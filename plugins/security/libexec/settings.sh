#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by settings-show.sh (dot security status and dot security <x> show),
# encryption-check.sh and plugins/security/libexec/security-score.sh; inherits
# set -euo pipefail.
#
# What this machine's security settings are now, read without root and
# without changing anything:
#
#   security_read firewall|telemetry|dns|lock|usb|disk
#
# sets SEC_STATUS, SEC_DETAIL and SEC_VALUES (an array of "name=value", what
# was read). SEC_STATUS is the vocabulary of `dot fleet posture`:
#
#   pass     the protection `dot security <x> apply` sets up is on
#   fail     it is off, or weaker than that
#   unknown  the answer needs root, or a tool or a desktop this machine does
#            not have; never a guess
#
# DOT_ETC (/etc) is where the Linux files are read; tests point it at a
# fixture, as they do DOT_SYSFS.

[[ "${_DOT_SECURITY_SETTINGS_LOADED:-0}" == "1" ]] && return 0
_DOT_SECURITY_SETTINGS_LOADED=1

_SEC_DIR="${BASH_SOURCE[0]%/*}"
[[ "$_SEC_DIR" == /* ]] || _SEC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/platform.sh
source "${DOT_SDK:-$_SEC_DIR/../../../lib/dot}/platform.sh"
# shellcheck source=../../../lib/dot/probe.sh
source "${DOT_SDK:-$_SEC_DIR/../../../lib/dot}/probe.sh"

security_settings() { printf 'firewall telemetry dns lock usb disk'; }

# security_read NAME: read one setting.
security_read() {
  SEC_STATUS=unknown SEC_DETAIL="" SEC_VALUES=()
  case "$(dot_platform_id)" in
    macos) "_sec_$1_macos" ;;
    linux | wsl) "_sec_$1_linux" ;;
  esac
  SEC_DETAIL="${SEC_DETAIL:-dot reads this on macOS and Linux only}"
}

_sec_is() { SEC_STATUS="$1" SEC_DETAIL="$2"; }
_sec_value() { SEC_VALUES+=("$1=$2"); }

# _sec_ask COMMAND...: a query's answer, or nothing when the tool is missing,
# fails or does not answer within five seconds.
_sec_ask() {
  command -v "$1" >/dev/null 2>&1 || return 0
  dot_probe 5 "$@" || true
}

# _sec_unit UNIT: active, enabled, off or absent, as systemd knows UNIT; empty
# when systemd does not answer.
_sec_unit() {
  _sec_ask systemctl show -p LoadState -p ActiveState -p UnitFileState "$1" | awk -F= '
    { v[$1] = $2 }
    END {
      if (!("LoadState" in v)) exit
      if (v["ActiveState"] == "active" || v["ActiveState"] == "activating") print "active"
      else if (v["LoadState"] == "not-found") print "absent"
      else if (v["UnitFileState"] ~ /^(enabled|generated)/) print "enabled"
      else print "off"
    }'
}

# _sec_conf FILE KEY: KEY's value in a KEY=value file, unquoted.
_sec_conf() {
  [[ -r "$1" ]] || return 0
  sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//p" "$1" | tail -n 1 | tr -d "\"'[:space:]"
}

# --- firewall ----------------------------------------------------------------

_sec_firewall_macos() {
  local tool="${DOT_SOCKETFILTERFW:-/usr/libexec/ApplicationFirewall/socketfilterfw}" state stealth hidden="stealth mode unknown"
  state="$(_sec_ask "$tool" --getglobalstate)"
  stealth="$(_sec_ask "$tool" --getstealthmode)"
  _sec_value state "${state:-unknown}"
  _sec_value stealth "${stealth:-unknown}"
  case "$stealth" in
    *" on"* | *enabled*) hidden="with stealth mode" ;;
    *" off"* | *disabled*) hidden="without stealth mode" ;;
  esac
  case "$state" in
    *disabled* | *"State = 0"*) _sec_is fail "the macOS firewall is off" ;;
    *enabled* | *"State = "[12]*) _sec_is pass "the macOS firewall is on, $hidden" ;;
    *) _sec_is unknown "macOS did not say whether its firewall is on" ;;
  esac
}

# _sec_ufw: true when ufw answers for this machine. ufw's unit stays active
# while ufw is off, so its own setting decides, and the unit whether the
# rules were loaded.
_sec_ufw() {
  local conf="${DOT_ETC:-/etc}/ufw/ufw.conf" enabled unit policy
  [[ -e "$conf" ]] || return 1
  enabled="$(_sec_conf "$conf" ENABLED)"
  unit="$(_sec_unit ufw.service)"
  policy="$(_sec_conf "${DOT_ETC:-/etc}/default/ufw" DEFAULT_INPUT_POLICY)"
  _sec_value ufw "${enabled:-unknown}"
  _sec_value ufw_service "${unit:-unknown}"
  _sec_value ufw_incoming "${policy:-unknown}"
  case "$enabled:$unit:$policy" in
    [Nn][Oo]:*) return 1 ;;
    [Yy][Ee][Ss]:active:DROP | [Yy][Ee][Ss]:active:REJECT) _sec_is pass "ufw is on and refuses incoming connections" ;;
    [Yy][Ee][Ss]:active:ACCEPT) _sec_is fail "ufw is on but lets incoming connections in" ;;
    [Yy][Ee][Ss]:off:* | [Yy][Ee][Ss]:enabled:*) _sec_is fail "ufw is set to be on but its service is not running" ;;
    *) _sec_is unknown "ufw's state needs root to read: sudo ufw status" ;;
  esac
}

# _sec_firewalld: true when firewalld is running.
_sec_firewalld() {
  local zone
  [[ "$(_sec_ask firewall-cmd --state)" == running ]] || return 1
  zone="$(_sec_ask firewall-cmd --get-default-zone)"
  _sec_value firewalld running
  _sec_value firewalld_zone "${zone:-unknown}"
  case "$zone" in
    "") _sec_is unknown "firewalld is running; its default zone needs root to read" ;;
    trusted) _sec_is fail "firewalld is running, but its default zone, trusted, lets everything in" ;;
    *) _sec_is pass "firewalld is running, with $zone as the default zone" ;;
  esac
}

_sec_firewall_linux() {
  local unit
  ! _sec_ufw || return 0
  ! _sec_firewalld || return 0
  for unit in nftables.service iptables.service; do
    [[ "$(_sec_unit "$unit")" == active ]] || continue
    _sec_value "${unit%.service}" active
    _sec_is unknown "$unit loaded rules; reading them needs root"
    return 0
  done
  if ((${#SEC_VALUES[@]} > 0)); then
    _sec_is fail "ufw is installed but off"
  else
    _sec_is unknown "no ufw or firewalld here; any other rules need root to read"
  fi
}

# --- telemetry ---------------------------------------------------------------

_sec_telemetry_macos() {
  local plist="/Library/Application Support/CrashReporter/DiagnosticMessagesHistory.plist" key value on="" missing=""
  for key in AutoSubmit ThirdPartyDataSubmit; do
    value="$(_sec_ask defaults read "$plist" "$key")"
    _sec_value "$key" "${value:-unknown}"
    case "$value" in
      0) ;;
      1) on="$on $key" ;;
      *) missing="$missing $key" ;;
    esac
  done
  if [[ -n "$on" ]]; then
    _sec_is fail "macOS sends analytics:$on"
  elif [[ -n "$missing" ]]; then
    _sec_is unknown "macOS did not say:$missing"
  else
    _sec_is pass "macOS sends no analytics to Apple or to app developers"
  fi
}

# _sec_participates: popularity-contest was told to send its report, by its
# timer or by cron.
_sec_participates() {
  [[ "$(_sec_conf "${DOT_ETC:-/etc}/popularity-contest.conf" PARTICIPATE)" == yes ]]
}

_sec_telemetry_linux() {
  local unit state on="" here=0
  for unit in whoopsie.service apport.service popularity-contest.timer; do
    state="$(_sec_unit "$unit")"
    if [[ -z "$state" ]]; then
      _sec_is unknown "systemd did not answer, so its reporters cannot be listed"
      return 0
    fi
    _sec_value "${unit%.*}" "$state"
    [[ "$state" == absent ]] || here=1
    case "$state" in active | enabled) on="$on ${unit%.*}" ;; esac
  done
  if _sec_participates; then
    _sec_value popularity-contest-participate yes
    on="$on popularity-contest"
  fi
  if [[ -n "$on" ]]; then
    _sec_is fail "reports are sent by:$on"
  elif ((here)); then
    _sec_is pass "whoopsie, apport and popularity-contest are off"
  else
    _sec_is pass "whoopsie, apport and popularity-contest are not installed"
  fi
}

# --- dns ---------------------------------------------------------------------

_sec_dns_macos() {
  local servers
  servers="$(_sec_ask scutil --dns | awk '/nameserver\[/ && !seen[$3]++ { out = out sep $3; sep = " " } END { print out }')"
  _sec_value servers "${servers:-unknown}"
  _sec_is unknown "macOS does not say whether DNS is encrypted; a DNS profile shows in System Settings, General, Device Management"
}

# _sec_resolved: "<resolv.conf mode> <DNS over TLS>" of systemd-resolved: yes,
# opportunistic, no or unknown, the weakest of the links that have servers.
_sec_resolved() {
  _sec_ask resolvectl status | awk '
    function close_section() {
      if (servers || (global && !found)) {
        if (servers && !found) { found = 1; worst = "" }
        if (worst == "" || rank[tls] < rank[worst]) worst = tls
      }
      servers = 0; tls = "unknown"; global = 0
    }
    BEGIN { rank["unknown"] = 0; rank["no"] = 1; rank["opportunistic"] = 2; rank["yes"] = 3; tls = "unknown"; mode = "none" }
    /^Global/ { global = 1; next }
    /^Link / { close_section(); next }
    /resolv.conf mode:/ { mode = $NF }
    /-DNSOverTLS/ { tls = "no" }
    /\+DNSOverTLS/ { tls = "yes" }
    /DNSOverTLS=opportunistic/ { tls = "opportunistic" }
    /^ *(Current )?DNS Servers?: *[^ ]/ { servers = 1 }
    END { close_section(); print mode, worst }'
}

_sec_dns_linux() {
  local mode tls servers
  read -r mode tls <<<"$(_sec_resolved)" || true
  servers="$(awk '$1 == "nameserver" { out = out sep $2; sep = " " } END { print out }' "${DOT_ETC:-/etc}/resolv.conf" 2>/dev/null || true)"
  _sec_value resolved "${mode:-unknown}"
  _sec_value dns_over_tls "${tls:-unknown}"
  _sec_value servers "${servers:-unknown}"
  # 127.0.0.53 is systemd-resolved itself, whoever wrote resolv.conf.
  case "$mode $servers" in "none "*) ;; *" 127.0.0.5"[34]*) mode=stub ;; esac
  case "$mode:$tls" in
    stub:yes | static:yes) _sec_is pass "systemd-resolved asks over TLS only" ;;
    stub:opportunistic | static:opportunistic) _sec_is fail "systemd-resolved tries TLS, and falls back to plain DNS" ;;
    stub:no | static:no) _sec_is fail "systemd-resolved asks in plain DNS" ;;
    stub:* | static:*) _sec_is unknown "systemd-resolved did not say whether it uses TLS" ;;
    *) _sec_dns_servers "$servers" ;;
  esac
}

# _sec_dns_servers SERVERS: resolv.conf's servers are asked in plain DNS; what
# a resolver on this machine does with the question cannot be seen from here.
_sec_dns_servers() {
  case " $1" in
    " ") _sec_is unknown "no name server in ${DOT_ETC:-/etc}/resolv.conf" ;;
    " 127."* | " ::1"*) _sec_is unknown "a resolver on this machine (${1%% *}) answers; whether it encrypts is its own setting" ;;
    *) _sec_is fail "programs ask ${1%% *} in plain DNS" ;;
  esac
}

# --- lock and usb: GNOME's settings, or macOS's --------------------------------

# _sec_gnome: false, with the reason, when GNOME's settings decide nothing
# here: gsettings answers with defaults on any desktop.
_sec_gnome() {
  if ! command -v gsettings >/dev/null 2>&1; then
    _sec_is unknown "gsettings is not installed"
    return 1
  fi
  case ":${XDG_CURRENT_DESKTOP:-}:" in
    *:GNOME:* | *:Unity:*) return 0 ;;
    ::) _sec_is unknown "no desktop session here to ask" ;;
    *) _sec_is unknown "dot reads GNOME's settings, and this desktop is ${XDG_CURRENT_DESKTOP}" ;;
  esac
  return 1
}

# _sec_gsetting SCHEMA KEY: the bare value (uint32 300 is 300), kept too.
_sec_gsetting() {
  _SEC_GOT="$(_sec_ask gsettings get "$1" "$2")"
  _SEC_GOT="${_SEC_GOT##* }"
  _sec_value "$2" "${_SEC_GOT:-unknown}"
}

_sec_lock_linux() {
  local locks idle delay
  _sec_gnome || return 0
  _sec_gsetting org.gnome.desktop.screensaver lock-enabled && locks="$_SEC_GOT"
  _sec_gsetting org.gnome.desktop.session idle-delay && idle="$_SEC_GOT"
  _sec_gsetting org.gnome.desktop.screensaver lock-delay && delay="$_SEC_GOT"
  _sec_lock_judge "$locks" "$idle" "$delay"
}

# _sec_lock_judge LOCKS IDLE DELAY: as strict as `dot security lock apply`:
# locked at once when the screen blanks, within five minutes.
_sec_lock_judge() {
  if [[ "$1" == false ]]; then
    _sec_is fail "the screen does not lock by itself"
  elif [[ "$1" != true || ! "$2" =~ ^[0-9]+$ || ! "$3" =~ ^[0-9]+$ ]]; then
    _sec_is unknown "the lock settings could not be read"
  elif (($2 == 0)); then
    _sec_is fail "the screen never blanks, so it never locks"
  elif (($2 + $3 > 300)); then
    _sec_is fail "the screen locks after $(($2 + $3)) seconds; 300 or less is what apply sets"
  else
    _sec_is pass "the screen locks after $(($2 + $3)) seconds"
  fi
}

# macOS has ignored com.apple.screensaver askForPassword since 10.13;
# sysadminctl says what holds, on stderr.
_sec_lock_macos() {
  local lock idle delay=""
  lock="$(command -v sysadminctl >/dev/null 2>&1 && dot_bounded 5 sysadminctl -screenLock status 2>&1 </dev/null || true)"
  idle="$(_sec_ask defaults -currentHost read com.apple.screensaver idleTime)"
  _sec_value screen_lock "${lock##*] }"
  _sec_value idle_time "${idle:-unset}"
  case "$lock" in
    *"screenLock is off"*) _sec_is fail "macOS does not ask for the password after the screen saver" && return 0 ;;
    *immediate*) delay=0 ;;
    *"delay is "[0-9]*) delay="${lock##*delay is }" delay="${delay%% *}" delay="${delay%%.*}" ;;
  esac
  if [[ -z "$delay" ]]; then
    _sec_is unknown "macOS did not say whether the screen locks"
  elif [[ -z "$idle" ]]; then
    _sec_is unknown "the password is asked for $delay seconds after the screen saver starts, whose time is macOS's default"
  else
    _sec_lock_judge true "$idle" "$delay"
  fi
}

_sec_usb_linux() {
  local mounts opens
  _sec_gnome || return 0
  _sec_gsetting org.gnome.desktop.media-handling automount && mounts="$_SEC_GOT"
  _sec_gsetting org.gnome.desktop.media-handling automount-open && opens="$_SEC_GOT"
  case "$mounts:$opens" in
    false:false) _sec_is pass "removable media are not mounted or opened by themselves" ;;
    true:* | *:true) _sec_is fail "removable media are mounted or opened as soon as they are plugged in" ;;
    *) _sec_is unknown "the automount settings could not be read" ;;
  esac
}

_sec_usb_macos() {
  _sec_is unknown "macOS mounts external disks and has no setting for it that a command can read"
}

# --- disk --------------------------------------------------------------------

_sec_disk_macos() {
  local state
  state="$(_sec_ask fdesetup status)"
  _sec_value filevault "${state%%$'\n'*}"
  case "$state" in
    *"FileVault is On"*) _sec_is pass "FileVault is on" ;;
    *"FileVault is Off"*) _sec_is fail "FileVault is off" ;;
    *) _sec_is unknown "fdesetup did not say whether FileVault is on" ;;
  esac
}

# _sec_encrypted PATH: yes, no or unknown: whether a crypt device lies below
# the file system PATH is on. A LUKS stick plugged in says nothing about it.
_sec_encrypted() {
  local source layers
  source="$(_sec_ask findmnt -nvo SOURCE -T "$1")"
  source="${source%%$'\n'*}"
  [[ "$source" == /dev/* ]] || {
    printf 'unknown'
    return 0
  }
  layers="$(_sec_ask lsblk -nso TYPE "$source")"
  case "$layers" in
    *crypt*) printf 'yes' ;;
    *disk* | *part*) printf 'no' ;;
    *) printf 'unknown' ;;
  esac
}

_sec_disk_linux() {
  local root home
  root="$(_sec_encrypted /)"
  home="$(_sec_encrypted "$HOME")"
  _sec_value system "$root"
  _sec_value home "$home"
  case "$root:$home" in
    yes:yes) _sec_is pass "the system and your home are on an encrypted disk" ;;
    no:yes) _sec_is fail "your home is encrypted, the system is not" ;;
    *:no) _sec_is fail "your home is not on an encrypted disk" ;;
    *) _sec_is unknown "the disk below the file systems could not be read" ;;
  esac
  if [[ "$SEC_STATUS" != pass ]] && [[ "$(dot_platform_id)" == wsl ]]; then
    _sec_is unknown "this disk is a file on Windows; BitLocker decides, and Windows has to be asked"
  fi
}
