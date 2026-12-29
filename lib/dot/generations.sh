#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by scripts/ops/{chezmoi-apply,rollback}.sh, plugins/doctor/libexec/
# restore.sh and defaults/run_before_00-generation.sh.tmpl; inherits
# set -euo pipefail. Bash 3.2 compatible.
#
# Generations: what an apply is about to change, saved before it changes it,
# so `dot doctor rollback` puts exactly that back. One generation is one
# directory in $XDG_DATA_HOME/dotfiles/backups (0700), named
# backup_<time>_<reason>:
#
#   <path>            the file or symlink as it was, at its path under $HOME
#   .backup_manifest  TYPE<TAB>MODE<TAB>SHA-256<TAB>PATH for every path;
#                     TYPE is file, link, dir or absent (the apply created it)
#   .backup_meta      key=value: reason, seq (their order), manifest_sha256
#   .undone           a rollback went past it; names that rollback's safety copy
#
# Recording fills .partial.<pid> and renames it, so a generation is there in
# full or not at all, and the apply starts only after the rename. A rollback
# checks every saved copy, saves the present state as a pre_rollback
# generation, writes .rollback (target and safety copy), replaces each path by
# rename, verifies them all and removes .rollback. Killed before .rollback
# exists, it has changed nothing; killed after, `dot doctor rollback` finishes
# it. Backups from older versions have no manifest: their files are restored,
# but what the apply created then is not known, so it stays.

[[ "${_DOT_GENERATIONS_LOADED:-0}" == "1" ]] && return 0
_DOT_GENERATIONS_LOADED=1

# shellcheck source=lock.sh
source "$(dirname "${BASH_SOURCE[0]}")/lock.sh"
# shellcheck source=source-tree.sh
source "$(dirname "${BASH_SOURCE[0]}")/source-tree.sh"

_DOT_GEN_MANIFEST=.backup_manifest
_DOT_GEN_META=.backup_meta
# The chezmoi to ask for the status; the hook adds the running one's flags.
_DOT_GEN_CHEZMOI=(chezmoi)
# Set by dot_gen_rollback: the generation that undoes it, and the directories
# it left because they hold files the apply did not create.
DOT_GEN_SAFETY=""
DOT_GEN_KEPT=()

# dot_gen_root — print the folder that holds the generations (the backups an apply makes).
dot_gen_root() {
  printf '%s/dotfiles/backups\n' "${XDG_DATA_HOME:-$HOME/.local/share}"
}

_dot_gen_err() {
  printf 'dot: %s\n' "$*" >&2
}

# dot_gen_lock: one writer of generations at a time, for as long as this
# process runs. Call it from the program itself, not from a $(...).
dot_gen_lock() {
  DOT_LOCK_WAIT="${DOT_LOCK_WAIT:-30}" dot_lock generations
}

# --- Reading one path -------------------------------------------------------

_dot_gen_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum
  else
    shasum -a 256
  fi
}

# _dot_gen_sum PATH: SHA-256 of a file's content or of a symlink's target.
_dot_gen_sum() {
  local out
  if [[ -L "$1" ]]; then
    out="$(readlink "$1" | _dot_gen_sha256)" || return 1
  else
    out="$(_dot_gen_sha256 <"$1")" || return 1
  fi
  printf '%s\n' "${out%% *}"
}

_dot_gen_mode() {
  stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"
}

# _dot_gen_type PATH: file, link, dir, absent or special (a socket, say).
_dot_gen_type() {
  if [[ -L "$1" ]]; then
    echo link
  elif [[ -f "$1" ]]; then
    echo file
  elif [[ -d "$1" ]]; then
    echo dir
  elif [[ -e "$1" ]]; then
    echo special
  else
    echo absent
  fi
}

