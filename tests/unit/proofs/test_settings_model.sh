#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# proofs/Dotfiles/Aliases.lean says which aliases a host reads, Flags.lean what
# a feature flag is there, and Merge.lean what is left of a settings file the
# theme is put into. Here chezmoi renders the real templates and data, and
# sync-ai-cli-themes.py merges.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-settings.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
unset DOTFILES_ALIAS_PROFILE DOTFILES_ALIAS_ECOSYSTEMS

merge_rows() {
  python3 - "$REPO_ROOT/scripts/theme/sync-ai-cli-themes.py" "$1" <<'PY'
import importlib.util
import json
import sys

spec = importlib.util.spec_from_file_location("sync", sys.argv[1])
sync = importlib.util.module_from_spec(spec)
sys.modules["sync"] = sync
spec.loader.exec_module(sync)


class Counted(dict):
    """An object of the patch that counts the keys merge() takes from it."""

    seen = 0

    def items(self):
        for item in super().items():
            Counted.seen += 1
            yield item


for line in open(sys.argv[2]):
    target, patch = line.split("\t")[:2]
    Counted.seen = 0
    merged = json.loads(target)
    sync.merge(merged, json.loads(patch, object_hook=Counted))
    seen = Counted.seen
    print(target, patch, json.dumps(merged), seen, sep="\t")
PY
}
test_start "a_patch_leaves_what_the_model_leaves"
merge_rows "$PROOF_VECTORS/merge.tsv" >"$WORK/merge"
proof_differences merge "$WORK/merge"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "  - SKIP chezmoi is not installed"
  print_summary
  exit 0
fi

# render SOURCE CONFIG <TEMPLATE
render() {
  chezmoi --source "$1" --config "$2" --persistent-state "$WORK/state.boltdb" execute-template
}

# The value of every flag of the model, with nothing, yes and no said of all.
names="$(cut -f2 "$PROOF_VECTORS/flags.tsv" | sort -u)"
flag_rows() {
  local said name word
  for said in - yes no; do
    for name in $names; do
      word=true
      [[ "$said" == yes ]] || word=false
      [[ "$said" == - ]] || printf 'data.features.%s = %s\n' "$name" "$word"
    done >"$WORK/config-$said.toml"
    for name in $names; do
      printf '%s\t%s\t{{ if .features.%s }}yes{{ else }}no{{ end }}\n' "$said" "$name" "$name"
    done | render "$REPO_ROOT/defaults" "$WORK/config-$said.toml"
  done
}
test_start "a_host_sets_a_flag_as_in_the_model"
flag_rows | sort >"$WORK/flags"
sort "$PROOF_VECTORS/flags.tsv" >"$WORK/flags-want"
assert_equals "" "$(diff "$WORK/flags-want" "$WORK/flags" | head -n 12)" "every flag, as chezmoi gives it to a template"

# A source of the same categories, each with one line that names it.
SOURCE="$WORK/source"
ALIASES="$SOURCE/.chezmoitemplates/aliases"
for dir in "$REPO_ROOT"/defaults/.chezmoitemplates/aliases/*/; do
  dir="${dir%/}"
  mkdir -p "$ALIASES/${dir##*/}"
  echo "in ${dir##*/}" >"$ALIASES/${dir##*/}/one.aliases.sh"
done
layer() { sed -n 's/^in //p' <"$WORK/rendered" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'; }
sorted() { tr ' ' '\n' <<<"$1" | LC_ALL=C sort | tr '\n' ' ' | sed 's/^ *//; s/ $//'; }
aliases_row() {
  local eager lazy shell="$REPO_ROOT/defaults/dot_config/shell"
  printf '[data.aliases.buckets]\nsystem = %s\nsvn = %s\n' \
    "$([[ "$3" == yes ]] && echo true || echo false)" "$([[ "$4" == yes ]] && echo true || echo false)" >"$WORK/host.toml"
  export DOTFILES_ALIAS_PROFILE="$1" DOTFILES_ALIAS_ECOSYSTEMS="$2"
  render "$SOURCE" "$WORK/host.toml" <"$shell/90-ux-aliases.sh.tmpl" >"$WORK/rendered"
  eager="$(layer)"
  render "$SOURCE" "$WORK/host.toml" <"$shell/91-ux-aliases-lazy.sh.tmpl" >"$WORK/rendered"
  lazy="$(layer)"
  [[ "$eager" != "$(sorted "$5")" ]] || eager="$5"
  [[ "$lazy" != "$(sorted "$6")" ]] || lazy="$6"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$eager" "$lazy"
}
test_start "a_host_reads_the_aliases_the_model_reads"
assert_equals "$(sorted "$(head -n 1 "$PROOF_VECTORS/aliases.tsv" | cut -f5,6 | tr '\t' ' ') macOS")" \
  "$(cd "$ALIASES" && printf '%s\n' * | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')" "the model knows every category"
proof_replay aliases aliases_row

print_summary
