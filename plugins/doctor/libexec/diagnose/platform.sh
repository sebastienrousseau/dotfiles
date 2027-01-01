#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by doctor.sh; inherits set -euo pipefail
# Platform section of dot doctor: OS/hardware detection, WSL, the
# platform block. Sourced by plugins/doctor/libexec/diagnose.sh; uses its helpers
# and globals (_ok/_warn, _os_name, _arch, ...).

# --- Platform ---
_doctor_platform() {
  _section "Platform"

  _os_name="$(uname -s)"
  _kernel="$(uname -sr)"
  _arch="$(uname -m)"
  _user="$(whoami 2>/dev/null || echo "${USER:-unknown}")"
  _hostname_val="$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo "unknown")"

  # Shell version
  _shell_name="${SHELL##*/}"
  _shell_ver="$("$SHELL" --version 2>&1 | head -1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)"
  _shell="${_shell_name}${_shell_ver:+ $_shell_ver}"

  # Terminal
  _terminal="${TERM_PROGRAM:-${TERM:-unknown}}"

  # Uptime (portable)
  if uptime -p >/dev/null 2>&1; then
    _uptime="$(uptime -p 2>/dev/null | sed 's/^up //')"
  else
    _uptime="$(uptime 2>/dev/null | sed -E 's/^.* up ([^,]+(, [^,]+){0,2}), [0-9]+ users?.*$/\1/' || true)"
  fi
}

# _doctor_mac_memory: the GiB in active pages. A page has 16384 bytes on Apple
# silicon and 4096 on Intel; vm_stat says.
_doctor_mac_memory() {
  vm_stat 2>/dev/null | awk '/page size of/ { size = $8 } /Pages active/ { used = $3 }
    END { printf "%.2f", used * (size ? size : 4096) / 1073741824 }' || true
}

# _doctor_mac_packages: what Homebrew installed. One that is not there, or that
# fails, must not end the whole report (set -e, pipefail).
_doctor_mac_packages() {
  command -v brew >/dev/null 2>&1 || { echo "n/a" && return; }
  printf '%s (brew)' "$(brew list --formula 2>/dev/null | wc -l | tr -d ' ')"
}

# _doctor_login_bash: a bash that logs in reads the first of these files alone.
# Installers make one, and ~/.profile, with our PATH, is then never read.
_doctor_login_bash() {
  local file
  for file in "$HOME/.bash_profile" "$HOME/.bash_login"; do
    [[ -r "$file" ]] || continue
    grep -qE '^[^#]*\.(profile|bashrc)' "$file" ||
      _warn "login bash" "$(pretty_path "$file") hides ~/.profile, so a new bash may not find dot; add this line to it: . ~/.profile"
    return 0
  done
}

# _doctor_data_version FILE: the version of the dotfiles in their settings.
_doctor_data_version() {
  local version=""
  _dot_version_in "$1" '^dotfiles_version[[:space:]]*=[[:space:]]*"([0-9][0-9.]*)"'
  printf '%s' "$version"
}

# _doctor_source_version: the program comes from mise or a package, and the
# files of the home from the source that chezmoi names. A source that stays
# behind, as one with changes of the person's own, gives old files to a new
# program.
_doctor_source_version() {
  local tree program source
  tree="$(dot_chezmoi_tree)" || return 0
  program="$(_doctor_data_version "$_DOT_SOURCE_DATA")"
  source="$(_doctor_data_version "$tree/defaults/.chezmoidata.toml")"
  [[ -n "$program" && -n "$source" ]] || return 0
  if [[ "$program" == "$source" ]]; then
    _ok "versions" "dot and its files are both $program"
  else
    _warn "versions" "dot is $program, but your files come from $source in $(pretty_path "$tree"); dot config update brings them together"
  fi
}

