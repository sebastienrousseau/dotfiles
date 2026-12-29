#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# `dot system icloud status [--json]` and `dot system icloud apply` (WP-I1,
# F11). Both run the chezmoi hook itself, rendered by `chezmoi
# execute-template`: status as a dry run with its log in a throwaway state
# directory, apply for real. A chezmoi shim renders the template the way
# chezmoi does on macOS (or, with SHIM_OS=linux, to nothing), so this runs
# on any OS. Every case uses a fresh $HOME under mktemp.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

ENTRY="$REPO_ROOT/plugins/system/dot-system"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/system-icloud.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/src"
cp "$REPO_ROOT/defaults/run_before_macos-icloud-symlinks.sh.tmpl" "$WORK/src/"
cat >"$WORK/bin/chezmoi" <<SHIM
#!/usr/bin/env bash
case "\$1" in
  source-path) [[ -n "\${SHIM_NO_SOURCE:-}" ]] && exit 1; echo "$WORK/src" ;;
  execute-template)
    [[ "\${SHIM_OS:-darwin}" == darwin ]] || { cat >/dev/null; exit 0; }
    sed -e '/^{{- if eq \\.chezmoi\\.os "darwin" -}}\$/d' -e '/^{{- end -}}\$/d' ;;
  *) exit 64 ;;
esac
SHIM
chmod +x "$WORK/bin/chezmoi"

# sandbox: a fresh $HOME where Music is linked, Pictures can be, Movies
# holds a file, macOS syncs Documents, and the rest wait for iCloud.
sandbox() {
  HOME="$(mktemp -d "$WORK/home.XXXXXX")"
  export HOME
  unset XDG_STATE_HOME DOTFILES_ICLOUD_SYMLINKS DOTFILES_ICLOUD_DRY_RUN SHIM_OS SHIM_NO_SOURCE
  ICLOUD="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
  mkdir -p "$ICLOUD/Music" "$ICLOUD/Pictures" "$ICLOUD/Movies" "$HOME/Movies" "$HOME/Documents"
  ln -s "$ICLOUD/Music" "$HOME/Music"
  ln -s "$HOME/Documents" "$ICLOUD/Documents"
  touch "$HOME/Movies/clip.mov"
}

# dot_system ARGS...: run the entry; output in $OUT, exit code in $RC.
dot_system() {
  RC=0
  OUT="$(PATH="$WORK/bin:$PATH" bash "$ENTRY" "$@" 2>&1)" || RC=$?
}

# tree: every path under $HOME, with link targets (the read-only witness).
tree() {
  (cd "$HOME" && find . | sort | while IFS= read -r p; do
    [[ -L "$p" ]] && printf '%s -> %s\n' "$p" "$(readlink "$p")" || printf '%s\n' "$p"
  done)
}

test_start "status_reports_each_folder"
sandbox
dot_system icloud status
assert_equals "0" "$RC" "status exits 0"
assert_contains "Music" "$OUT" "a linked folder is listed"
assert_equals "1" "$(printf '%s\n' "$OUT" | grep -cE '^Pictures +unlinked')" "Pictures can be linked"
assert_equals "1" "$(printf '%s\n' "$OUT" | grep -cE '^Movies +kept')" "Movies holds a file"
assert_equals "1" "$(printf '%s\n' "$OUT" | grep -cE '^Documents +synced by macOS')" "Documents is macOS's"
assert_contains "1 linked, 1 unlinked, 1 kept, 5 waiting for iCloud, 1 synced by macOS" "$OUT" "the counts"
assert_contains "dot system icloud apply" "$OUT" "the unlinked folder says how to link it"

test_start "status_changes_nothing"
sandbox
before="$(tree)"
dot_system icloud status
assert_equals "$before" "$(tree)" "no link made and no log written under \$HOME"

test_start "status_json"
sandbox
dot_system icloud status --json
assert_equals "0" "$RC" "status --json exits 0"
assert_equals "ok" "$(printf '%s' "$OUT" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("ok" if d["schema"] == "system/icloud.v1" and len(d["folders"]) == 9 else d)')" "valid, versioned, nine folders"
assert_equals "unlinked 1 1" "$(printf '%s' "$OUT" | python3 -c 'import json,sys; d=json.load(sys.stdin); p=[f for f in d["folders"] if f["name"] == "Pictures"][0]; print(p["state"], d["counts"]["linked"], d["counts"]["native"])')" "Pictures unlinked; counts present"

test_start "status_json_matches_its_schema"
# jsonschema is what CI's contract check uses; without it, the structural
# checks above stand.
if python3 -c 'import jsonschema' 2>/dev/null; then
  sandbox
  for os in darwin linux; do
    dot_system icloud status --json
    assert_equals "valid" "$(printf '%s' "$OUT" | SCHEMA="$REPO_ROOT/schemas/cli/system-icloud.v1.schema.json" python3 -c 'import json,os,sys,jsonschema; jsonschema.validate(json.load(sys.stdin), json.load(open(os.environ["SCHEMA"]))); print("valid")' 2>&1)" "the $os document validates"
    export SHIM_OS=linux
  done
  unset SHIM_OS
fi

test_start "apply_links_what_is_safe"
sandbox
dot_system icloud apply
assert_equals "0" "$RC" "apply exits 0"
assert_equals "$ICLOUD/Pictures" "$(readlink "$HOME/Pictures")" "Pictures is linked"
assert_equals "yes" "$([[ -f "$HOME/Movies/clip.mov" && ! -L "$HOME/Movies" ]] && echo yes || echo no)" "Movies and its file are untouched"
assert_contains "SUMMARY: 1 linked, 1 already linked" "$OUT" "the hook's summary is shown"
dot_system icloud status
assert_contains "2 linked, 0 unlinked" "$OUT" "status agrees afterwards"

test_start "a_link_that_cannot_be_made_costs_no_folder"
sandbox
mkdir "$HOME/Pictures"
printf '#!/bin/sh\nexit 1\n' >"$WORK/bin/ln"
chmod +x "${WORK:?}/bin/ln"
dot_system icloud apply
rm -f "${WORK:?}/bin/ln"
assert_equals "1" "$RC" "apply fails"
assert_equals "yes" "$([[ -d "$HOME/Pictures" && ! -L "$HOME/Pictures" ]] && echo yes || echo no)" "the empty folder is there again"
assert_contains "ERR  'Pictures'" "$OUT" "and the folder is named"

test_start "opted_out"
sandbox
touch "$HOME/.dotfiles.icloud-skip"
dot_system icloud status
assert_equals "0" "$RC" "status exits 0"
assert_contains "opted out" "$OUT" "the opt-out is the answer"
dot_system icloud status --json
assert_equals "True" "$(printf '%s' "$OUT" | python3 -c 'import json,sys; print(json.load(sys.stdin)["opted_out"])')" "and in JSON"

test_start "not_macos"
sandbox
export SHIM_OS=linux
dot_system icloud status
assert_equals "0" "$RC" "status exits 0"
assert_contains "macOS only" "$OUT" "nothing to report elsewhere"
dot_system icloud apply
assert_equals "0" "$RC" "apply exits 0"
unset SHIM_OS

test_start "no_chezmoi_source"
sandbox
export SHIM_NO_SOURCE=1
dot_system icloud status
assert_equals "3" "$RC" "status fails as not set up"
assert_contains "chezmoi source" "$OUT" "and says why"
unset SHIM_NO_SOURCE

test_start "unknown_verb"
sandbox
dot_system icloud frobnicate
assert_equals "2" "$RC" "usage error"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
