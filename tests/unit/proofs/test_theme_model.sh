#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# proofs/Dotfiles/Theme.lean says which text can be read on which background,
# and what a theme switch that fails leaves behind. Here the colour library measures, and
# sync/transaction.sh undoes.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-theme.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"

contrast_rows() {
  PYTHONPATH="$REPO_ROOT/lib/dot" python3 - "$1" <<'PY'
import sys

from colour import maths

for line in open(sys.argv[1]):
    text, back = line.split("\t")[:2]
    one, other = (tuple(int(v) for v in c.split()) for c in (text, back))
    print(text, back, "yes" if maths.passes(one, [other], None) else "no", sep="\t")
PY
}
test_start "a_text_can_be_read_where_the_model_says"
contrast_rows "$PROOF_VECTORS/theme-contrast.tsv" >"$WORK/contrast"
proof_differences theme-contrast "$WORK/contrast"

# What the theorems take for granted: the walk has 200 steps, and no surface
# of a theme lies between the luminances 0.1 and 0.3.
catalogue() {
  PYTHONPATH="$REPO_ROOT/lib/dot" python3 - "$REPO_ROOT/defaults/.theme-manifest/themes.toml" <<'PY'
import sys
import tomllib

from colour import maths

themes = {n: t for n, t in tomllib.load(open(sys.argv[1], "rb"))["themes"].items() if "term" in t}
tried, passes = 0, maths.passes


def counted(*args):
    global tried
    tried += 1
    return passes(*args)


maths.passes = counted
between, most, changed, unread = [], 0, 0, 0
for name, theme in themes.items():
    term, ui = theme["term"], theme["ui"]
    groups = [[term["bg"]], [term["sel_bg"]], [term["cursor"]], [term["bg"], ui["panel"], ui["border"]]]
    for surfaces in groups:
        light = [maths.luminance(maths.hex_rgb(s)) for s in surfaces]
        if max(light) > 0.1 and min(light) < 0.3:
            between.append(name)
        for colour in (term["fg"], "#808080", term["bg"], "#ff0000", "#ffffff", "#000000"):
            tried = 0
            result = maths.legible(colour, surfaces)
            most = max(most, tried)
            backs = [maths.hex_rgb(s) for s in surfaces]
            unread += not passes(maths.hex_rgb(result), backs, None)
            changed += passes(maths.hex_rgb(colour), backs, None) and result != colour
print(f"{len(themes) > 0} between={between} within={most <= 202} unread={unread} changed={changed}")
PY
}
test_start "legible_does_what_the_theorems_say_on_every_theme"
assert_equals "True between=[] within=True unread=0 changed=0" "$(catalogue 2>&1)" \
  "every result can be read, a readable colour stays, in 202 tries"

source "$REPO_ROOT/plugins/theme/libexec/sync/transaction.sh"
FILES="$WORK/files"
# put N ENTRY: what the row says is at path N; entry N: what is there.
put() {
  rm -f "${FILES:?}/$1"
  case "$2" in
    file*) echo "$2" >"$FILES/$1" ;;
    link*) ln -s "$2" "$FILES/$1" ;;
  esac
}
entry() {
  if [[ -L "$FILES/$1" ]]; then
    readlink "$FILES/$1"
  elif [[ -e "$FILES/$1" ]]; then
    cat "$FILES/$1"
  else
    echo absent
  fi
}
rollback_row() {
  local p
  local -a targets=()
  mkdir -p "$FILES" "$WORK/op/snapshots"
  THEME_TXN_OPERATION_DIR="$WORK/op" THEME_TXN_MANIFEST="$WORK/op/manifest.tsv"
  for p in $1; do targets+=("$FILES/$p"); done
  put 0 "${2% *}"
  put 1 "${2#* }"
  _theme_txn_snapshot_targets ${targets[@]+"${targets[@]}"}
  put 0 "${3% *}"
  put 1 "${3#* }"
  _theme_txn_restore_files
  printf '%s\t%s\t%s\t%s %s\n' "$1" "$2" "$3" "$(entry 0)" "$(entry 1)"
}
test_start "a_failed_switch_leaves_what_the_model_leaves"
proof_replay theme-rollback rollback_row

print_summary
