# SPDX-FileCopyrightText: 2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Standards integrity sentinel - checks master standards for drift

: "${DOTFILES_STANDARDS_CHECK:=1}"

# standards-sync is a Python process (100 to 300 ms), so no shell waits for
# it: it runs in the background, and what it finds is for the next shells. A
# pass is good for a day. Drift is shown, and checked again, in every new
# shell until a check passes. It checks ~/Code, which the nightly update keeps
# in step, and not a clone of the dotfiles, which follows its own branch.
() {
  [[ "$DOTFILES_STANDARDS_CHECK" == "1" ]] || return 0
  command -v standards-sync >/dev/null 2>&1 || return 0
  local dir="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles"
  local stamp="$dir/standards-check.stamp" drift="$dir/standards-check.drift" found
  [[ -s "$drift" ]] && print -ru2 -- "$(<"$drift")"
  local -a fresh=($stamp(N.mh-24))
  (( $#fresh )) && return 0
  {
    mkdir -p "$dir"
    if found="$(STANDARDS_TARGETS="$HOME/Code" standards-sync --check --quiet 2>&1)"; then
      rm -f "$drift"
      : >|"$stamp"
    else
      print -r -- "${found:-standards-sync --check failed}" >|"$drift.$$" && mv -f "$drift.$$" "$drift"
    fi
  } </dev/null >/dev/null 2>&1 &!
}
