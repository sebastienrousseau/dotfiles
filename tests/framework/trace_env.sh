#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Keeps the coverage run's tracing (tools/ci/run-coverage.sh) alive where a
# test would lose it. Outside a coverage run all of this does nothing more
# than the plain command would.
#
#   env -i "${TRACE_ENV[@]}" bash …   env -i drops the tracer's variables
#   trace_copy SRC DEST               cp, and the lines DEST runs count for SRC;
#                                     a folder goes whole, with all in it
#   trace_as DEST SRC                 the same for a DEST made in another way, whose
#                                     lines stand where they do in SRC
#   trace_moved SRC DEST FROM TO      the same for a copy in which the path FROM is
#                                     TO: a system folder a test cannot write to
#   trace_functions SRC DEST NAME...  the functions NAME of SRC alone, each on its
#                                     own lines, for a script that runs when sourced
#   trace_rc FILE RC                  a --rcfile that reads RC, for `bash -i`,
#                                     which ignores BASH_ENV
#   trace_zsh                         code for `zsh -c`: what follows it is traced,
#                                     and its messages go where the trace does
#   trace_code FILE CODE              CODE for `bash -i -c '. FILE'`
#
# An interactive bash numbers a function's lines from the function's own start,
# unless a file is being read (bash 3.2 even then). So only what RC and FILE run is traced, and not
# what a shell with a prompt does later.

# Never empty: bash 3.2 calls an empty array unbound under `set -u`.
TRACE_ENV=(TRACED=1)
for _trace_name in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!_trace_name:-}" ]] || TRACE_ENV+=("$_trace_name=${!_trace_name}")
done
unset _trace_name

trace_copy() {
  local dest="$2" file
  [[ ! -d "$dest" ]] || dest="${dest%/}/${1##*/}"
  if [[ ! -d "$1" ]]; then
    cp "$1" "$dest" || return 1
    trace_as "$dest" "$1"
    return
  fi
  cp -R "$1" "$dest" || return 1
  [[ -n "${COV_TRACE_FILE:-}" ]] || return 0
  while IFS= read -r file; do
    trace_as "$dest/$file" "$1/$file"
  done < <(cd "$1" && find . -type f | sed 's|^\./||')
}

trace_as() {
  [[ -z "${COV_TRACE_FILE:-}" ]] || printf '%s\t%s\n' "$1" "$2" >>"${COV_TRACE_FILE%.trace}.copies"
}

trace_moved() {
  awk -v from="$3" -v to="$4" '{
    out = ""
    while ((at = index($0, from)) > 0) { out = out substr($0, 1, at - 1) to; $0 = substr($0, at + length(from)) }
    print out $0
  }' "$1" >"$2"
  trace_as "$2" "$1"
}

trace_functions() {
  local src="$1" dest="$2"
  shift 2
  awk -v names=" $* " '
    !on && match($0, /^[A-Za-z_][A-Za-z0-9_]*\(\)/) { on = index(names, " " substr($0, 1, RLENGTH - 2) " ") > 0; one = $0 ~ /[})]$/ }
    { print on ? $0 : "" }
    on && (one || /^[})]/) { on = 0 }
  ' "$src" >"$dest"
  trace_as "$dest" "$src"
}

# shellcheck disable=SC2016 # expanded by the shell that reads the file
trace_rc() {
  printf '[ -z "${BASH_ENV:-}" ] || . "$BASH_ENV"\n. "%s"\n{ set +x; } 2>/dev/null\n' "$2" >"$1"
}

# shellcheck disable=SC2016
trace_zsh() {
  [[ -z "${COV_TRACE_FILE:-}" ]] ||
    printf 'exec 2>>"$COV_TRACE_FILE"; PS4="+@COV@:%%I:%%x:@ "; setopt prompt_percent xtrace; '
}

# shellcheck disable=SC2016
trace_code() {
  printf '[ -z "${COV_TRACE_FILE:-}" ] || set -x\n%s\n' "$2" >"$1"
}
