#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The provisioning scripts that read a list from ~/.config: VS Code
# extensions, Mac App Store apps and default applications. Each installs
# what its list names, and without its tool, its list or an entry in it says
# so and succeeds: no provisioning run fails for an app nobody asked for.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d -t dot-app-lists.XXXXXX)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
SYS="$(host_path_without "$WORK/sys" code mas duti uname)"

# new_case OS: an empty home in H and stubs in BIN on a machine running OS.
CASES=0
new_case() {
  CASES=$((CASES + 1))
  H="$WORK/home$CASES" BIN="$WORK/bin$CASES" CALLS="$WORK/calls$CASES"
  mkdir -p "$H/.config" "$BIN"
  : >"$CALLS"
  stub uname "echo $1"
}

# stub <name> <body>: a command in the case's bin.
stub() {
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BIN/$1"
  chmod +x "$BIN/$1"
}

# list <path below ~/.config>: write standard input there.
list() {
  mkdir -p "$H/.config/${1%/*}"
  cat >"$H/.config/$1"
}

# provision <script>: run it; output in OUT, status in RC.
provision() {
  RC=0
  OUT="$(HOME="$H" CALLS="$CALLS" PATH="$BIN:$SYS" \
    bash "$REPO_ROOT/install/provision/$1" 2>&1 </dev/null)" || RC=$?
}

# says <message> <why>: the script succeeded with that message alone, and
# installed nothing.
says() {
  assert_equals "0|$1" "$RC|$OUT" "$2"
  assert_equals "" "$(cat "$CALLS")" "and nothing is installed"
}

# ── VS Code extensions ──────────────────────────────────────────────────
CODE=run_onchange_30-vscode-extensions.sh

test_start "vscode_nothing_to_do"
new_case Linux
provision "$CODE"
says "VS Code not found in PATH; skipping extensions." "no VS Code"
stub code 'case "$1" in --list-extensions) echo there.already ;; *) echo "$*" >>"$CALLS" ;; esac'
provision "$CODE"
says "No VS Code extensions list found at $H/.config/vscode/extensions.txt." "no list"
printf '# none\n\n   # yet\n' | list vscode/extensions.txt
provision "$CODE"
says "No VS Code extensions configured." "a list of comments"

test_start "vscode_installs_what_is_missing"
printf '# editor\nthere.already\nnew.one\n\nnew.two\n' | list vscode/extensions.txt
provision "$CODE"
assert_equals "0" "$RC" "the script succeeds"
assert_equals "--install-extension new.one --force|--install-extension new.two --force" \
  "$(sort "$CALLS" | paste -sd'|' -)" "the two that are missing are installed"
assert_contains "Installing extension: new.one" "$OUT" "and named"
assert_not_contains "there.already" "$OUT" "the one that is there is left alone"
assert_contains "VS Code extensions installation complete." "$OUT" "it waits for them to finish"

test_start "vscode_a_failed_extension_fails_the_run"
stub code '
case "$1" in --list-extensions) echo theXalready; exit ;; esac
[[ "$2" != bad.one ]] || { echo "Failed Installing Extensions: $2" >&2; exit 1; }
echo "$*" >>"$CALLS"'
printf 'bad.one\ngood.one\nthe.already\n' | list vscode/extensions.txt
: >"$CALLS"
provision "$CODE"
assert_equals "1" "$RC" "so that the next apply tries again"
assert_contains "Not installed: bad.one" "$OUT" "and the extension is named"
assert_not_contains "complete" "$OUT" "it does not say it is complete"
assert_equals "--install-extension good.one --force|--install-extension the.already --force" \
  "$(sort "$CALLS" | paste -sd'|' -)" "the others are installed; a dot in a name is a dot"

# ── Mac App Store apps ──────────────────────────────────────────────────
MAS=run_onchange_30-darwin-mas.sh

test_start "app_store_nothing_to_do"
new_case Linux
stub mas 'echo "$*" >>"$CALLS"'
provision "$MAS"
says "" "on Linux it says nothing"
new_case Darwin
provision "$MAS"
says "mas not installed; skipping Mac App Store apps." "no mas"
# mas 5 has no account command, and no way to ask who is signed in.
stub mas 'case "$1" in install) echo "$*" >>"$CALLS"; [[ "$2" != 111 ]] ;; *) echo "Error: Unexpected argument" >&2; exit 64 ;; esac'
provision "$MAS"
says "No MAS app list found at $H/.config/mas/masapps.txt." "no list"
printf '# none\n\n' | list mas/masapps.txt
provision "$MAS"
says "No MAS apps configured." "a list of comments"

test_start "app_store_goes_on_after_a_failed_app"
printf 'One 111\nTwo 222\n' | list mas/masapps.txt
provision "$MAS"
assert_equals "0" "$RC" "one app that cannot be installed does not fail the run"
assert_equals "install 111|install 222" "$(paste -sd'|' - <"$CALLS")" "and the next is tried"
assert_contains "Not installed: One 111 (is an Apple Account signed in to the App Store?)" "$OUT" "the one that failed is named"
assert_not_contains "Not installed: Two" "$OUT" "the other is not"

# ── default applications ────────────────────────────────────────────────
DUTI=run_onchange_40-darwin-default-apps.sh

test_start "default_apps_nothing_to_do"
new_case Linux
stub duti 'echo "$*" >>"$CALLS"'
provision "$DUTI"
says "" "on Linux it says nothing"
new_case Darwin
provision "$DUTI"
says "duti not installed; skipping default app bindings." "no duti"
stub duti 'echo "$*" >>"$CALLS"; exit 1'
provision "$DUTI"
says "No duti defaults file found at $H/.config/duti/defaults.duti." "no list"

test_start "default_apps_are_set_from_the_list"
printf 'com.example.app public.text all\n' | list duti/defaults.duti
provision "$DUTI"
assert_equals "0" "$RC" "a binding macOS refuses does not fail the run"
assert_equals "$H/.config/duti/defaults.duti" "$(cat "$CALLS")" "duti gets the list"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
