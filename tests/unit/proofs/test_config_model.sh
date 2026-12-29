#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2317,SC2329
# proofs/Dotfiles/Config.lean says what `dot config sync`, `add`, `edit`,
# `save`, `init` and `import` hand on, and when they do nothing. Here the
# commands do it, with stand-ins that note what they are asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-config.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1 DOTFILES_SHOW_LOGO=0 LC_ALL=C GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME DOTFILES_DIR CHEZMOI_SOURCE_DIR GIT_DIR GIT_AI_PROVIDER DOTFILES_YES
mkdir -p "$HOME" "$WORK/stand"
stand_in() { cat >"$WORK/stand/$1" && chmod +x "${WORK:?}/stand/$1"; }
# chezmoi knows the source of two files, and notes everything else.
stand_in chezmoi <<'STUB'
#!/usr/bin/env bash
work="${0%/stand/*}"
if [[ "$1" == source-path ]]; then
  [[ $# == 2 && ("$2" == a || "$2" == "b c") ]]
  exit
fi
{ printf chezmoi; printf '|%s' "${@:2}"; } >>"$work/asked"
STUB
stand_in the-editor <<'STUB'
#!/usr/bin/env bash
work="${0%/stand/*}"
if [[ "$1" == "$work/source" ]]; then printf folder >>"$work/asked"; else tr '|' '\n' <"$work/edited" >"$1"; fi
STUB
export PATH="$WORK/stand:$PATH" EDITOR=the-editor

# split WORDS: the words between the | in args.
split() {
  local rest="$1|"
  args=()
  [[ "$1" != "-none-" ]] || return 0
  while [[ -n "$rest" ]]; do
    args+=("${rest%%|*}")
    rest="${rest#*|}"
  done
}
# in_config CODE ARG...: a function of config.sh, in a shell of its own.
in_config() {
  "${BASH:-bash}" -c 'set -euo pipefail; source "$1"; code="$2" work="$3"; shift 3; eval "$code"' _ \
    "$REPO_ROOT/plugins/config/libexec/config.sh" "$1" "$WORK" "${@:2}" 2>&1
}

sync_row() {
  local args out rc=0
  split "$1"
  out="$(in_config '
    said() { printf %s "$1"; shift; [[ $# == 0 ]] || printf "|%s" "$@"; }
    cmd_apply() { said apply "$@"; }
    cmd_diff() { said diff "$@"; }
    cmd_update() { said update "$@"; }
    cmd_sync "$@"' ${args[@]+"${args[@]}"})" || rc=$?
  [[ "$rc:$out" != 64:*"use one of them"* ]] || out=refused
  printf '%s\t%s\n' "$1" "$out"
}
test_start "sync_goes_where_the_model_goes"
proof_replay config-sync sync_row

files_row() {
  local args out rc=0
  split "$2"
  : >"$WORK/asked"
  out="$(in_config 'require_source_dir() { printf "%s\n" "$work/source"; }; "cmd_$1" "${@:2}"' "$1" ${args[@]+"${args[@]}"})" || rc=$?
  case "$rc" in
    0) out="$(<"$WORK/asked")" ;;
    64) out=usage ;;
    *) out="unmanaged:$(sed -n 's/.*to start, run: dot config add //p' <<<"$out")$(<"$WORK/asked")" ;;
  esac
  printf '%s\t%s\t%s\n' "$1" "$2" "$out"
}
test_start "files_are_handed_on_as_the_model_says"
proof_replay config-files files_row

# An agent that gives the answer of the row, or fails after a word of its own.
for agent in claude aider agy sgpt ollama; do
  stand_in "$agent" <<'STUB'
#!/usr/bin/env bash
work="${0%/stand/*}"
[[ "$0" == */sgpt ]] || cat >/dev/null
if [[ "$(<"$work/answer")" == failed ]]; then echo "feat: no credit left"; exit 1; fi
[[ "$(<"$work/answer")" == -none- ]] || tr '|' '\n' <"$work/answer"
STUB
done
save_row() {
  local before after=no-commit args=(--provider "$2")
  rm -rf "${WORK:?}/repo"
  git init -q "$WORK/repo" && cd "$WORK/repo" && git commit -q --allow-empty -m start || return 0
  [[ "$1" != yes ]] || { echo x >f && git add f; }
  before="$(git rev-parse HEAD)"
  printf '%s\n' "$3" >"$WORK/answer"
  [[ "$4" == - ]] || {
    args+=(--edit)
    if [[ "$4" == -none- ]]; then : >"$WORK/edited"; else printf '%s\n' "$4" >"$WORK/edited"; fi
  }
  case "$5" in silence) ;; enter) echo ;; *) printf '%s' "$5" ;; esac |
    "${BASH:-bash}" "$REPO_ROOT/defaults/dot_local/bin/executable_git-ai-commit" "${args[@]}" >/dev/null 2>&1
  if [[ "$(git rev-parse HEAD)" != "$before" ]]; then
    after="$(git log -1 --format=%B | paste -sd '|' -)"
    while [[ "$after" == *'|' ]]; do after="${after%|}"; done
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$after"
}
test_start "a_commit_is_made_when_the_model_makes_one"
proof_replay config-save save_row

