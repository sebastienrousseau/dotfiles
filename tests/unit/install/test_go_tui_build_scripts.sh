#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# defaults/run_onchange_24-build-dot-ui.sh.tmpl and
# run_onchange_25-build-dot-ai-tui.sh.tmpl, rendered with chezmoi against a
# copy of their sources: a change to any source file (or what locks them)
# must change the rendered script, which is what makes chezmoi rerun it; the
# dot-ui build injects the framework version; and the cockpit build honours
# DOTFILES_AI=0 as off.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SRC="$WORK/src"
mkdir -p "$SRC/.chezmoitemplates" "$SRC/dot_local/share" "$WORK/cz"
cp "$REPO_ROOT"/defaults/.chezmoitemplates/{go-build-command,helper-source-hashes} "$SRC/.chezmoitemplates/"
cp "$REPO_ROOT"/defaults/run_onchange_2[45]-build-*.sh.tmpl "$SRC/"
for app in dot-ui dot-ai-tui; do
  cp -R "$REPO_ROOT/defaults/dot_local/share/$app" "$SRC/dot_local/share/"
done
# The build scripts read dotfiles_version, which .chezmoidata.toml supplies.
printf '[data]\ndotfiles_version = "7.7.7"\n' >"$WORK/cz/chezmoi.toml"

# render <template>: the template rendered by chezmoi against $SRC.
render() {
  env -i HOME="$WORK/cz" PATH="$PATH" chezmoi --config "$WORK/cz/chezmoi.toml" \
    --source "$SRC" --persistent-state "$WORK/cz/state" \
    execute-template <"$SRC/$1"
}

# changes_on_edit <template> <file>: "yes" when appending to the source
# file changes the rendered template.
changes_on_edit() {
  local before after
  before="$(render "$1")"
  printf '\n// edited\n' >>"$SRC/$2"
  after="$(render "$1")"
  if [[ "$before" != "$after" ]]; then echo yes; else echo no; fi
}

UI=run_onchange_24-build-dot-ui.sh.tmpl
test_start "dot_ui_rebuilds_on_any_source_change"
mkdir -p "$SRC/dot_local/share/dot-ui/src/deeper"
: >"$SRC/dot_local/share/dot-ui/src/deeper/more.rs"
for f in src/main.rs src/pick.rs src/deeper/more.rs Cargo.toml Cargo.lock; do
  assert_equals "yes" "$(changes_on_edit "$UI" "dot_local/share/dot-ui/$f")" "$f retriggers the build"
done