# --- OS-specific detection ---
# macOS: model, CPU, GPU, memory, display, packages
_doctor_detect_macos() {
  # macOS
  _os="macOS $(sw_vers -productVersion 2>/dev/null || echo "unknown")"
  _host="$(/usr/sbin/system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Model Name/{print $2}' || sysctl -n hw.model 2>/dev/null || echo "Mac")"
  _cpu="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo "$_arch")"
  _cpu_cores="$(sysctl -n hw.ncpu 2>/dev/null || echo "?")"
  _gpu="$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model|Chip/{print $2; exit}' || echo "n/a")"
  _mem_total="$(sysctl -n hw.memsize 2>/dev/null || echo 0)"
  _mem_total_gb="$(awk "BEGIN{printf \"%.2f\", ${_mem_total}/1073741824}")"
  _mem_used_gb="$(_doctor_mac_memory)"
  _mem="${_mem_used_gb} GiB / ${_mem_total_gb} GiB"
  _resolution="$(system_profiler SPDisplaysDataType 2>/dev/null | awk '/Resolution/{gsub(/^ +/,""); print; exit}' | sed 's/Resolution: //' || echo "n/a")"
  _packages="$(_doctor_mac_packages)"
  _de="Aqua"
}

# Linux (Debian, Ubuntu, Arch, Fedora, RHEL, ...) via os-release, /sys and /proc
# CPU model and core count (lscpu, else /proc/cpuinfo)
_doctor_linux_cpu() {
  if command -v lscpu >/dev/null 2>&1; then
    _cpu="$(lscpu | awk -F': +' '/Model name/{print $2}')"
    _cpu_cores="$(lscpu | awk -F': +' '/^CPU\(s\):/{print $2}')"
  else
    _cpu="$(grep -m1 'model name' "$proc_root/cpuinfo" 2>/dev/null | cut -d: -f2 | sed 's/^ //' || uname -p)"
    _cpu_cores="$(grep -c '^processor' "$proc_root/cpuinfo" 2>/dev/null || echo "?")"
  fi
}

# First display controller from lspci
_doctor_linux_gpu() {
  if command -v lspci >/dev/null 2>&1; then
    # Headless hosts (VMs, containers, CI runners) expose no display
    # controller, so `grep` exits 1 and — under `set -euo pipefail` —
    # would abort the whole report mid-section. Absorb the miss.
    _gpu="$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | head -1 | sed 's/.*: //' || true)"
    _gpu="${_gpu:-n/a}"
  else
    _gpu="n/a"
  fi
}

# Used / total memory (free, else /proc/meminfo)
_doctor_linux_memory() {
  if command -v free >/dev/null 2>&1; then
    _mem="$(free -b | awk '/Mem:/{printf "%.2f GiB / %.2f GiB", $3/1073741824, $2/1073741824}')"
  elif [[ -r "$proc_root/meminfo" ]]; then
    _mem_total_kb="$(awk '/MemTotal/{print $2}' "$proc_root/meminfo")"
    _mem_avail_kb="$(awk '/MemAvailable/{print $2}' "$proc_root/meminfo")"
    _mem_used_kb=$((_mem_total_kb - _mem_avail_kb))
    _mem="$(awk "BEGIN{printf \"%.2f GiB / %.2f GiB\", ${_mem_used_kb}/1048576, ${_mem_total_kb}/1048576}")"
  else
    _mem="n/a"
  fi
}

# Resolution (Wayland or X11)
_doctor_linux_resolution() {
  if command -v wlr-randr >/dev/null 2>&1; then
    _resolution="$(wlr-randr 2>/dev/null | awk '/current/{print $1; exit}' || echo "n/a")"
  elif command -v xrandr >/dev/null 2>&1; then
    _resolution="$(xrandr 2>/dev/null | awk '/\*/{print $1; exit}' || echo "n/a")"
  elif command -v xdpyinfo >/dev/null 2>&1; then
    _resolution="$(xdpyinfo 2>/dev/null | awk '/dimensions/{print $2}' || echo "n/a")"
  else
    _resolution="n/a"
  fi
}