# _dot_gen_matches TYPE MODE SUM REL: $HOME/REL is as the manifest line says.
_dot_gen_matches() {
  local path="$HOME/$4"
  [[ "$(_dot_gen_type "$path")" == "$1" ]] || return 1
  case "$1" in
    file | dir) [[ "$(_dot_gen_mode "$path")" == "$2" ]] || return 1 ;;
  esac
  case "$1" in
    file | link) [[ "$(_dot_gen_sum "$path")" == "$3" ]] || return 1 ;;
  esac
}

# --- Recording --------------------------------------------------------------

# _dot_gen_copy SRC DST: copy a file (mode and time kept) or a symlink.
_dot_gen_copy() {
  mkdir -p "${2%/*}" || return 1
  if [[ -L "$1" ]]; then
    ln -s "$(readlink "$1")" "$2"
  else
    cp -p "$1" "$2"
  fi
}

# _dot_gen_put DIR REL: save $HOME/REL as it is now in DIR.
_dot_gen_put() {
  local src="$HOME/$2" type mode=- sum=-
  if [[ "$2" == *$'\n'* ]]; then
    _dot_gen_err "cannot save a name with a line break: $src"
    return 1
  fi
  type="$(_dot_gen_type "$src")"
  case "$type" in
    special) return 0 ;; # a socket or a pipe: nothing to put back
    file | link)
      [[ ! -e "$1/$2" && ! -L "$1/$2" ]] || return 0 # listed twice
      _dot_gen_copy "$src" "$1/$2" && sum="$(_dot_gen_sum "$1/$2")" || return 1
      ;;
  esac
  case "$type" in
    file | dir) mode="$(_dot_gen_mode "$src")" || return 1 ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "$type" "$mode" "$sum" "$2" >>"$1/$_DOT_GEN_MANIFEST"
}

# _dot_gen_put_tree DIR REL: REL and, when it is a directory, all it holds.
_dot_gen_put_tree() {
  local path
  if [[ ! -d "$HOME/$2" || -L "$HOME/$2" ]]; then
    _dot_gen_put "$1" "$2"
    return
  fi
  find "$HOME/$2" -print0 >"$1/.list" || return 1
  while IFS= read -r -d '' path; do
    _dot_gen_put "$1" "${path#"$HOME"/}" || return 1
  done <"$1/.list"
  rm -f "${1:?}/.list"
}

