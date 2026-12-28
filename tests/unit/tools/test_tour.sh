#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The interactive tour, on a pseudo-terminal with a stub gum: every slide,
# leaving at any question, what the last menu runs, and what it says where
# it cannot run.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

TOUR="$REPO_ROOT/defaults/dot_local/bin/executable_tour"
PY3="$(command -v python3 || true)"
WORK="$(mktemp -d -t dot-tour.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
HOST="$WORK/host"
STUBS="$WORK/stubs"
mkdir -p "$HOST" "$STUBS" "$WORK/snap"
for tool in bash head sed; do
  ln -s "$(type -P "$tool")" "$HOST/$tool"
done
printf '#!/bin/sh\necho "$SYSTEM"\n' >"$HOST/uname"
printf '#!/bin/sh\n' >"$WORK/snap/snap"
printf '#!/bin/sh\n' >"$STUBS/clear"
cat >"$STUBS/dot" <<EOF
#!/bin/sh
if [ "\$1" = version ]; then echo "  .dotfiles 1.2.3 (stub)"; else echo "dot \$*" >>"$WORK/calls"; fi
EOF
# gum: style prints its text; confirm is a no at question number \$STOP;
# choose answers \$CHOICE.
cat >"$STUBS/gum" <<EOF
#!/usr/bin/env bash
case "\$1" in
  style) printf '%s\n' "\$@" ;;
  confirm)
    echo "\$2" >>"$WORK/questions"
    count=0
    while read -r _; do count=\$((count + 1)); done <"$WORK/questions"
    [[ "\$count" != "\${STOP:-}" ]]
    ;;
  choose) echo "\$CHOICE" ;;
esac
EOF
chmod +x "$HOST/uname" "$WORK/snap/snap" "$STUBS/clear" "$STUBS/dot" "$STUBS/gum"

# tour STOP CHOICE: run it on a terminal; sets OUT, RC, ASKED and CALLS.
tour() {
  : >"$WORK/questions"
  : >"$WORK/calls"
  RC=0
  OUT="$(PATH="$STUBS:$HOST" STOP="$1" CHOICE="$2" "$PY3" -c \
    'import pty, sys; sys.exit(pty.spawn(sys.argv[1:]) >> 8)' bash "$TOUR" </dev/null)" || RC=$?
  ASKED="$(grep -c . "$WORK/questions")"
  CALLS="$(cat "$WORK/calls")"
}

test_start "without_gum_it_says_how_to_install_it"
for case in "Darwin::brew install gum" "Linux:$WORK/snap:sudo snap install gum --classic" \
  "Linux::go install github.com/charmbracelet/gum@latest" "FreeBSD::https://github.com/charmbracelet/gum"; do
  rest="${case#*:}"
  RC=0
  OUT="$(SYSTEM="${case%%:*}" PATH="$HOST:${rest%%:*}" bash "$TOUR" 2>&1)" || RC=$?
  assert_equals "1" "$RC" "${case%%:*} exits 1"
  assert_contains "${rest#*:}" "$OUT" "with the command for that system"
done

test_start "without_a_terminal_it_refuses"
RC=0
OUT="$(PATH="$STUBS:$HOST" bash "$TOUR" 2>&1)" || RC=$?
assert_equals "1:Error: This interactive tour requires a TTY." "$RC:$OUT" "says why"

if [[ -z "$PY3" ]]; then
  echo "  (skip) the slides: python3 not available for a pseudo-terminal"
  print_summary
  exit
fi

test_start "the_whole_tour"
tour "" Exit
assert_equals "0" "$RC" "exits 0"
assert_contains "v1.2.3 · Infrastructure" "$OUT" "the banner has the installed version"
for title in "Shell & configuration" "Check health" "Secrets (age)" "Security (opt" "Themes & UX" \
  "Projects & sandbox" "Linting & Performance" "all set!"; do
  assert_contains "$title" "$OUT" "slide: $title"
done
assert_empty "$CALLS" "Exit runs nothing"

test_start "every_question_can_end_it"
total="$ASKED"
stop=1
while [[ "$stop" -le "$total" ]]; do
  tour "$stop" Exit
  assert_equals "0:$stop" "$RC:$ASKED" "a no at question $stop leaves with 0"
  stop=$((stop + 1))
done

test_start "the_last_menu_runs_the_choice"
tour "" "Run dot doctor"
assert_equals "dot doctor" "$CALLS" "the health checks"
tour "" "Run dot doctor perf measure"
assert_equals "dot doctor perf measure" "$CALLS" "the timing"
tour "" "Open docs"
assert_equals "dot help --readme" "$CALLS" "the docs"

print_summary
