#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2317,SC2329
# proofs/Dotfiles/Generations.lean and Rollback.lean say in which order the
# generations are, which a rollback goes to, which ones pruning leaves, and
# what a rollback does to a home folder. Here lib/dot/generations.sh does it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/lib/dot/generations.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-generations.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_DATA_HOME="$WORK/data" XDG_STATE_HOME="$WORK/state" DOTFILES_DIR="$WORK/none"
umask 022
ROOT="$(dot_gen_root)"

# folder NAME:SEQ:UNDONE...: make the backups folder hold these.
folder() {
  local entry name seq
  rm -rf "${ROOT:?}"
  mkdir -p "$ROOT"
  for entry in $1; do
    IFS=: read -r name seq _ <<<"$entry"
    mkdir "$ROOT/$name"
    [[ "$seq" == 0 ]] || echo "seq=$seq" >"$ROOT/$name/.backup_meta"
  done
}
one_line() { paste -sd' ' -; }

prune_row() {
  local order
  folder "$1"
  [[ -z "$3" ]] || printf '%s\n%s\n' "$3" "$3" >"$ROOT/.rollback"
  order="$(dot_gen_list | one_line)"
  DOTFILES_MAX_BACKUPS="$2" dot_gen_prune >/dev/null
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$order" "$(dot_gen_list | one_line)"
}
test_start "generations_are_listed_and_pruned_as_the_model_says"
proof_replay generations-prune prune_row

marks() {
  local name undone seq
  while IFS= read -r name; do
    seq="$(dot_gen_meta "$name" seq)"
    undone=-
    [[ ! -f "$ROOT/$name/.undone" ]] || undone="$(cat "$ROOT/$name/.undone")"
    echo "$name:${seq:-0}:$undone"
  done < <(dot_gen_list) | one_line
}
settle_row() {
  local i target
  folder "$1"
  for ((i = 0; i < $2; i++)); do
    target="$(dot_gen_default)"
    [[ -z "$target" ]] || _dot_gen_settle "$target" backup_9_pre_rollback
  done
  target="$(dot_gen_default)"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$(marks)" "${target:--}"
}
test_start "a_rollback_goes_one_further_back_each_time"
proof_replay generations-settle settle_row

# home PATH=NODE...: make $HOME hold these, parents first. A file's content
# and a symlink's target are numbers.
home() {
  local entry path node type a b
  rm -rf "${HOME:?}"
  mkdir -p "$HOME"
  for entry in $1; do
    path="$HOME/${entry%%=*}" node="${entry#*=}"
    IFS=: read -r type a b <<<"$node"
    case "$type" in
      file) echo "$b" >"$path" && chmod "$a" "${path:?}" ;;
      link) ln -s "$a" "$path" ;;
      dir) mkdir "$path" && chmod "$a" "${path:?}" ;;
    esac
  done
}
show_home() {
  local rel type out=""
  for rel in a a/b a/b/c d; do
    type="$(_dot_gen_type "$HOME/$rel")"
    case "$type" in
      file) type="file:$(_dot_gen_mode "$HOME/$rel"):$(cat "$HOME/$rel")" ;;
      link) type="link:$(readlink "$HOME/$rel")" ;;
      dir) type="dir:$(_dot_gen_mode "$HOME/$rel")" ;;
    esac
    out+="${out:+ }$rel=$type"
  done
  printf '%s' "$out"
}
rollback_row() {
  local name rel rc=0
  rm -rf "${ROOT:?}"
  home "$1"
  name="$(for rel in $2; do printf 'one\t%s\n' "$rel"; done | dot_gen_record pre_apply)"
  home "$3"
  dot_gen_rollback "$name" 2>/dev/null || rc=$?
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(show_home)" "$rc"
}
test_start "a_rollback_leaves_the_home_the_model_says"
proof_replay rollback rollback_row

print_summary