# _dot_gen_under_link LINKS REL: a parent of REL is in the list LINKS. What
# lies behind a symlink is not at that path once the symlink is back.
_dot_gen_under_link() {
  local parent="$2"
  while [[ "$parent" == */* ]]; do
    parent="${parent%/*}"
    [[ "$1" != *$'\n'"$parent"$'\n'* ]] || return 0
  done
  return 1
}

# _dot_gen_fill DIR: save each path on stdin, lines of one|tree<TAB>REL.
_dot_gen_fill() {
  local kind rel links=$'\n'
  : >"$1/$_DOT_GEN_MANIFEST" || return 1 # mutation: ignore equivalent: _dot_gen_seal fails on a missing manifest too
  while IFS=$'\t' read -r kind rel; do
    [[ -n "$rel" ]] || continue
    ! _dot_gen_under_link "$links" "$rel" || continue
    [[ ! -L "$HOME/$rel" ]] || links+="$rel"$'\n'
    if [[ "$kind" == tree ]]; then
      _dot_gen_put_tree "$1" "$rel" || return 1
    else
      _dot_gen_put "$1" "$rel" || return 1
    fi
  done
}

# dot_gen_meta NAME KEY: a value from a generation's .backup_meta, or nothing.
dot_gen_meta() {
  local key value file
  file="$(dot_gen_root)/$1/$_DOT_GEN_META"
  [[ -f "$file" ]] || return 0
  while IFS='=' read -r key value; do
    [[ "$key" != "$2" ]] || {
      printf '%s\n' "$value"
      return 0
    }
  done <"$file"
}

# _dot_gen_count DIR TYPE...: how many manifest lines are of those types.
_dot_gen_count() {
  local dir="$1"
  shift
  awk -F'\t' -v types=" $* " 'index(types, " " $1 " ") { n++ } END { print n + 0 }' "$dir/$_DOT_GEN_MANIFEST"
}

# _dot_gen_source: what the apply reads, as a line of .backup_meta: the release
# of a mise install, else the commit of the checkout. In chezmoi's own hook the
# source is $CHEZMOI_SOURCE_DIR.
_dot_gen_source() {
  local source="${CHEZMOI_SOURCE_DIR:-}"
  [[ -d "$source" ]] || source="$(dot_applied_tree "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)")" || source=""
  if dot_source_is_mise "$source/"; then
    source="${source##*/github-sebastienrousseau-dotfiles/}"
    printf 'release=%s\n' "${source%%/*}"
  else
    printf 'git_commit=%s\n' "$(git -C "${source:-/}" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  fi
}

# _dot_gen_seal DIR REASON STAMP: write .backup_meta.
_dot_gen_seal() {
  local seq=0 name n sum
  while IFS= read -r name; do
    n="$(dot_gen_meta "$name" seq)"
    [[ ! "$n" =~ ^[0-9]+$ ]] || ((n <= seq)) || seq="$n"
  done < <(dot_gen_list)
  sum="$(_dot_gen_sum "$1/$_DOT_GEN_MANIFEST")" || return 1
  {
    printf 'timestamp=%s\nreason=%s\nseq=%s\n' "$3" "$2" "$((seq + 1))"
    _dot_gen_source
    printf 'files_backed_up=%s\n' "$(_dot_gen_count "$1" file link)"
    printf 'files_new=%s\n' "$(_dot_gen_count "$1" absent)"
    printf 'manifest_sha256=%s\n' "$sum"
  } >"$1/$_DOT_GEN_META"
}

# _dot_gen_publish DIR REASON STAMP: give the finished DIR its name.
_dot_gen_publish() {
  local root="${1%/*}" name="backup_$3_$2" n=2
  while [[ -e "$root/$name" ]]; do
    name="backup_$3_$2_$n"
    n=$((n + 1))
  done
  mv "${1:?}" "${root:?}/$name" && printf '%s\n' "$name"
}

# _dot_gen_sweep ROOT: remove what a killed recording or pruning left.
_dot_gen_sweep() {
  local left
  for left in "$1"/.partial.* "$1"/.trash.*; do
    [[ ! -d "$left" ]] || rm -rf -- "${left:?}"
  done
}

# dot_gen_record REASON: save the paths on stdin (one|tree<TAB>REL) as a new
# generation and print its name. On failure nothing is left and it returns 1.
dot_gen_record() (
  umask 077
  root="$(dot_gen_root)"
  stamp="$(date +%Y%m%d_%H%M%S)"
  tmp="$root/.partial.$$"
  if mkdir -p "$root" && chmod 700 "$root" && _dot_gen_sweep "$root" && mkdir "$tmp" &&
    _dot_gen_fill "$tmp" && _dot_gen_seal "$tmp" "$1" "$stamp" &&
    _dot_gen_publish "$tmp" "$1" "$stamp"; then
    exit 0
  fi
  rm -rf -- "${tmp:?}"
  _dot_gen_err "could not save a generation in $root"
  exit 1
)

# _dot_gen_dir_goes REL: REL is a directory now and will not be one after
# the apply, so all it holds goes with it.
_dot_gen_dir_goes() {
  [[ -d "$HOME/$1" && ! -L "$HOME/$1" ]] || return 1
  ! "${_DOT_GEN_CHEZMOI[@]}" managed --include=dirs 2>/dev/null | grep -Fx -- "$1" >/dev/null
}

# _dot_gen_from_status: `chezmoi status` on stdin, as dot_gen_record's input.
# The second column is what an apply does: A creates, D deletes, M modifies.
_dot_gen_from_status() {
  local line rel kind
  while IFS= read -r line; do
    rel="${line:3}"
    case "${line:1:1}" in
      A) kind=one ;;
      D) kind=tree ;;
      M) if _dot_gen_dir_goes "$rel"; then kind=tree; else kind=one; fi ;;
      *) continue ;;
    esac
    printf '%s\t%s\n' "$kind" "$rel"
  done
}

