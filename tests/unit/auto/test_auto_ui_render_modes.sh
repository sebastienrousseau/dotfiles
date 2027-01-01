#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Behavioural tests for lib/dot/ui.sh in non-TTY (plain) mode: theme-file
# resolution, the DOT_UI_* colour export, the picker/confirm fallbacks and
# the table/steps guards. Every branch is driven through inputs — env
# toggles, stub exit codes and fixture files — never by editing the library.
#
# TTY-only branches live in test_auto_ui_tty_modes.sh and
# test_auto_ui_tty_steps.sh (they need a pseudo-terminal and are split out
# to keep each file well inside the coverage runner's per-file timeout).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

SCRIPT_FILE="$REPO_ROOT/lib/dot/ui.sh"
REAL_UNAME="$(command -v uname)"
# The bash running this file — pinned into every stub PATH below. macOS
# ships bash 3.2 at /bin/bash, which lacks the `exec {fd}>` redirection the
# pty helper needs, so a PATH-shadowed `bash` must be this interpreter.
REAL_BASH="${BASH:-$(command -v bash)}"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox
# Colour and picker scenarios control NO_COLOR explicitly.
unset NO_COLOR
STUB_BIN="$DOTFILES_COV_TMPDIR/bin"
WORK="$DOTFILES_COV_TMPDIR/work"
mkdir -p "$WORK"

test_start "script_exists"
assert_file_exists "$SCRIPT_FILE" "lib/dot/ui.sh must exist"

# ---------------------------------------------------------------------------
# Stubs. Each records its argv to $WORK/<name>.calls so tests can assert on
# what the library asked for. Behaviour is steered by *_RC env vars.
# ---------------------------------------------------------------------------
cat >"$STUB_BIN/gum" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS_DIR:?}/gum.calls"
case "${1:-}" in
  style) shift; while [[ "${1:-}" == --* ]]; do shift; done; printf 'gum-style:%s\n' "$*" ;;
  confirm) exit "${GUM_CONFIRM_RC:-0}" ;;
  table) cat; exit "${GUM_TABLE_RC:-0}" ;;
  choose) head -n 1 ;;
esac
exit 0
STUB
cat >"$STUB_BIN/dot-ui" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS_DIR:?}/dot-ui.calls"
case "${1:-}" in
  run) cat >"${STUB_CALLS_DIR}/dot-ui.events" ;;
  pick)
    input="$(cat)"
    if [[ "${DOT_UI_PICK_RC:-0}" == "0" ]]; then printf '%s\n' "$input" | head -n 1; fi
    exit "${DOT_UI_PICK_RC:-0}" ;;
  table) cat >"${STUB_CALLS_DIR}/dot-ui.table"; exit "${DOT_UI_TABLE_RC:-0}" ;;
esac
exit 0
STUB
cat >"$STUB_BIN/fzf" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS_DIR:?}/fzf.calls"
tail -n 1
STUB
cat >"$STUB_BIN/uname" <<STUB
#!/usr/bin/env bash
if [[ -n "\${FAKE_UNAME:-}" && "\${1:-}" == "-s" ]]; then echo "\$FAKE_UNAME"; exit 0; fi
exec "$REAL_UNAME" "\$@"
STUB
cat >"$STUB_BIN/gsettings" <<'STUB'
#!/usr/bin/env bash
[[ "${1:-}" == get ]] && printf "'%s'\n" "${FAKE_COLOR_SCHEME:-default}"
exit 0
STUB
cat >"$STUB_BIN/defaults" <<'STUB'
#!/usr/bin/env bash
[[ "${1:-}" == read ]] && printf '%s\n' "${FAKE_APPLE_STYLE:-Light}"
exit 0
STUB
chmod +x "$STUB_BIN"/gum "$STUB_BIN"/dot-ui "$STUB_BIN"/fzf "$STUB_BIN"/uname \
  "$STUB_BIN"/gsettings "$STUB_BIN"/defaults
export STUB_CALLS_DIR="$WORK"

