#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Drill A1, the newcomer: on a fresh machine, run every command of the
# README's Install and Quick Start blocks, in order and as written, then
# `dot doctor --json`. Passes when that reports no failures and the whole
# drill took at most DRILL_BUDGET seconds (default 300, always: plan item
# P1.48). On 2026-12-28 it took 658 s on Ubuntu and 796 s on macOS, most of it
# compiling, or downloading twice, what mise installs ready-made. Nothing is
# added that the README does not show: no environment variable, no extra step.
# What the installer did not wait for, a slow download, then goes on in the
# background: it must end too, with `dot doctor` still reporting no failures.
#
#   tools/ci/drill-newcomer.sh            # run the drill (changes $HOME)
#   tools/ci/drill-newcomer.sh --print    # print the commands it would run
#   tools/ci/drill-newcomer.sh --judge ELAPSED <report.json   # the verdict
#   tools/ci/drill-newcomer.sh --await URL  # wait for a release's installer
#   tools/ci/drill-newcomer.sh --stages <drill.log  # time per stage, Markdown
#
# It runs only on a disposable machine, a CI runner or one where you set
# DRILL_DISPOSABLE=1: the README's installer applies the dotfiles to $HOME.
set -euo pipefail

# shellcheck source=../../lib/dot/provision-state.sh disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/dot/provision-state.sh"

README="${DRILL_README:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/README.md}"
BUDGET="${DRILL_BUDGET:-300}"

# readme_block HEADING: the first ```bash block under `## HEADING`.
readme_block() {
  awk -v heading="## $1" '
    $0 == heading { in_section = 1; next }
    in_section && /^## / { exit }
    in_section && !in_block && /^```bash[[:space:]]*$/ { in_block = 1; next }
    in_block && /^```[[:space:]]*$/ { exit }
    in_block { print }
  ' "$README"
}

drill_script() {
  local install quick
  install="$(readme_block Install)"
  quick="$(readme_block "Quick Start")"
  if [[ -z "$install" || -z "$quick" ]]; then
    echo "drill: README has no bash block under Install or Quick Start" >&2
    return 1
  fi
  install="$(local_installer "$install")" || return 1
  printf '%s\n%s\n' "$install" "$quick"
}

# local_installer INSTALL_BLOCK: with DRILL_INSTALLER set, the block with its
# download replaced by a copy of that file, and nothing else changed: the
# README's digest check still runs against it. The workflow sets it on a
# release pull request, or main before that release is published, whose
# README pins an installer not published yet. With DRILL_REPIN set too, the
# digest becomes that file's: to test a branch between releases, whose README
# still pins the last release's installer.
local_installer() {
  local swapped
  [[ -n "${DRILL_INSTALLER:-}" ]] || {
    printf '%s\n' "$1"
    return
  }
  swapped="$(printf '%s\n' "$1" | sed -E \
    "s#curl -fsSLo \"\\\$installer_dir/dotfiles-install\\.sh\" https://[^ ]+#cp \"$DRILL_INSTALLER\" \"\$installer_dir/dotfiles-install.sh\"#")"
  if [[ "$swapped" == "$1" ]]; then
    echo "drill: DRILL_INSTALLER is set but the Install block has no installer download to replace" >&2
    return 1
  fi
  if [[ -n "${DRILL_REPIN:-}" ]]; then
    swapped="$(printf '%s\n' "$swapped" | sed -E "s/[0-9a-f]{64}/$(sha256_of "$DRILL_INSTALLER")/")"
  fi
  printf '%s\n' "$swapped"
}

sha256_of() {
  { sha256sum "$1" 2>/dev/null || shasum -a 256 "$1"; } | awk '{print $1}'
}

# stages: read the drill's output on stdin; print how long each provisioning
# script took, slowest first, and the verdict. Scripts that ran beside each
# other overlap, so the times add up to more than the drill took.
stages() {
  local log
  log="$(cat)"
  printf '| Stage | Seconds | Result |\n|---|---:|---|\n'
  printf '%s\n' "$log" |
    sed -nE 's/.*← run_[a-z]+_([^ ]+)\.sh(\.tmpl)? \(rc=([0-9]+), ([0-9]+)s\).*/\4 \1 \3/p' |
    sort -rnu |
    awk '$1 > 0 { print "| " $2 " | " $1 " | " ($3 == 0 ? "ok" : "failed (" $3 ")") " |" }'
  printf '\n%s\n' "$(printf '%s\n' "$log" | grep '^drill: dot doctor' | tail -n 1)"
}

