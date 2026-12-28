#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by linux.sh and macos.sh (`dot system settings apply`) and show.sh
# (`dot system settings show`); inherits set -euo pipefail. The settings dot
# manages, in one place, so that what is shown is what would be applied.

# tuning_linux PROFILE: "group|sysctl key|value" rows.
tuning_linux() {
  local swap cache dirty background
  case "$1" in
    laptop) swap=10 cache=50 dirty=15 background=5 ;;  # between RAM and battery
    desktop) swap=5 cache=50 dirty=20 background=5 ;;  # prefer RAM over swap
    server) swap=1 cache=100 dirty=10 background=3 ;; # hardly swap, for steady performance
    *) return 1 ;;
  esac
  # Watches for editors and file sync, and more open files.
  cat <<EOF
File system|fs.inotify.max_user_watches|524288
File system|fs.inotify.max_user_instances|512
File system|fs.file-max|2097152
Memory|vm.swappiness|$swap
Memory|vm.vfs_cache_pressure|$cache
Memory|vm.dirty_ratio|$dirty
Memory|vm.dirty_background_ratio|$background
EOF
  # Dead connections found in a minute rather than two hours, larger buffers
  # and queues, sockets reused sooner.
  cat <<'EOF'
Network|net.ipv4.tcp_keepalive_time|60
Network|net.ipv4.tcp_keepalive_intvl|10
Network|net.ipv4.tcp_keepalive_probes|6
Network|net.ipv4.tcp_fastopen|3
Network|net.core.rmem_max|16777216
Network|net.core.wmem_max|16777216
Network|net.ipv4.tcp_rmem|4096 87380 16777216
Network|net.ipv4.tcp_wmem|4096 65536 16777216
Network|net.core.somaxconn|4096
Network|net.core.netdev_max_backlog|4096
Network|net.ipv4.tcp_tw_reuse|1
Network|net.ipv4.tcp_fin_timeout|15
Security|net.ipv4.conf.all.accept_source_route|0
Security|net.ipv4.conf.default.accept_source_route|0
Security|net.ipv4.conf.all.accept_redirects|0
Security|net.ipv4.conf.default.accept_redirects|0
Security|net.ipv4.icmp_ignore_bogus_error_responses|1
Security|net.ipv4.tcp_syncookies|1
EOF
}

# tuning_macos: "program to restart|domain|key|type|value" rows.
tuning_macos() {
  cat <<'EOF'
Finder|-g|InitialKeyRepeat|int|15
Finder|-g|KeyRepeat|int|2
Finder|NSGlobalDomain|AppleShowAllExtensions|bool|true
Finder|com.apple.finder|FXPreferredViewStyle|string|Nlsv
Finder|com.apple.finder|ShowPathbar|bool|true
Finder|com.apple.finder|ShowStatusBar|bool|true
Finder|com.apple.finder|_FXSortFoldersFirst|bool|true
Dock|com.apple.dock|autohide-delay|float|0
Dock|com.apple.dock|autohide-time-modifier|float|0.2
EOF
}