# Palette fixture: the palette.v1 contract ui.sh takes dot-ui's colours from.
export XDG_CONFIG_HOME="$WORK/xdg"
mkdir -p "$XDG_CONFIG_HOME/dotfiles"
cat >"$XDG_CONFIG_HOME/dotfiles/palette.env" <<'ENV'
# palette.v1 fixture
DOT_PALETTE=palette.v1
THEME=bloom-dark
MODE=dark
ACCENT=#455c67
ERROR=#997d7a
WARNING=not-a-colour
FG=#f0f0f0
BG=#101010
EVIL=#123456
ENV
cat >"$STUB_BIN/chezmoi" <<STUB
#!/usr/bin/env bash
exit 0
STUB
chmod +x "$STUB_BIN/chezmoi"

# The host may have real gum / dot-ui / fzf installed. Pin PATH to the stub
# dir plus system dirs so no test can reach a real interactive binary. Two
# reduced variants drop the selector binaries so the fallback chains in
# ui_pick / ui_confirm can be reached.
ln -sf "$REAL_BASH" "$STUB_BIN/bash"
export PATH="$STUB_BIN:/usr/bin:/bin"
NOFZF_BIN="$WORK/nofzf-bin"
NOGUM_BIN="$WORK/nogum-bin"
mkdir -p "$NOFZF_BIN" "$NOGUM_BIN"
for s in gum dot-ui uname gsettings defaults chezmoi bash; do
  ln -sf "$STUB_BIN/$s" "$NOFZF_BIN/$s"
done
for s in uname gsettings defaults chezmoi bash; do
  ln -sf "$STUB_BIN/$s" "$NOGUM_BIN/$s"
done

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
# _pass / _fail — record a hand-rolled check in the framework counters.
_pass() {
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
}
_fail() {
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $1"
}

# in_ui <bash snippet> — source ui.sh fresh in a child bash and run the
# snippet; stdout is captured, xtrace (stderr) is passed through.
in_ui() {
  bash -c "set +e; source '$SCRIPT_FILE'; source '${SCRIPT_FILE%.sh}-steps.sh'; $1"
}

# tty_run <bash snippet> [stdin-text] — run the snippet with stdout AND
# stderr attached to a pseudo-terminal, so `[[ -t 1 ]]` / `[[ -t 2 ]]`
# branches fire. The typescript (what the terminal showed) is written to
# $TTY_OUT with CRs stripped; the snippet's exit status is returned.
#
# Two details keep this deterministic:
#   * xtrace goes to BASH_XTRACEFD (a file replayed on our stderr) so the
#     coverage aggregator still sees every traced line while fd 2 stays a
#     terminal for the `[[ -t 2 ]]` branches.
#   * script(1) stops relaying pty output once its own stdin reaches EOF,
#     so stdin is held open (after feeding any text) until the inner
#     script has written its exit status.
TTY_OUT="$WORK/tty.out"
tty_run() {
  local snippet="$1" stdin_text="${2:-}" inner trace rcfile rc
  inner="$WORK/tty_inner.sh"
  trace="$WORK/tty.trace"
  rcfile="$WORK/tty.rc"
  : >"$trace"
  rm -f "$rcfile"
  cat >"$inner" <<EOF
exec {__xfd}>>'$trace'
export BASH_XTRACEFD=\$__xfd
set +e
source '$SCRIPT_FILE'
$snippet
echo \$? >'$rcfile'
EOF
  {
    [[ -n "$stdin_text" ]] && printf '%s\n' "$stdin_text"
    local _i=0
    while [[ ! -f "$rcfile" && $_i -lt 400 ]]; do
      sleep 0.05
      _i=$((_i + 1))
    done
  } | if [[ "$("$REAL_UNAME" -s)" == Darwin ]]; then
    script -q "$TTY_OUT.raw" bash "$inner" >/dev/null 2>&1
  else
    script -qec "bash '$inner'" "$TTY_OUT.raw" >/dev/null 2>&1
  fi
  tr -d '\r' <"$TTY_OUT.raw" >"$TTY_OUT"
  cat "$trace" >&2
  rc="$(cat "$rcfile" 2>/dev/null || echo 255)"
  return "$rc"
}

