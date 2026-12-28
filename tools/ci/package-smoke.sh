#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# package-smoke.sh <package.deb|package.rpm> <version>
#
# On a clean machine, a container of the distribution: install the package with
# apt or dnf, which finds its dependencies or fails, use it as a new user, and
# remove it. Fails unless the installed dot reports <version>, `dot doctor
# --json` runs and faults only what a home with no dotfiles applied lacks, the
# man page and licence are there, and removal leaves nothing.
# It installs packages: run it only where that is wanted.
# =============================================================================
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
package="${1:-}"
version="${2:-}"
if [[ ! -f "$package" || -z "$version" ]]; then
  echo "usage: package-smoke.sh <package.deb|package.rpm> <version>" >&2
  exit 2
fi
package="$(cd "$(dirname "$package")" && pwd)/${package##*/}"

# What `dot doctor` may fault right after the package is installed: the shell
# files `chezmoi apply` writes, and chezmoi where the distribution has none.
NOT_APPLIED='chezmoi|chezmoi state|.zshrc|fish_plugins'

fail() {
  echo "package-smoke: $*" >&2
  exit 1
}

install_package() {
  case "$package" in
    *.deb)
      apt-get update -qq
      DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$package" >/dev/null
      ;;
    *.rpm) dnf install -y -q "$package" >/dev/null ;;
    *) fail "neither a .deb nor a .rpm: $package" ;;
  esac
}

remove_package() {
  case "$package" in
    *.deb) apt-get purge -y -qq dotfiles-cli >/dev/null ;;
    *) dnf remove -y -q dotfiles-cli >/dev/null ;;
  esac
}

owned_files() {
  case "$package" in
    *.deb) dpkg -L dotfiles-cli ;;
    *) rpm -ql dotfiles-cli ;;
  esac
}

# check_doctor: its report is JSON, finds this dot, and faults nothing else.
check_doctor() {
  local report found faults
  report="$(dot doctor --json </dev/null)" || true
  jq -e . >/dev/null 2>&1 <<<"$report" || fail "dot doctor --json is not JSON: $report"
  # -ef: with /usr/sbin merged into /usr/bin, Fedora finds it by the other name.
  found="$(jq -r '.results[] | select(.check == "dot PATH" and .status == "pass") | .message' <<<"$report")"
  [[ "$found" -ef /usr/bin/dot ]] || fail "dot doctor finds another dot: ${found:-none}"
  faults="$(jq -r --arg ok "$NOT_APPLIED" \
    '.results[] | select(.status == "fail" and (.check | IN($ok | split("|")[]) | not)) | "\(.check): \(.message)"' <<<"$report")"
  [[ -z "$faults" ]] || fail "dot doctor faults the installed package: $faults"
}

check_files() {
  local list="$1" want
  for want in '/usr/share/man/man1/dot\.1(\.gz)?' '/usr/share/zsh/site-functions/_dot' \
    '/usr/share/(doc|licenses)/dotfiles-cli/(copyright|LICENSE-MIT)'; do
    grep -qE "^$want\$" "$list" || fail "the package has no file $want"
  done
}

install_package
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
export HOME="$work/home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1
mkdir -p "$HOME"
cd "$HOME"
bash "$here/check-route-version.sh" "${package##*.}" "$version" dot --version
check_doctor
owned_files >"$work/files"
check_files "$work/files"

remove_package
left="$(while IFS= read -r file; do
  [[ -d "$file" || ! (-e "$file" || -L "$file") ]] || printf '%s\n' "$file"
done <"$work/files")"
[[ -z "$left" ]] || fail "left after removal: $left"
[[ ! -e /usr/lib/dotfiles ]] || fail "left after removal: /usr/lib/dotfiles"
echo "package-smoke: OK (${package##*/})"