# Installed package count (dpkg, rpm or pacman). One that cannot read its
# database, as in a container, counts nothing and must not end the report.
_doctor_linux_packages() {
  _pkg_count=0
  _pkg_mgr="pkg"
  if command -v dpkg >/dev/null 2>&1; then
    _pkg_count="$({ dpkg --get-selections 2>/dev/null || true; } | wc -l | tr -d ' ')"
    _pkg_mgr="dpkg"
  elif command -v rpm >/dev/null 2>&1; then
    _pkg_count="$({ rpm -qa 2>/dev/null || true; } | wc -l | tr -d ' ')"
    _pkg_mgr="rpm"
  elif command -v pacman >/dev/null 2>&1; then
    _pkg_count="$({ pacman -Q 2>/dev/null || true; } | wc -l | tr -d ' ')"
    _pkg_mgr="pacman"
  fi
  _packages="${_pkg_count} (${_pkg_mgr})"
}

# _doctor_os_name FILE: the name in an os-release file, read and never run.
_doctor_os_name() {
  local key value name="" id=""
  while IFS='=' read -r key value || [[ -n "$key" ]]; do
    value="${value#[\"\']}" value="${value%[\"\']}"
    case "$key" in
      PRETTY_NAME) name="$value" ;;
      ID) id="$value" ;;
    esac
  done <"$1"
  printf '%s' "${name:-$id}"
}

_doctor_detect_linux() {
  # Linux (Debian, Ubuntu, Arch, Fedora, RHEL, etc.)
  # The file is chosen at runtime (DOT_DOCTOR_OS_RELEASE in tests).
  _os="$(_doctor_os_name "$os_release_file")"

  _host="$(cat "$sys_root/devices/virtual/dmi/id/product_name" 2>/dev/null || cat "$sys_root/firmware/devicetree/base/model" 2>/dev/null || echo "Linux")"

  _doctor_linux_cpu
  _doctor_linux_gpu
  _doctor_linux_memory
  _doctor_linux_resolution
  _doctor_linux_packages

  _de="${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-n/a}}"
}

# Unknown OS: what uname can tell
_doctor_detect_other() {
  # Fallback (unknown OS)
  _os="$(uname -sr)"
  _host="unknown"
  _cpu="$(uname -p 2>/dev/null || echo "unknown")"
  _cpu_cores="?"
  _gpu="n/a"
  _mem="n/a"
  _resolution="n/a"
  _packages="n/a"
  _de="n/a"
}

# WSL detection and overrides
_doctor_detect_wsl() {
  _wsl=""
  if [[ -f "$proc_root/version" ]] && grep -qi microsoft "$proc_root/version" 2>/dev/null; then
    _wsl="yes"
    _os="${_os} (WSL)"
    _de="Windows Desktop (WSL)"
    _terminal="${TERM_PROGRAM:-Windows Terminal}"
  fi
}

