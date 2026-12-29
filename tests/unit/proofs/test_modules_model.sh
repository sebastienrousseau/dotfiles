#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2030,SC2031,SC2034,SC2317,SC2329
# proofs/Dotfiles/Modules.lean says what `dot cli install`, `update` and
# `remove` do with each file of a module, and what `dot cli registry set` does
# with its settings. Here registry.sh does it, in a home of its own. Fetching
# and proofs are stand-ins, and so is chezmoi: like the real one, it deletes
# whatever is where a file or a folder has to go.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-modules.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1 DOTFILES_SHOW_LOGO=0 TMPDIR="$WORK/tmp"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME DOTFILES_REGISTRY_URL
mkdir -p "$HOME" "$TMPDIR"
MODULES="$HOME/.local/share/dotfiles/modules"

# in_registry FUNCTION ARG...: in a shell with registry.sh and the stand-ins.
cat >"$WORK/stand-ins.sh" <<'STUB'
set -euo pipefail
source "$1"
work="$2"
shift 2
_registry_module_metadata() { printf '{"name":"m","version":"2.0.0","archive_url":"x","sha256":"x"}\n'; }
_registry_download_archive() { : >"$2"; }
_registry_archive_is_safe() { :; }
_registry_extract() { cp -R "$work/new/." "$2/" && _REGISTRY_MODULE_ROOT="$2"; }
_registry_preview() { :; }
_registry_proof_archive() { :; }
_registry_keep_proof() { :; }
chezmoi() {
  local src dst rel to up
  while (($#)); do
    case "$1" in --source) src="$2" ;; --destination) dst="$2" ;; esac
    shift
  done
  while IFS= read -r rel; do
    to="$dst/$(sed 's/dot_/./g' <<<"$rel")" up="$dst"
    while IFS= read -r part; do
      up="$up/$part"
      [[ "$up" == "$to" || (-d "$up" && ! -L "$up") ]] || rm -rf "${up:?}"
    done < <(tr / '\n' <<<"${to#"$dst"/}")
    [[ ! -d "$to" && ! -L "$to" ]] || rm -rf "${to:?}"
    mkdir -p "$(dirname "$to")" && cp "$src/$rel" "$to"
  done < <(cd "$src" && find . -type f | sed 's|^\./||')
}
"$@"
STUB
in_registry() { "${BASH:-bash}" "$WORK/stand-ins.sh" "$REPO_ROOT/plugins/cli/libexec/registry.sh" "$WORK" "$@" 2>&1; }

fresh() { rm -rf "${HOME:?}" "${WORK:?}/new" && mkdir -p "$HOME" "$WORK/new" "$MODULES/m/1.0.0"; }

# lay TARGET WORD: what is there; look TARGET WORD: the word for what is.
lay() {
  local up
  up="$(dirname "$HOME/$1")"
  mkdir -p "$(dirname "$up")"
  case "$2" in
    under-file) echo mine >"$up" ;;
    under-link) mkdir -p "$WORK/elsewhere" && ln -s "$WORK/elsewhere" "$up" ;;
    absent) mkdir -p "$up" ;;
    link) mkdir -p "$up" && ln -s nowhere "$HOME/$1" ;;
    folder) mkdir -p "$HOME/$1" && echo mine >"$HOME/$1/x" ;;
    *) mkdir -p "$up" && printf '%s\n' "$2" >"$HOME/$1" ;;
  esac
}
look() {
  local up
  up="$(dirname "$HOME/$1")"
  if [[ -L "$up" ]]; then
    echo under-link
  elif [[ -f "$up" && "$(cat "$up")" == mine ]]; then
    echo under-file
  elif [[ -L "$HOME/$1" ]]; then
    echo link
  elif [[ -d "$HOME/$1" ]]; then
    [[ -f "$HOME/$1/x" ]] && echo folder || echo "folder, and its file lost"
  elif [[ -f "$HOME/$1" ]]; then
    cat "$HOME/$1"
  else
    echo absent
  fi
}
# others TARGET WORDS: the records of other modules.
others() {
  local word n=0
  while IFS= read -r word; do
    n=$((n + 1))
    [[ "$word" == - ]] || mkdir -p "$MODULES/other$n"
    case "$word" in
      has) printf '{"files":["%s"]}\n' "$HOME/$1" >"$MODULES/other$n/installed.json" ;;
      has-not) printf '{"files":["%s"]}\n' "$HOME/else" >"$MODULES/other$n/installed.json" ;;
      unclear) echo '{"files":' >"$MODULES/other$n/installed.json" ;;
    esac
  done < <(tr ',' '\n' <<<"$2")
}
# source_of TARGET: its name in a module.
source_of() { sed 's|^\.|dot_|' <<<"$1"; }
ship() { # ship FOLDER TARGET TEXT
  local to
  to="$1/$(source_of "$2")"
  mkdir -p "$(dirname "$to")" && printf '%s\n' "$3" >"$to"
}