# _dot_gen_status ARG...: `chezmoi status ARG...`. A failure is chezmoi's own
# message and 1, unless the apply goes on after errors too (--keep-going):
# what the status cannot work out, that apply cannot change.
_dot_gen_status() {
  local out
  if ! out="$("${_DOT_GEN_CHEZMOI[@]}" status --exclude=scripts "$@" 2>/dev/null)"; then
    if [[ " $* " != *" --keep-going "* && " $* " != *" -k "* ]]; then
      "${_DOT_GEN_CHEZMOI[@]}" status --exclude=scripts "$@" >/dev/null || true
      return 1
    fi
  fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

# dot_gen_record_apply REASON ARG...: save what `chezmoi apply ARG...` would
# change. Prints the generation's name, or nothing when there is nothing to
# change. Returns 1, and the apply must not run, when it cannot be saved or
# an interrupted rollback has not been finished.
dot_gen_record_apply() {
  local reason="$1" status lines
  shift
  if [[ -n "$(dot_gen_pending)" ]]; then
    _dot_gen_err "a rollback to $(dot_gen_pending) was interrupted; finish it first: dot doctor rollback"
    return 1
  fi
  status="$(_dot_gen_status "$@")" || {
    _dot_gen_err "chezmoi cannot tell what the apply changes, so nothing was saved"
    return 1
  }
  lines="$(_dot_gen_from_status <<<"$status")"
  [[ -n "$lines" ]] || return 0
  dot_gen_record "$reason" <<<"$lines"
}

# --- Choosing and pruning ---------------------------------------------------

# dot_gen_list: every backup's name, newest first: by seq, then, for those of
# older versions, by the time in the name (backup-<time> is one of them too).
dot_gen_list() {
  local root dir name seq
  root="$(dot_gen_root)"
  for dir in "$root"/backup[-_]*; do
    [[ -d "$dir" && ! -L "$dir" ]] || continue
    name="${dir##*/}"
    seq="$(dot_gen_meta "$name" seq)"
    [[ "$seq" =~ ^[0-9]+$ ]] || seq=0
    printf '%s\t%s\t%s\n' "$seq" "${name#backup?}" "$name"
  done | LC_ALL=C sort -t $'\t' -k1,1nr -k2,2r | cut -f3
}

# dot_gen_default: what a rollback without a number goes back to: the newest
# generation no rollback has gone past. Run again, it goes one further back.
dot_gen_default() {
  local root name
  root="$(dot_gen_root)"
  while IFS= read -r name; do
    [[ "$name" != *_pre_rollback* && ! -e "$root/$name/.undone" ]] || continue
    printf '%s\n' "$name"
    return 0
  done < <(dot_gen_list)
}

# dot_gen_prune: keep the newest DOTFILES_MAX_BACKUPS (10) and the two an
# unfinished rollback needs. Prints the names it removed.
dot_gen_prune() {
  local root name n=0 max="${DOTFILES_MAX_BACKUPS:-10}" needed
  [[ "$max" =~ ^[1-9][0-9]*$ ]] || max=10
  root="$(dot_gen_root)"
  needed=" $(dot_gen_pending) $(_dot_gen_pending_safety) "
  while IFS= read -r name; do
    [[ "$name" == backup_* ]] || continue # backup-<time> was never pruned
    n=$((n + 1))
    ((n > max)) && [[ "$needed" != *" $name "* ]] || continue
    mv "${root:?}/$name" "${root:?}/.trash.$name" && printf '%s\n' "$name"
  done < <(dot_gen_list)
  _dot_gen_sweep "$root"
}

# --- Rolling back -----------------------------------------------------------

# _dot_gen_journal N: line N of .rollback while the generation it names is
# still there: 1 the target, 2 the safety copy.
_dot_gen_journal() {
  local root target
  root="$(dot_gen_root)"
  [[ -f "$root/.rollback" ]] || return 0
  target="$(sed -n 1p "$root/.rollback")"
  [[ -z "$target" || ! -d "$root/$target" ]] || sed -n "$1p" "$root/.rollback"
}

# dot_gen_pending: the generation an interrupted rollback was going to.
dot_gen_pending() { _dot_gen_journal 1; }
_dot_gen_pending_safety() { _dot_gen_journal 2; }

# _dot_gen_old_manifest DIR: a manifest line for each file and symlink in a
# backup that has none.
_dot_gen_old_manifest() {
  local path rel mode
  while IFS= read -r -d '' path; do
    rel="${path#"$1"/}"
    [[ "$rel" != "$_DOT_GEN_META" && "$rel" != .undone ]] || continue
    mode=-
    [[ -L "$path" ]] || mode="$(_dot_gen_mode "$path")"
    printf '%s\t%s\t%s\t%s\n' "$(_dot_gen_type "$path")" "$mode" "$(_dot_gen_sum "$path")" "$rel"
  done < <(find "$1" \( -type f -o -type l \) -print0)
}

# dot_gen_manifest NAME: its manifest, checked against .backup_meta.
dot_gen_manifest() {
  local dir want
  dir="$(dot_gen_root)/$1"
  want="$(dot_gen_meta "$1" manifest_sha256)"
  if [[ -z "$want" && ! -f "$dir/$_DOT_GEN_MANIFEST" ]]; then
    _dot_gen_old_manifest "$dir"
  elif [[ "$(_dot_gen_sum "$dir/$_DOT_GEN_MANIFEST" 2>/dev/null)" == "$want" ]]; then
    cat "$dir/$_DOT_GEN_MANIFEST"
  else
    _dot_gen_err "$1 is damaged: its manifest is missing or has changed"
    return 1
  fi
}

# _dot_gen_check NAME MANIFEST: every saved copy is what was saved.
_dot_gen_check() {
  local dir type mode sum rel
  dir="$(dot_gen_root)/$1"
  while IFS=$'\t' read -r type mode sum rel; do
    [[ "$type" == file || "$type" == link ]] || continue
    if [[ "$(_dot_gen_sum "$dir/$rel" 2>/dev/null)" != "$sum" ]]; then
      _dot_gen_err "$1 is damaged: its copy of $rel is missing or has changed"
      return 1
    fi
  done <<<"$2"
}

# dot_gen_diff NAME: what a rollback to NAME would do now, one line for each
# path that differs: restore<TAB>PATH or remove<TAB>PATH.
dot_gen_diff() {
  local manifest type mode sum rel action
  manifest="$(dot_gen_manifest "$1")" || return 1
  while IFS=$'\t' read -r type mode sum rel; do
    [[ -n "$rel" ]] && ! _dot_gen_matches "$type" "$mode" "$sum" "$rel" || continue
    action=restore
    [[ "$type" != absent ]] || action=remove
    printf '%s\t%s\n' "$action" "$rel"
  done <<<"$manifest"
}

# _dot_gen_safety_lines: a manifest on stdin, as dot_gen_record's input. A
# directory now where a file or symlink goes back is saved with all it holds.
_dot_gen_safety_lines() {
  local type mode sum rel
  while IFS=$'\t' read -r type mode sum rel; do
    case "$type" in
      file | link) printf 'tree\t%s\n' "$rel" ;;
      dir | absent) printf 'one\t%s\n' "$rel" ;;
    esac
  done
}