_has_pty() { command -v script >/dev/null 2>&1; }

# ===========================================================================
# Section A — non-TTY behaviour with stubs (runs in-process, no pty needed)
# ===========================================================================

test_start "export_theme_colors_sets_dot_ui_env"
out="$(in_ui '_ui_export_theme_colors; _ui_export_theme_colors; echo "$DOT_UI_ACCENT $DOT_UI_ERROR $DOT_UI_FG $DOT_UI_BG $_UI_COLORS_EXPORTED"')"
assert_equals "#455c67 #997d7a #f0f0f0 #101010 1" "$out" "DOT_UI_* exported from palette.env (second call is a no-op)"

test_start "export_theme_colors_takes_only_known_keys_and_colours"
out="$(in_ui '_ui_export_theme_colors; echo "warning=${DOT_UI_WARNING:-unset} evil=${DOT_UI_EVIL:-unset}"')"
assert_equals "warning=unset evil=unset" "$out" "a value that is not #rrggbb, or a key not in the contract, is not exported"

test_start "export_theme_colors_says_when_it_is_a_beonux"
probe='beonux-assist() { :; }; '
snippet='unset DOT_UI_BEONUX; _ui_export_theme_colors; echo "${DOT_UI_BEONUX:-unset}"'
assert_equals "1" "$(in_ui "$probe$snippet")" "with the assistant of Beonux"
assert_equals "unset" "$(in_ui "beonux-assist() { :; }; unset -f beonux-assist; $snippet")" "without it"

test_start "export_theme_colors_noop_without_palette"
out="$(XDG_CONFIG_HOME="$WORK/no-xdg" in_ui '_ui_export_theme_colors; echo "rc=$? accent=${DOT_UI_ACCENT:-unset}"')"
assert_equals "rc=0 accent=unset" "$out" "no palette.env: returns 0 without exporting"

test_start "palette_file_follows_xdg_config_home"
out="$(
  XDG_CONFIG_HOME=/x in_ui '_ui_palette_file'
  env -u XDG_CONFIG_HOME HOME=/h bash -c "source '$SCRIPT_FILE'; _ui_palette_file"
)"
assert_equals $'/x/dotfiles/palette.env\n/h/.config/dotfiles/palette.env' "$out" "XDG_CONFIG_HOME, else ~/.config"

test_start "ui_pick_returns_dot_ui_selection"
out="$(printf 'alpha\nbeta\n' | DOT_UI_PICK_RC=0 in_ui 'ui_pick --header H --prompt P --ignored')"
assert_equals "alpha" "$out" "dot-ui pick rc=0 → prints the selection"
assert_file_contains "$WORK/dot-ui.calls" "pick --header H --prompt P" "header/prompt forwarded to dot-ui"

test_start "ui_pick_cancel_prints_nothing"
out="$(printf 'alpha\nbeta\n' | DOT_UI_PICK_RC=1 in_ui 'ui_pick; echo "rc=$?"')"
assert_equals "rc=0" "$out" "dot-ui pick rc=1 (cancel) → empty selection, rc=0"

test_start "ui_pick_falls_through_when_dot_ui_cannot_run_and_no_tty"
out="$(printf 'alpha\nbeta\n' | DOT_UI_PICK_RC=2 in_ui 'ui_pick; echo "rc=$?"')"
assert_equals "rc=0" "$out" "dot-ui rc=2 and no TTY → no fzf/gum, empty, rc=0"

test_start "ui_pick_honours_opt_outs"
out="$(printf 'alpha\n' | DOTFILES_NO_TUI=1 in_ui 'ui_pick; echo "rc=$?"')"
assert_equals "rc=0" "$out" "DOTFILES_NO_TUI=1 skips dot-ui entirely"

