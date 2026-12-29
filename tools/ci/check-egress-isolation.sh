#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Fail when a command contacts a host it may not (P2.15). With --netns
# (Linux) it runs in a network of its own that goes nowhere, and every name
# looked up and every TCP or UDP destination is recorded, whatever program
# made it (egress_record.py); --allow names the hosts it may contact.
# Without, stand-ins for curl, wget, nc, ssh and scp report being run, and
# any other program goes unseen: use it only where --netns cannot run.
set -euo pipefail

NETNS=0
ALLOW=()
CMD=""

usage() {
  printf 'Usage: check-egress-isolation.sh [--netns [--allow HOST[:PORT]]...] --cmd "<command>"\n'
}

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --netns)
        NETNS=1
        shift
        ;;
      --allow)
        ALLOW+=(--allow "${2:-}")
        shift 2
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

# _run_netns: the command in a network of its own. Never without one: a
# machine that cannot make it is an error, not a pass.
_run_netns() {
  local dir
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  unshare -rnmpf --mount-proc --kill-child true || {
    printf 'check-egress-isolation: --netns needs Linux with user namespaces\n' >&2
    exit 2
  }
  exec unshare -rnmpf --mount-proc --kill-child \
    python3 "$dir/egress_record.py" ${ALLOW[@]+"${ALLOW[@]}"} -- bash -c "$CMD"
}

main() {
  _parse_args "$@"
  if [[ -z "$CMD" ]]; then
    printf 'check-egress-isolation: --cmd is required\n' >&2
    exit 2
  fi
  [[ "$NETNS" -eq 0 ]] || _run_netns
  if [[ ${#ALLOW[@]} -gt 0 ]]; then
    printf 'check-egress-isolation: --allow needs --netns\n' >&2
    exit 2
  fi
  local spy
  # work is global: the EXIT trap runs after main has returned.
  work="$(mktemp -d "${TMPDIR:-/tmp}/egress-check.XXXXXX")"
  trap 'rm -rf "${work:?}"' EXIT
  spy="$work/egress.log"
  : >"$spy"
  _install_egress_stubs "$work/stubs" "$spy"

  local rc=0
  PATH="$work/stubs:$PATH" bash -c "$CMD" >/dev/null 2>&1 || rc=$?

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