# _dot_gen_swap SRC DEST: put a copy of SRC in DEST's place by rename.
_dot_gen_swap() {
  local dest="${2:?}" tmp="${2%/*}/.dot-rollback.tmp"
  if [[ -d "$dest" && ! -L "$dest" ]]; then
    rm -rf -- "${dest:?}" || return 1 # the safety copy holds it
  fi
  rm -f "${tmp:?}" && _dot_gen_copy "$1" "$tmp" || return 1
  # mv onto a symlink to a directory would move into that directory.
  [[ ! -L "$dest" ]] || rm -f "${dest:?}" || return 1
  mv -f "${tmp:?}" "${dest:?}"
}

# _dot_gen_put_back DIR TYPE MODE SUM REL: make $HOME/REL what DIR holds.
_dot_gen_put_back() {
  local dest="${HOME:?}/${5:?}"
  ! _dot_gen_matches "$2" "$3" "$4" "$5" || return 0
  if [[ "$2" != dir ]]; then
    _dot_gen_swap "$1/$5" "$dest"
    return
  fi
  [[ -d "$dest" && ! -L "$dest" ]] || rm -f "${dest:?}" || return 1
  mkdir -p "$dest"
}

# _dot_gen_take_away REL: remove what the apply created. A directory that
# now holds something else stays.
_dot_gen_take_away() {
  local dest="${HOME:?}/${1:?}"
  case "$(_dot_gen_type "$dest")" in
    absent) ;;
    dir) rmdir "$dest" 2>/dev/null || DOT_GEN_KEPT+=("$dest") ;;
    *) rm -f "${dest:?}" ;;
  esac
}