remove_row() {
  local plan
  fresh
  ship "$MODULES/m/1.0.0" d/f A
  echo '{"name":"m","version":"1.0.0"}' >"$MODULES/m/installed.json"
  lay d/f "$1"
  others d/f "$2"
  plan="$(in_registry eval '_registry_change_open m && _registry_remove_plan m d/f')"
  in_registry _registry_remove m --yes >/dev/null || plan="failed: $plan"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "${plan%%$'\t'*}" "$(look d/f)"
}
test_start "remove_takes_what_the_model_takes"
proof_replay modules-remove remove_row

update_row() {
  local one n=0 old new home has where target targets="" after="" was
  fresh
  while IFS= read -r one; do
    n=$((n + 1))
    IFS=/ read -r old new home has where <<<"$one"
    target="d$n/f"
    [[ "$where" != config ]] || target=".config/d$n/f"
    targets="$targets$target"$'\n'
    [[ "$old" == - ]] || ship "$MODULES/m/1.0.0" "$target" "$old"
    [[ "$new" == - ]] || ship "$WORK/new" "$target" "$new"
    lay "$target" "$home"
    others "$target" "$has"
  done < <(tr ';' '\n' <<<"$1")
  # Each version has a file: an empty module is refused before all this.
  ship "$MODULES/m/1.0.0" always A
  ship "$WORK/new" always A
  echo A >"$HOME/always"
  echo '{"name":"m","version":"1.0.0"}' >"$MODULES/m/installed.json"
  was="$(cd "$HOME" && find . -exec ls -ld {} + | cksum)"
  if in_registry _registry_update m --yes >"$WORK/out"; then
    while IFS= read -r target; do [[ -z "$target" ]] || after="$after;$(look "$target")"; done <<<"$targets"
  else
    after=";refused"
    [[ "$(cd "$HOME" && find . -exec ls -ld {} + | cksum)" == "$was" ]] || after=";refused, and something changed"
  fi
  printf '%s\t%s\n' "$1" "${after#;}"
}
test_start "update_leaves_what_the_model_leaves"
proof_replay modules-update update_row

undo_row() {
  fresh
  lay d1/f "${1%;*}"
  lay d2/f "${1#*;}"
  mkdir -p "$WORK/new/saved"
  in_registry _registry_update_save $'d1/f\nd2/f' "$WORK/new/saved" || return 0
  rm -f "${HOME:?}/d1/f" "${HOME:?}/d2/f"
  lay d1/f "${2%;*}"
  lay d2/f "${2#*;}"
  in_registry eval '_CHANGE_OLD="$work/none" _CHANGE_FOLDER="$work/none"; _registry_update_undo "$work/new/saved"' || return 0
  printf '%s\t%s\t%s;%s\n' "$1" "$2" "$(look d1/f)" "$(look d2/f)"
}
test_start "an_update_is_undone_as_the_model_says"
proof_replay modules-undo undo_row

install_row() {
  local after aside="-" folder
  fresh
  ship "$WORK/new" d/f A
  lay d/f "$1"
  if in_registry _registry_install m 1 >"$WORK/out"; then after="$(look d/f)"; else after=refused; fi
  [[ "$after" != refused || "$(look d/f)" == "$1" ]] || after="refused, and something changed"
  for folder in "$HOME/.local/state/dot/cli/registry/replaced"/m.*; do
    [[ -d "$folder" ]] || continue
    if [[ -L "$folder/d/f" ]]; then aside="link"; else aside="$(cat "$folder/d/f")"; fi
    grep -qF "$folder" "$WORK/out" || aside="$aside, and nobody was told"
  done
  printf '%s\t%s\t%s\n' "$1" "$after" "$aside"
}
test_start "an_install_puts_aside_what_the_model_says"
proof_replay modules-install install_row

url_row() {
  local file="$HOME/.config/dotfiles/registry.toml" after
  fresh
  mkdir -p "$(dirname "$file")"
  [[ "$2" == -none- ]] || tr '|' '\n' <<<"$2" >"$file"
  in_registry _registry_set_url "$1" >/dev/null || true
  after="-none-"
  [[ ! -f "$file" ]] || after="$(paste -sd '|' - <"$file")"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$after" "$(in_registry _registry_url | sed 's|^https://doc.dotfiles.io/registry.json$|default|')"
}
test_start "an_address_is_set_as_the_model_says"
proof_replay modules-url url_row

print_summary