# The neofetch-style platform block
_doctor_print_platform() {
  local _C="$BOLD" _W="$BOLD" _N="$NORMAL" _D="$GRAY"

  printf '\n'
  printf '  %b%s%b@%b%s%b\n' "$_C" "$_user" "$_N" "$_C" "$_hostname_val" "$_N"
  printf '  %b%s%b\n' "$_D" "$(printf '%*s' "$((${#_user} + 1 + ${#_hostname_val}))" '' | tr ' ' '-')" "$_N"
  printf '  %bOS:%b         %s\n' "$_W" "$_N" "$_os"
  printf '  %bHost:%b       %s\n' "$_W" "$_N" "$_host"
  printf '  %bKernel:%b     %s\n' "$_W" "$_N" "$_kernel"
  printf '  %bUptime:%b     %s\n' "$_W" "$_N" "${_uptime:-n/a}"
  printf '  %bPackages:%b   %s\n' "$_W" "$_N" "$_packages"
  printf '  %bShell:%b      %s\n' "$_W" "$_N" "$_shell"
  printf '  %bResolution:%b %s\n' "$_W" "$_N" "$_resolution"
  printf '  %bDE:%b         %s\n' "$_W" "$_N" "$_de"
  printf '  %bTerminal:%b   %s\n' "$_W" "$_N" "$_terminal"
  printf '  %bCPU:%b        %s (%s)\n' "$_W" "$_N" "$_cpu" "$_cpu_cores"
  printf '  %bGPU:%b        %s\n' "$_W" "$_N" "${_gpu:-n/a}"
  printf '  %bMemory:%b     %s\n' "$_W" "$_N" "$_mem"
  printf '  %bArch:%b       %s\n' "$_W" "$_N" "$_arch"
}

# WSL-only checks
_doctor_check_wsl() {
  echo ""
  if command -v wslpath >/dev/null 2>&1; then
    _ok "WSL bridge" "wslpath available"
  else
    _warn "WSL bridge" "wslpath missing"
  fi
  if [[ "$PWD" == /mnt/* ]]; then
    _warn "WSL filesystem" "/mnt causes IO latency"
  else
    _ok "WSL filesystem" "native"
  fi
}

_doctor_os_specific_detection() {
  _os="" _host="" _cpu="" _cpu_cores="" _gpu="" _mem="" _resolution="" _packages="" _de=""
  os_release_file="${DOT_DOCTOR_OS_RELEASE:-/etc/os-release}"
  proc_root="${DOT_DOCTOR_PROC_ROOT:-/proc}"
  sys_root="${DOT_DOCTOR_SYS_ROOT:-/sys}"

  if [[ "$_os_name" == "Darwin" ]]; then
    _doctor_detect_macos
  elif [[ -r "$os_release_file" ]]; then
    _doctor_detect_linux
  else
    _doctor_detect_other
  fi
  _doctor_detect_wsl
  _doctor_print_platform
  if [[ -n "$_wsl" ]]; then
    _doctor_check_wsl
  fi
}

# _doctor_icloud_links: on macOS, the counts `dot system icloud status`
# reports (WP-I1). A folder that could be linked, or one the hook failed on,
# is a warning; one holding files, or still syncing down, is not.
# Without a chezmoi source (status exits 3) there is no row.
# DOT_DOCTOR_OS and DOT_DOCTOR_ICLOUD stand in for uname and the script.
_doctor_icloud_status() {
  if [[ -n "${DOT_DOCTOR_ICLOUD:-}" ]]; then
    bash "$DOT_DOCTOR_ICLOUD" status
  else
    dot_ask system icloud status
  fi
}
_doctor_icloud_links() {
  local out last rc=0
  [[ "${DOT_DOCTOR_OS:-$(uname -s)}" == Darwin ]] || return 0
  out="$(_doctor_icloud_status 2>&1)" || rc=$?
  # 3: no chezmoi source yet, so no links to report; chezmoi's own rows say so.
  [[ "$rc" != 3 ]] || return 0
  if [[ "$rc" != 0 ]]; then
    _warn "iCloud links" "dot system icloud status failed: $(printf '%s\n' "$out" | tail -n 1)"
    return 0
  fi
  last="$(printf '%s\n' "$out" | tail -n 1)"
  case "$last" in
    "iCloud links: "*) _ok "iCloud links" "${last#iCloud links: }" ;;
    *" errors") _warn "iCloud links" "$last; see ~/.local/state/dot/system/icloud-symlinks.log" ;;
    *" 0 unlinked,"*)
      [[ "$last" == *" 0 synced by macOS"* ]] || last="$last (its Desktop & Documents sync owns them)"
      _ok "iCloud links" "$last"
      ;;
    *) _warn "iCloud links" "$last; link it: dot system icloud apply" ;;
  esac
}
