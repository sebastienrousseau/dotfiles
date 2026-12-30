#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# defaults/run_onchange_after_fonts.sh.tmpl offers FiraCode Nerd Font when run
# interactively with gum and no Nerd Font is installed. Declining the gum
# prompt ("No", exit 1) must exit 0 rather than failing chezmoi apply, and a
# run with stdin closed (e.g. chezmoi apply --no-tty) must not prompt at all.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHEZMOI_BIN="$(command -v chezmoi || true)"
if [[ -z "$CHEZMOI_BIN" ]] || ! command -v python3 >/dev/null 2>&1; then
  test_start "after_fonts_requires_chezmoi_and_python3"
  test_skip "chezmoi or python3 is not installed"
  print_summary
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/after-fonts.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/home"
RENDERED="$WORK/fonts.sh"

env -i HOME="$WORK/home" PATH="/usr/bin:/bin" "$CHEZMOI_BIN" \
  --config /dev/null --config-format toml --source "$REPO_ROOT" \
  --destination "$WORK/home" --cache "$WORK/cache" \
  --persistent-state "$WORK/state.boltdb" \
  execute-template <"$REPO_ROOT/defaults/run_onchange_after_fonts.sh.tmpl" >"$RENDERED"
chmod +x "$RENDERED"

cat >"$WORK/bin/gum" <<'STUB'
#!/usr/bin/env bash
echo "gum $1" >>"$GUM_CALLS"
if [[ "$1" == "confirm" ]]; then
  exit "${GUM_CONFIRM_RC:-1}"
fi
exit 0
STUB
cat >"$WORK/bin/fc-list" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${FC_LIST_OUT:-DejaVu Sans}"
# More fonts than a pipe holds, as many computers have.
[[ -z "${FC_LIST_LONG:-}" ]] || printf 'DejaVu Sans %s\n' {1..9000}
STUB
chmod +x "$WORK/bin/gum" "$WORK/bin/fc-list"

# run_pty <stdin_mode:pty|devnull> [VAR=value...]: run $RENDERED with stdout
# attached to a pseudo-terminal so `[ -t 1 ]` is true.
run_pty() {
  local mode="$1"
  shift
  : >"$WORK/calls"
  env "$@" GUM_CALLS="$WORK/calls" DOTFILES_SOURCE_DIR="$REPO_ROOT" \
    HOME="$WORK/home" PATH="$WORK/bin:/usr/bin:/bin" \
    python3 - "$mode" "$RENDERED" <<'PY'
import os, pty, subprocess, sys
mode, script = sys.argv[1], sys.argv[2]
master, slave = pty.openpty()
stdin_fd = slave if mode == "pty" else os.open(os.devnull, os.O_RDONLY)
proc = subprocess.Popen([ "bash", script ], stdin=stdin_fd, stdout=slave, stderr=slave, close_fds=True)
os.close(slave)
if stdin_fd != slave and mode != "pty":
    os.close(stdin_fd)
while True:
    try:
        data = os.read(master, 4096)
        if not data:
            break
    except OSError:
        break
os.close(master)
sys.exit(proc.wait())
PY
}

test_start "declining_font_install_exits_zero"
rc=0
run_pty pty GUM_CONFIRM_RC=1 || rc=$?
assert_equals "0" "$rc" "answering No to gum confirm exits 0 instead of failing chezmoi apply"
assert_contains "gum confirm" "$(cat "$WORK/calls")" "the interactive prompt ran"

test_start "a_font_among_thousands_is_found"
rc=0
run_pty pty FC_LIST_OUT="FiraCode Nerd Font" FC_LIST_LONG=1 || rc=$?
assert_equals "0" "$rc" "the run ends well"
assert_not_contains "gum confirm" "$(cat "$WORK/calls")" "nobody is asked to install what is there"

test_start "closed_stdin_skips_font_prompt"
rc=0
run_pty devnull GUM_CONFIRM_RC=1 || rc=$?
assert_equals "0" "$rc" "closed stdin exits 0"
assert_not_contains "gum confirm" "$(cat "$WORK/calls")" "no interactive prompt when stdin is not a TTY"

print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