TUI=run_onchange_25-build-dot-ai-tui.sh.tmpl
render "$TUI" >"$WORK/tui.sh"
mkdir -p "$WORK/stubs"
# go stub: records the build and writes the -o output.
cat >"$WORK/stubs/go" <<'STUB'
#!/usr/bin/env bash
echo "go $*" >>"$HOME/go.calls"
while [[ $# -gt 0 ]]; do
  [[ "$1" == -o ]] && { : >"$2"; break; }
  shift
done
STUB
# No release has version 7.7.7: say so without the network, so it is compiled.
printf '#!/bin/sh\nexit 22\n' >"$WORK/stubs/curl"
printf '#!/bin/sh\nexit 1\n' >"$WORK/stubs/mise"
# cargo stub: the same, where cargo puts it.
cat >"$WORK/stubs/cargo" <<'STUB'
#!/usr/bin/env bash
echo "$DOT_VERSION $CARGO_TARGET_DIR" >>"$HOME/cargo.calls"
mkdir -p "$CARGO_TARGET_DIR/release"
: >"$CARGO_TARGET_DIR/release/${PWD##*/}"
STUB
chmod +x "${WORK:?}/stubs/cargo" "${WORK:?}/stubs/go" "${WORK:?}/stubs/curl" "${WORK:?}/stubs/mise"

# tui <name> [VAR=value...]: run the rendered cockpit script in a fresh
# HOME with the source deployed; sets OUT and H.
tui() {
  H="$WORK/$1"
  shift
  mkdir -p "$H/.local/share/dot-ai-tui"
  : >"$H/.local/share/dot-ai-tui/main.go"
  OUT="$(env -i ${BASH_ENV:+BASH_ENV="$BASH_ENV"} ${PS4:+PS4="$PS4"} ${COV_TRACE_FILE:+COV_TRACE_FILE="$COV_TRACE_FILE"} ${COV_ROOT:+COV_ROOT="$COV_ROOT"} \
    HOME="$H" PATH="$WORK/stubs:/usr/bin:/bin" "$@" bash "$WORK/tui.sh" 2>&1)"
}

# The dot-ui build sets DOT_VERSION to dotfiles_version, so `dot-ui
# --version` reports the framework version (it reported 0.2.512 from a
# string in the source); a version bump changes the script, so it reruns.
test_start "dot_ui_build_injects_the_framework_version"
# The copy of the sources has no lib/ beside it.
real_library() { sed "s#^DOT_HELPER_LIB=.*#DOT_HELPER_LIB='$REPO_ROOT/lib/dot/install-go-helper.sh'#"; }
render "$UI" >"$WORK/ui.raw"
printf '[data]\ndotfiles_version = "7.7.8"\n' >"$WORK/cz/chezmoi.toml"
assert_equals "yes" "$([[ "$(render "$UI")" == "$(cat "$WORK/ui.raw")" ]] && echo no || echo yes)" "a version bump changes the rendered script"
printf '[data]\ndotfiles_version = "7.7.7"\n' >"$WORK/cz/chezmoi.toml"
H="$WORK/ui-home"
mkdir -p "$H/.local/share/dot-ui"
: >"$H/.local/share/dot-ui/Cargo.toml"
real_library <"$WORK/ui.raw" >"$WORK/ui.sh"
env -i ${BASH_ENV:+BASH_ENV="$BASH_ENV"} ${PS4:+PS4="$PS4"} ${COV_TRACE_FILE:+COV_TRACE_FILE="$COV_TRACE_FILE"} ${COV_ROOT:+COV_ROOT="$COV_ROOT"} \
  HOME="$H" PATH="$WORK/stubs:/usr/bin:/bin" bash "$WORK/ui.sh" >/dev/null 2>&1
assert_equals "7.7.7 $H/.cache/dot/rust/dot-ui" "$(cat "$H/cargo.calls" 2>/dev/null)" "cargo gets the version, and a folder in the cache"
assert_true "[[ -x '$H/.local/bin/dot-ui' ]]" "the binary is installed"

test_start "dot_ai_tui_build_is_off_with_DOTFILES_AI_0"
tui off0 DOTFILES_AI=0
assert_contains "opt-in" "$OUT" "DOTFILES_AI=0 skips the build"
assert_file_not_exists "$H/go.calls" "go is not run"

test_start "dot_ai_tui_build_is_off_when_unset"
tui unset
assert_file_not_exists "$H/go.calls" "go is not run"

test_start "dot_ai_tui_builds_with_DOTFILES_AI_1"
tui on DOTFILES_AI=1
assert_file_exists "$H/.local/bin/dot-ai-tui" "the cockpit is built"

# A helper that does not compile stopped the apply, and with it every script
# that comes later; dot works without any of them.
test_start "a_helper_that_does_not_compile_does_not_stop_the_apply"
printf '#!/bin/sh\n[ "$1" != env ] || { echo "$HOME/go"; exit 0; }\necho "GOPATH=$GOPATH" >>"$HOME/go.calls"\necho "main.go:1: broken" >&2\nexit 1\n' >"$WORK/stubs/go"
rc=0
tui broken DOTFILES_AI=1 || rc=$?
assert_equals "0" "$rc" "the script succeeds"
assert_contains "NOT installed: it could not be compiled" "$OUT" "and says what happened"
assert_contains "tried again at the next version" "$OUT" "and what comes next"
mkdir -p "$H/.local/bin"
printf 'old\n' >"$H/.local/bin/dot-ai-tui"
chmod +x "$H/.local/bin/dot-ai-tui"
tui broken DOTFILES_AI=1
assert_contains "The one you have is kept." "$OUT" "an older one stays"
assert_equals "old" "$(cat "$H/.local/bin/dot-ai-tui")" "as it was"

test_start "compiling_a_helper_makes_no_go_folder_in_the_home"
cp "$REPO_ROOT/defaults/run_onchange_27-build-dot-policy.sh.tmpl" "$SRC/"
cp -R "$REPO_ROOT/defaults/dot_local/share/dot-policy" "$SRC/dot_local/share/"
render run_onchange_27-build-dot-policy.sh.tmpl | real_library >"$WORK/policy.sh"
go_home() {
  mkdir -p "$1/.local/share/dot-policy"
  : >"$1/.local/share/dot-policy/main.go"
  env -i HOME="$1" PATH="$WORK/stubs:/usr/bin:/bin" bash "$WORK/policy.sh" >/dev/null 2>&1
  grep GOPATH "$1/go.calls"
}
assert_equals "GOPATH=$WORK/nogo/.cache/dot/go" "$(go_home "$WORK/nogo")" "its modules go into the cache"
mkdir -p "$WORK/hasgo/go"
assert_equals "GOPATH=" "$(go_home "$WORK/hasgo")" "a user's own Go folder is used as it is"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