test_start "ui_confirm_noninteractive_is_no_answer"
out="$(DOTFILES_NONINTERACTIVE=1 in_ui 'for enter in y n; do ui_confirm "Go?" "$enter"; echo "rc=$?"; done')"
assert_equals $'rc=2\nrc=2' "$out" "whatever Enter would mean, nobody answered"

test_start "ui_steps_plain_mode_uses_stored_labels"
out="$(in_ui 'ui_steps_begin "Sync" ""; ui_step one "First" run; ui_step one "" ok "done"; ui_step two "" fail; ui_steps_end ""')"
assert_contains "First" "$out" "label stored on run and reused on ok"
assert_contains "two" "$out" "unknown id falls back to the id itself"

test_start "ui_steps_with_a_failure_do_not_end_with_a_green_done"
out="$(in_ui 'ui_steps_begin "Sync"; ui_step one "First" ok; ui_step two "Second" fail; ui_steps_end "1 step(s) failed"; ui_steps_begin "Again"; ui_step one "First" ok; ui_steps_end "fine"')"
assert_equals "$(in_ui 'ui_fail "Finished with errors" "1 step(s) failed"')" "$(grep "1 step(s) failed" <<<"$out")" "the last line is a failure"
assert_equals "$(in_ui 'ui_ok "Done" "fine"')" "$(grep "fine" <<<"$out")" "and the next list starts afresh"

test_start "ui_table_end_without_header_is_noop"
out="$(in_ui 'ui_table_end; echo "rc=$?"')"
assert_equals "rc=0" "$out" "ui_table_end before ui_table_begin returns 0 silently"

test_start "ui_table_plain_fits_uneven_rows"
out="$(in_ui 'ui_table_header One Two; ui_table_begin A "Long header" B; ui_table_add x; ui_table_add "a longer cell" 2 3 4; ui_table_add "" "" ""; ui_table_end; ui_table_row p q' | sed 's/ *$//')"
assert_equals "$(
  cat <<'EOF'
  One         Two
  A              Long header  B
  ────────────────────────────────────
  x
  a longer cell  2            3

  p           q
EOF
)" "$out" "columns fit the widest cell, extra cells drop, the unbuffered widths stay"

test_start "ui_table_add_without_header_fails"
out="$(in_ui 'ui_table_add a b; echo "rc=$?"')"
assert_equals "rc=1" "$out" "ui_table_add before ui_table_begin returns 1"

test_start "ui_table_sep_before_header_draws_only_padding"
out="$(in_ui 'ui_table_sep' | cat -v)"
assert_equals "  " "$out" "no widths yet → just the two-space indent"

test_start "ui_progress_zero_total_is_noop"
out="$(in_ui 'ui_progress 3 0; echo "rc=$?"')"
assert_equals "rc=0" "$out" "total=0 short-circuits without printing"

test_start "ui_now_ms_is_numeric"
out="$(in_ui '_ui_now_ms')"
if [[ "$out" =~ ^[0-9]{12,}$ ]]; then _pass; else _fail "got '$out'"; fi

test_start "ui_json_esc_escapes_quotes_backslashes_newlines"
out="$(in_ui '_ui_json_esc "a\"b\\c
d	e"')"
assert_equals 'a\"b\\c d e' "$out" "quotes/backslashes escaped, newline+tab flattened"

test_start "ui_steps_emit_without_fd_is_noop"
out="$(in_ui '_UI_STEPS_FD=""; _ui_steps_emit "{}"; echo "rc=$?"')"
assert_equals "rc=0" "$out" "no renderer fd → returns 0"

test_start "ui_logo_dot_utf8_and_ascii_variants"
out="$(LC_ALL=C in_ui 'UI_UTF8=0; UI_INITED=1; ui_logo_dot "T"')"
assert_contains "DOTFILES" "$out" "non-UTF8 path prints plain DOTFILES"
out="$(in_ui 'UI_UTF8=1; UI_INITED=1; ui_logo_dot')"
assert_contains "◈ DOTFILES" "$out" "UTF-8 path prints the glyph logo"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