# no_failures: read `dot doctor --json` on stdin; fail, naming each one, when
# it reports failures. Leaves their number in $failures.
no_failures() {
  local report
  report="$(cat)"
  failures="$(printf '%s' "$report" | python3 -c 'import json,sys; print(json.load(sys.stdin)["failures"])')"
  [[ "$failures" != "0" ]] || return 0
  printf '%s' "$report" | python3 -c 'import json,sys
for r in json.load(sys.stdin).get("results", []):
    if str(r.get("status", "")).lower() in ("fail", "failed", "error"):
        print("  failed:", r.get("check") or r.get("name") or r, "-", r.get("message", ""))'
  return 1
}

# judge ELAPSED: read `dot doctor --json` on stdin; pass (exit 0) when it
# reports no failures and ELAPSED is within the budget.
judge() {
  local elapsed="$1" named failures rc=0
  # Not in $(...): it sets $failures.
  named="$(mktemp)"
  no_failures >"$named" || rc=1
  echo "drill: dot doctor --json reports $failures failure(s); ${elapsed}s of a ${BUDGET}s budget"
  cat "$named"
  rm -f "$named"
  ((rc == 0)) || return 1
  if ((elapsed > BUDGET)); then
    echo "drill: over the ${BUDGET}s budget" >&2
    return 1
  fi
  echo "drill: passed"
}

# finish: wait up to DRILL_FINISH seconds (default 1200) for what the setup
# went on installing in the background, show how each step ended, and ask the
# doctor again. Nothing to do when the setup had waited for everything.
finish() {
  local state failures from=$SECONDS
  state="$(provision_state_dir)"
  provision_running "$state" || return 0
  echo "drill: still installing in the background: $(provision_left "$state")"
  while provision_running "$state"; do
    if ((SECONDS - from >= ${DRILL_FINISH:-1200})); then
      echo "drill: not finished after $((SECONDS - from))s more: $(provision_left "$state")" >&2
      return 1
    fi
    sleep 2
  done
  grep '← run_' "$state/log" || true
  echo "drill: everything else took $((SECONDS - from))s more"
  doctor_report | no_failures || {
    echo "drill: dot doctor reports failures once everything is installed" >&2
    return 1
  }
}

# doctor_report: it exits 1 on a failure: go on, for the reader to name it.
doctor_report() {
  PATH="$HOME/.local/bin:$PATH" dot doctor --json || true
}

# await URL: succeed once URL answers, trying DRILL_AWAIT_TRIES times
# (default 30) DRILL_AWAIT_INTERVAL seconds apart (default 10). A published
# release starts the drill at once, while the packaging workflow uploads the
# installer about 20 s later.
await() {
  local url="$1" tries="${DRILL_AWAIT_TRIES:-90}" interval="${DRILL_AWAIT_INTERVAL:-10}" i
  for ((i = 1; i <= tries; i++)); do
    if curl -fsIL -o /dev/null "$url"; then
      echo "drill: $url is published"
      return 0
    fi
    ((i < tries)) && sleep "$interval"
  done
  echo "drill: $url is still not published after $tries tries ${interval}s apart" >&2
  return 1
}

case "${1:-}" in
  --await)
    await "${2:?usage: drill-newcomer.sh --await URL}"
    exit
    ;;
  --print)
    drill_script
    exit
    ;;
  --stages)
    stages
    exit
    ;;
  --judge)
    judge "${2:?usage: drill-newcomer.sh --judge ELAPSED <report.json}"
    exit
    ;;
  "") ;;
  *)
    echo "drill: unknown option: $1" >&2
    exit 2
    ;;
esac

if [[ "${GITHUB_ACTIONS:-}" != true && "${DRILL_DISPOSABLE:-}" != 1 ]]; then
  echo "drill: this installs the dotfiles into $HOME; on a machine you can throw away, set DRILL_DISPOSABLE=1" >&2
  exit 2
fi

# drill: run the README's commands, judge, and see the rest through.
drill() {
  local script start report verdict=0
  script="$(drill_script)"
  echo "drill: running the README's Install and Quick Start blocks:"
  printf '%s\n' "$script" | sed 's/^/  | /'
  start=$SECONDS
  # One shell, as a reader pasting both blocks into one terminal would use:
  # Install's $installer_dir and Quick Start's PATH carry over.
  bash -e -c "$script" </dev/null
  report="$(doctor_report)"
  printf '%s' "$report" | judge "$((SECONDS - start))" || verdict=1
  finish || verdict=1
  return "$verdict"
}
drill
