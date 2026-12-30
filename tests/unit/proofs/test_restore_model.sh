#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2317,SC2329
# proofs/Dotfiles/Restore.lean says when `dot doctor restore --git` goes on,
# and where the work in each file is then. Here plugins/doctor/libexec/restore.sh
# decides it, and real git puts the files of the other commit in place.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-restore.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
unset GIT_DIR GIT_WORK_TREE XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
mkdir -p "$HOME" "$WORK/bin"
# The script asks chezmoi for its source when it is loaded: there is none.
printf '#!/bin/sh\nexit 1\n' >"$WORK/bin/chezmoi"
chmod +x "${WORK:?}/bin/chezmoi"
PATH="$WORK/bin:$PATH"

SOURCE="$WORK/tree"
fixture_git() { git -C "$SOURCE" "$@"; }
put() { # put PATH TEXT
  mkdir -p "$(dirname "$SOURCE/$1")" && printf '%s\n' "$2" >"$SOURCE/$1"
}
git init -q -b main "$SOURCE"
for file in a b/c "with space/d"; do put "$file" theirs; done
fixture_git add -A && fixture_git commit -q -m theirs
THEIRS="$(fixture_git rev-parse HEAD)"
fixture_git rm -q -r . && fixture_git commit -q --allow-empty -m nothing
mkdir -p "$SOURCE" # git takes an empty folder away
mv "$SOURCE" "$WORK/start"

add() { # add WORD PATH: a file of that kind
  case "$1" in
    changed) put "$2" mine ;;
    staged) put "$2" mine && fixture_git add -- "./$2" ;;
    deleted) rm -f "${SOURCE:?}/$2" ;;
    marked) fixture_git update-index --assume-unchanged -- "./$2" ;;
    hidden) fixture_git update-index --assume-unchanged -- "./$2" && put "$2" mine ;;
    skipped) fixture_git update-index --skip-worktree -- "./$2" && put "$2" mine ;;
    untracked) put "$2" mine ;;
    ignored) put "$2" mine && printf '%s\n' "/$2" >>"$SOURCE/.git/info/exclude" ;;
  esac
}
fate() { # fate WORD PATH: where what was in it is now
  local want=mine
  case "$1" in committed | marked | deleted) want=old ;; esac
  if [[ -f "$SOURCE/$2" && "$(cat "$SOURCE/$2")" == "$want" ]]; then
    echo there
  elif [[ "$(fixture_git show "refs/stash:$2" 2>/dev/null)" == mine ]]; then
    echo stash
  else
    echo gone
  fi
}

# go_back: decide, and let git do it.
go_back() {
  "${BASH:-bash}" -c 'set -euo pipefail
    source "$1"
    SOURCE="$2" GIT_COMMIT="$3"
    keep_local_changes REF
    git -C "$SOURCE" checkout -q "$GIT_COMMIT" -- .' _ "$REPO_ROOT/plugins/doctor/libexec/restore.sh" "$SOURCE" "$THEIRS" 2>&1
}
restore_row() {
  local file files=() out said="" fates=""
  rm -rf "${SOURCE:?}"
  cp -R "$WORK/start" "$SOURCE"
  while IFS= read -r file; do [[ -z "$file" ]] || files+=("$file"); done < <(tr ';' '\n' <<<"$2")
  for file in ${files[@]+"${files[@]}"}; do
    case "$file" in untracked:* | ignored:*) ;; *) put "${file#*:}" old ;; esac
  done
  fixture_git add -A && fixture_git commit -q --allow-empty -m old
  for file in ${files[@]+"${files[@]}"}; do add "${file%%:*}" "${file#*:}"; done
  case "$1" in
    broken-index) echo broken >"$SOURCE/.git/index" ;;
    any-case) fixture_git config core.ignorecase true ;;
    no-stash) mkdir -p "$SOURCE/.git/refs/stash/taken" && echo x >"$SOURCE/.git/refs/stash/taken/x" ;;
  esac
  if out="$(go_back)"; then
    said=go
    fates="$(for file in ${files[@]+"${files[@]}"}; do fate "${file%%:*}" "${file#*:}"; done | paste -sd' ' -)"
  else
    said="$(sed -n -e 's/.*restored: git could not say.*/no-answer/p' -e 's/.*restored: \(.*\) is not in git here.*/in-the-way:\1/p' \
      -e 's/.*uncommitted changes could not be saved.*/unsaved/p' <<<"$out")"
  fi
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "${said:-$out}" "$fates"
}
test_start "a_restore_keeps_what_the_model_says"
proof_replay restore restore_row

# As a Mac's disk compares them, on any disk.
clash_row() {
  local found
  found="$({ tr ';' '\n' <<<"$2" | sed 's/^/t/' && printf 'm%s\n' "$3"; } |
    "${BASH:-bash}" -c 'source "$1"; first_clash "$2"' _ "$REPO_ROOT/plugins/doctor/libexec/restore.sh" "$1")"
  [[ "$found" != "$3" ]] || found=clash
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${found:-free}"
}
test_start "names_clash_as_the_model_says"
proof_replay restore-names clash_row

print_summary