# _dot_gen_reversed ACTION MANIFEST: from the last line to the first, so
# children before parents: absent takes away what the apply created, dir gives
# directories their mode back (last of all, since one may forbid writing).
_dot_gen_reversed() {
  local type mode sum rel
  while IFS=$'\t' read -r type mode sum rel; do
    [[ "$type" == "$1" ]] || continue
    if [[ "$1" == absent ]]; then
      _dot_gen_take_away "$rel" || true
    elif ! _dot_gen_matches "$type" "$mode" - "$rel"; then
      chmod "$mode" "${HOME:?}/${rel:?}" || true
    fi
  done < <(awk '{ line[NR] = $0 } END { for (i = NR; i > 0; i--) print line[i] }' <<<"$2")
}

# _dot_gen_replace DIR MANIFEST: created paths go, then the others come back,
# parents first. What fails is left for _dot_gen_verify to name.
_dot_gen_replace() {
  local type mode sum rel
  _dot_gen_reversed absent "$2"
  while IFS=$'\t' read -r type mode sum rel; do
    [[ -z "$rel" || "$type" == absent ]] ||
      _dot_gen_put_back "$1" "$type" "$mode" "$sum" "$rel" || true
  done <<<"$2"
  _dot_gen_reversed dir "$2"
}

# _dot_gen_verify MANIFEST: every path is as the manifest says, apart from
# the directories in DOT_GEN_KEPT.
_dot_gen_verify() {
  local type mode sum rel rc=0
  while IFS=$'\t' read -r type mode sum rel; do
    [[ -n "$rel" ]] && ! _dot_gen_matches "$type" "$mode" "$sum" "$rel" || continue
    [[ "$type" != absent || ! -d "$HOME/$rel" || -L "$HOME/$rel" ]] || continue
    _dot_gen_err "not restored: $HOME/$rel"
    rc=1
  done <<<"$1"
  return "$rc"
}

# _dot_gen_settle TARGET SAFETY: the rollback is done. Mark what it went past,
# unmark what going back to a safety copy brings back, drop the journal.
_dot_gen_settle() {
  local root name mark passed=0
  root="$(dot_gen_root)"
  while IFS= read -r name; do
    mark="$root/$name/.undone"
    if [[ -f "$mark" && "$(cat "$mark")" == "$1" ]]; then
      rm -f "${mark:?}"
    elif [[ "$passed" == 0 && "$name" != *_pre_rollback* && ! -e "$mark" ]]; then
      printf '%s\n' "$2" >"$mark"
    fi
    [[ "$name" != "$1" ]] || passed=1
  done < <(dot_gen_list)
  rm -f "${root:?}/.rollback"
}