init_row() {
  local args out rc=0 src="$WORK/init/source" aside
  split "$1"
  rm -rf "${WORK:?}/init"
  mkdir "$WORK/init"
  case "$2" in
    empty-folder) mkdir "$src" ;;
    folder) mkdir "$src" && echo mine >"$src/f" ;;
    file) echo mine >"$src" ;;
    link-to-nothing) ln -s nowhere "$src" ;;
  esac
  : >"$WORK/asked"
  out="$(CHEZMOI_SOURCE_DIR="$src" "${BASH:-bash}" -c 'set -euo pipefail; source "$1"; agreed="$2" work="$3"; shift 3
      ui_confirm() { [[ "$3" == 1 || "$agreed" == yes ]]; }
      _init_apply() { printf ,apply >>"$work/asked"; }
      _init_other_source() { :; }
      cmd_init "$@"' _ "$REPO_ROOT/plugins/config/libexec/init.sh" "$3" "$WORK" ${args[@]+"${args[@]}"} 2>&1)" ||
    rc=$?
  if [[ -s "$WORK/asked" ]]; then
    aside="$(find "$WORK/init" -maxdepth 1 -name 'source.bak.*')"
    out="$(sed "s#^chezmoi|--source|$src|#run:#; s#\(,apply\)\{0,1\}\$#${aside:+,aside}\1#" "$WORK/asked")"
    # What was there is whole under its new name.
    case "$2" in
      folder) [[ "$(cat "$aside/f")" == mine ]] ;;
      file) [[ "$(cat "$aside")" == mine ]] ;;
      link-to-nothing) [[ -L "$aside" ]] ;;
    esac || out="$out, and what was there is lost"
  else
    case "$rc:$out" in
      0:Usage*) out=help ;;
      0:*Dry-run*) out="preview:$(sed -n 's/.*Source URL *//p' <<<"$out")" ;;
      *"pass --force to overwrite"*) out=taken ;;
      1:*"Trust"*"aborted by user"*) out=untrusted ;;
      64:* | 2:* | 1:*"Too many"* | 1:*"missing <user"*) out=wrong ;;
      *) out="$rc:$out" ;;
    esac
  fi
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$out"
}
test_start "a_repository_is_run_when_the_model_says"
proof_replay config-init init_row

# tar lists what the row says is in the bundle, and unpacks nothing.
stand_in tar <<'STUB'
#!/usr/bin/env bash
work="${0%/stand/*}"
case " $* " in
  *" -tf "*) cat "$work/members" ;;
  *) echo unpacked >>"$work/asked" ;;
esac
STUB
stand_in zstd </dev/null
: >"$WORK/bundle.tar.zst"
import_row() {
  local args out rc=0 set=() yes=() roots
  split "$2"
  : >"$WORK/asked"
  : >"$WORK/members"
  [[ ${#args[@]} == 0 ]] || printf '%s\n' "${args[@]}" >"$WORK/members"
  [[ "$1" == - ]] || set=(DOTFILES_DIR="$1")
  [[ "$3" != yes ]] || yes=(--yes)
  out="$(env ${set[@]+"${set[@]}"} HOME=/h/u DOTFILES_NONINTERACTIVE=1 "${BASH:-bash}" "$REPO_ROOT/scripts/ops/bundle-restore.sh" \
    "$WORK/bundle.tar.zst" ${yes[@]+"${yes[@]}"} 2>&1 </dev/null)" || rc=$?
  roots="$(sed -n 's/.*Overwrites: //p' <<<"$out" | LC_ALL=C sort | paste -sd , -)"
  case "$rc:$(<"$WORK/asked"):$out" in
    0:unpacked:*) out="restored:$roots" ;;
    1::*"must be an absolute path"*) out=bad-checkout ;;
    1::*"is empty"*) out=empty ;;
    1::*", outside what"*) out="stray:$(sed -n 's/.*bundle.tar.zst holds \(.*\), outside what.*/\1/p' <<<"$out")" ;;
    1::*"nothing changed"*) out="declined:$roots" ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$out"
}
test_start "a_bundle_is_restored_when_the_model_says"
proof_replay config-import import_row

print_summary
