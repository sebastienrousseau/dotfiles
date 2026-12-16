#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Verify local commands make zero unexpected network egress calls (P2.15).
# Uses stubbed egress binaries (curl, wget, nc, ssh, scp) with a spy log, and
# wraps in `unshare -rn` when --netns is requested on Linux.
set -euo pipefail

NETNS=0
CMD=""

usage() {
  printf 'Usage: check-egress-isolation.sh [--netns] --cmd "<command>"\n'
}

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --netns)
        NETNS=1
        shift
        ;;
      --cmd)
        CMD="${2:-}"
        shift 2
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        printf 'check-egress-isolation: unknown option: %s\n' "$1" >&2
        exit 2
        ;;
    esac
  done
}

_install_egress_stubs() {
  local stub_dir="$1" spy="$2" tool
  mkdir -p "$stub_dir"
  for tool in curl wget nc ssh scp; do
    cat >"$stub_dir/$tool" <<SH
#!/usr/bin/env bash
printf '%s %s\n' "$tool" "\$*" >>"$spy"
exit 99
SH
    chmod 0755 "$stub_dir/$tool"
  done
}

main() {
  _parse_args "$@"
  if [[ -z "$CMD" ]]; then
    printf 'check-egress-isolation: --cmd is required\n' >&2
    exit 2
  fi
  local work spy
  work="$(mktemp -d "${TMPDIR:-/tmp}/egress-check.XXXXXX")"
  trap 'rm -rf "${work:-}"' EXIT
  spy="$work/egress.log"
  : >"$spy"
  _install_egress_stubs "$work/stubs" "$spy"

  local rc=0
  if [[ "$NETNS" -eq 1 ]] && command -v unshare >/dev/null 2>&1; then
    PATH="$work/stubs:$PATH" unshare -rn bash -c "$CMD" >/dev/null 2>&1 || rc=$?
  else
    PATH="$work/stubs:$PATH" bash -c "$CMD" >/dev/null 2>&1 || rc=$?
  fi

  if [[ -s "$spy" ]]; then
    printf 'check-egress-isolation: FAIL — unexpected egress detected:\n' >&2
    cat "$spy" >&2
    exit 1
  fi
  if [[ "$rc" -ne 0 ]]; then
    printf 'check-egress-isolation: command exited %d\n' "$rc" >&2
    exit 1
  fi
  printf 'check-egress-isolation: OK (0 egress calls)\n'
}

main "$@"