# _dot_gen_begin NAME MANIFEST: save the present state and write the journal,
# unless the journal says that is done. Sets DOT_GEN_SAFETY.
_dot_gen_begin() {
  local root
  root="$(dot_gen_root)"
  DOT_GEN_SAFETY="$(_dot_gen_pending_safety)"
  [[ "$(dot_gen_pending)" != "$1" || ! -d "$root/$DOT_GEN_SAFETY" ]] || return 0
  DOT_GEN_SAFETY="$(_dot_gen_safety_lines <<<"$2" | dot_gen_record pre_rollback)" || return 1
  printf '%s\n%s\n' "$1" "$DOT_GEN_SAFETY" >"$root/.rollback.new" &&
    mv -f "${root:?}/.rollback.new" "${root:?}/.rollback"
}

# dot_gen_rollback NAME: put back what NAME saved and verify it. Returns 1
# with nothing changed when NAME is damaged or the present state cannot be
# saved; 1 with .rollback kept when a path could not be put back, so the
# same command tries again.
dot_gen_rollback() {
  local manifest
  manifest="$(dot_gen_manifest "$1")" && _dot_gen_check "$1" "$manifest" || return 1
  _dot_gen_begin "$1" "$manifest" || return 1
  DOT_GEN_KEPT=()
  _dot_gen_replace "$(dot_gen_root)/$1" "$manifest"
  _dot_gen_verify "$manifest" || return 1
  _dot_gen_settle "$1" "$DOT_GEN_SAFETY"
}

# dot_gen_restore_file NAME REL: put back one saved file, checked against the
# manifest.
dot_gen_restore_file() {
  local manifest line
  manifest="$(dot_gen_manifest "$1")" || return 1
  line="$(REL="$2" awk -F'\t' '$4 == ENVIRON["REL"]' <<<"$manifest")"
  [[ -n "$line" ]] && _dot_gen_check "$1" "$line" || return 1
  _dot_gen_swap "$(dot_gen_root)/$1/$2" "$HOME/$2" && _dot_gen_verify "$line"
}

# --- The hook ---------------------------------------------------------------

# dot_gen_hook: called by defaults/run_before_00-generation.sh.tmpl, so before
# every full `chezmoi apply`, whichever command started it. DOT_GENERATION is
# set by a dot command that recorded this apply itself.
dot_gen_hook() {
  local name
  local -a args=()
  [[ "${DOTFILES_BACKUP_ON_APPLY:-1}" == 1 && -z "${DOT_GENERATION:-}" ]] || return 0
  if [[ ! "$CHEZMOI_DEST_DIR" -ef "$HOME" ]]; then
    echo "dot: nothing saved for a rollback: this apply writes to $CHEZMOI_DEST_DIR, not $HOME"
    return 0
  fi
  # The running chezmoi holds the lock on its state file. The effect of an
  # apply does not depend on it, so this one gets a file that does not exist
  # (reading the status creates none).
  _DOT_GEN_CHEZMOI=("$CHEZMOI_EXECUTABLE" --no-tty --source "$CHEZMOI_SOURCE_DIR"
    --destination "$CHEZMOI_DEST_DIR" --persistent-state "$(dot_gen_root)/.no-state")
  [[ ! -f "${CHEZMOI_CONFIG_FILE:-}" ]] || _DOT_GEN_CHEZMOI+=(--config "$CHEZMOI_CONFIG_FILE")
  case " ${CHEZMOI_ARGS:-} " in *" --keep-going "* | *" -k "*) args=(--keep-going) ;; esac
  dot_gen_lock || return 1
  name="$(dot_gen_record_apply pre_apply ${args[@]+"${args[@]}"})" || {
    _dot_gen_err "apply stopped before changing anything (DOTFILES_BACKUP_ON_APPLY=0 applies without a way back)"
    return 1
  }
  [[ -n "$name" ]] || return 0
  dot_gen_prune >/dev/null
  echo "dot: saved what this apply changes in $name; undo it with: dot doctor rollback"
}
