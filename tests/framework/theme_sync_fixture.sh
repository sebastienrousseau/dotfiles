#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034 # the variables are read by the tests that source it
# theme_sync_fixture.sh: a sandbox in which a test runs plugins/theme/libexec/dot-theme-sync by
# its command line. The dotfiles source is a synthetic tree, PATH holds only
# core utilities and stubs that log their arguments, so no desktop, browser,
# terminal or editor on the host can be reached.

[[ "${_DOT_LIB_THEME_SYNC_FIXTURE_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_THEME_SYNC_FIXTURE_LOADED=1

TS_ROOT="${REPO_ROOT:-$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd)}"
TS_BASH="${BASH:-$(command -v bash)}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-theme-fixture.XXXXXX")"
H="$WORK/home"
SRC="$WORK/src"
CALLS="$WORK/calls"
THEMES="$SRC/.theme-manifest/themes.toml"
TXNS="$H/.local/state/dot/theme-transactions"
OUT="" RC=0

# The coverage runner's tracing, when it is on: env -i would drop it.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done

mkdir -p "$WORK/tools" "$WORK/tmp"
for t in awk bash sed grep sort head tail tr mktemp mv cp cat date dirname \
  readlink rm mkdir rmdir cmp id sha256sum shasum sleep ln; do
  p="$(type -P "$t" || true)"
  [[ -z "$p" ]] || ln -s "$p" "$WORK/tools/$t"
done
# The interpreter behind any version-manager shim.
ln -s "$(python3 -c 'import sys; print(sys.executable)')" "$WORK/tools/python3"

# stub NAME: a command whose body is read from stdin.
stub() {
  {
    printf '#!%s\n' "$TS_BASH"
    cat
  } >"$WORK/stubs/$1"
  chmod +x "${WORK:?}/stubs/$1"
}

# log_stub NAME [RC]: a command that logs its arguments and exits RC.
log_stub() {
  stub "$1" <<STUB
printf '%s\n' "\$*" >>"\$CALLS/$1"
exit ${2:-0}
STUB
}

# calls NAME: what a logging stub was called with, one line per call.
calls() { cat "$CALLS/$1" 2>/dev/null || true; }

# set_accent N: give the dark theme the macOS accent N.
set_accent() {
  sed "s/^macos_accent = 5/macos_accent = $1/" "$THEMES" >"$WORK/themes.new"
  cat "$WORK/themes.new" >"$THEMES"
}

# fixture_reset: an empty home, the default stubs and the default themes.
fixture_reset() {
  rm -rf "${WORK:?}/home" "${WORK:?}/src" "${WORK:?}/calls" "${WORK:?}/stubs" \
    "${WORK:?}/lock" "${WORK:?}/run"
  mkdir -p "$H/.config/dotfiles" "$H/walls" "$SRC/.theme-manifest" \
    "$CALLS" "$WORK/stubs" "$WORK/lock" "$WORK/run" \
    "$H/.icons/Bibata-Modern-Ice" "$H/.icons/Bibata-Modern-Classic"
  printf 'theme = "fix-dark"\ntheme_family = "fix"\ntheme_mode = "dark"\n' >"$SRC/.chezmoidata.toml"
  cat >"$THEMES" <<'TOML'
[themes.fix-dark]
mode = "dark"
family = "fix"
macos_accent = 5

[themes.fix-dark.app]
nvim = "tokyonight-night"
nvim_style = "night"
gtk_theme = "Fix-Gtk-Dark"
gtk_icon = "Fix-Icons-Dark"
gnome_shell = "Fix-Shell"
mono_font = "Fix Mono 11"
ui_font = "Fix Sans 10"
document_font = "Fix Serif 12"

[themes.fix-light]
mode = "light"
family = "fix"
macos_accent = 2

[themes.fix-light.app]
gtk_theme = "Fix-Gtk-Light"
gtk_icon = "Fix-Icons-Light"
TOML
  stub uname <<'STUB'
echo "${FAKE_OS:-Linux}"
STUB
  # FAKE_PROCS lists the running programs as "name pid" lines.
  stub pgrep <<'STUB'
name="${!#}"
[[ "$1" == -x ]] || exit 1
while read -r n pid; do
  [[ "$n" == "$name" ]] && echo "$pid" && exit 0
done <<<"${FAKE_PROCS:-}"
exit 1
STUB
  # FAKE_CHEZMOI_FAIL is the pattern of the calls that fail.
  stub chezmoi <<'STUB'
printf '%s\n' "$*" >>"$CALLS/chezmoi"
if [[ -n "${FAKE_CHEZMOI_FAIL:-}" && "$*" == $FAKE_CHEZMOI_FAIL ]]; then
  echo "stub: template error" >&2
  exit 3
fi
case "$*" in
  managed*--nul-path-separator*) printf '%s\0' "$HOME/.config/extra.conf" ;;
  managed*) printf '%s\n' "$HOME/.config/starship.toml" "$HOME/.config/dotfiles/palette.env" ;;
esac
STUB
}

# ts_run [NAME=VALUE...] -- [ARG...]: the script with only stubs and core
# utilities on PATH; sets OUT (both streams) and RC.
ts_run() {
  local -a extra=()
  while [[ "$1" != -- ]]; do
    extra+=("$1")
    shift
  done
  shift
  RC=0
  OUT="$(cd "$H" && env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" \
    PATH="$WORK/stubs:$WORK/tools" TMPDIR="$WORK/tmp" LANG=C LC_ALL=C \
    XDG_RUNTIME_DIR="$WORK/run" CHEZMOI_SOURCE_DIR="$SRC" CALLS="$CALLS" \
    DOTFILES_WALLPAPER_DIR="$H/walls" DOT_THEME_LOCK_ROOT="$WORK/lock" \
    ${extra[@]+"${extra[@]}"} \
    "$TS_BASH" "$TS_ROOT/plugins/theme/libexec/dot-theme-sync" "$@" 2>&1 </dev/null)" || RC=$?
}

# ts_active: the active theme, its family, mode and preference, as the
# script's own plan reports them.
ts_active() {
  (
    ts_run -- fix-dark --plan --json
    printf '%s' "$OUT" | python3 -c '
import json, sys
p = json.load(sys.stdin)["previous"]
print(p["name"], p["family"], p["mode"], p["preference"])'
  )
}

# ts_results: the line the test runner counts, and the exit status.
ts_results() {
  echo ""
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  [[ "$TESTS_FAILED" -eq 0 ]]
}

fixture_reset
