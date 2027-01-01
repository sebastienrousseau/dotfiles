#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by enforce-policies.sh: which files its checks look at. Needs
# REPO_ROOT, FOUND and failed(); inherits set -euo pipefail.

# _repo_files [pattern] — NUL-separated list of TRACKED files.
#
# Every check below used to walk the working tree with `find`, which pulls in
# whatever happens to be sitting there: coverage/ alone is 165 MB of xtrace
# output and produced 50 of the 52 gitleaks findings on a clean checkout, and
# it is gitignored at .gitignore:80 with zero tracked files. A policy gate
# about the repository should examine the repository, so this asks git.
#
# Falls back to find when run outside a work tree (a tarball, say), with the
# same exclusions spelled out rather than assumed. Either way the paths are
# relative to REPO_ROOT, and the pattern is a file name at any depth: a plain
# pathspec `id_rsa` would match only at the root, hence `**/`.
_repo_files() {
  local pattern="${1:-}"
  if ! git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    _found_files "${pattern:-*}"
  elif [[ -n "$pattern" ]]; then
    git -C "${REPO_ROOT}" ls-files -z -- ":(glob)**/$pattern"
  else
    git -C "${REPO_ROOT}" ls-files -z
  fi
}

# _found_files <name-pattern>: the same list from find.
_found_files() {
  local file
  find "${REPO_ROOT}" -name "$1" -type f \
    -not -path "*/.git/*" -not -path "*/coverage/*" -not -path "*/node_modules/*" -print0 >"$LIST.found" || return 1
  while IFS= read -r -d '' file; do
    printf '%s\0' "${file#"${REPO_ROOT}/"}"
  done <"$LIST.found"
}

# list_files [pattern]: put that list in the file $LIST, or make it a finding
# that it could not be had. Never read it from a process substitution, whose
# status nobody sees: a list that broke off after some files left the rest
# unread, and the check passed.
list_files() {
  _repo_files "${1:-}" >"$LIST" && return 0
  failed "Cannot list every file, so this check is not complete"
  FOUND=$((FOUND + 1))
  return 1
}

_POLICY_WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-policies.XXXXXX")"
trap 'rm -rf "${_POLICY_WORK:?}"' EXIT
LIST="$_POLICY_WORK/list"
