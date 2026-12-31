#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# render-route.sh <brew|scoop> <template> <archive> <url>
# render-route.sh aur <template> <archive>
# render-route.sh <rpm|cachyos|alpine|nixpkgs> <template> <archive>
#
# Print the Homebrew formula (pkg/brew/dot.rb) or Scoop manifest
# (pkg/scoop/dot.json) pointed at <archive>, served from <url>, the way the
# release distribution workflows rewrite them for a tag: the url, the
# archive's sha256 and, for Scoop, the version and folder. For the AUR print
# pkg/aur/PKGBUILD with the archive's version and sha256: it names its own url,
# and makepkg takes an archive that is already beside it instead. The routes of
# the third line are what a distribution gets (docs/packaging.md). The version
# is read from the archive's name, dot-X.Y.Z.tar.gz or dot-X.Y.Z.zip.
# install-routes.yml (WP-B3.6) installs what it prints, and
# release-distribute-aur.yml publishes it.
# =============================================================================

set -euo pipefail

usage() {
  echo "usage: render-route.sh <brew|scoop> <template> <archive> <url> | <aur|rpm|cachyos|alpine|nixpkgs> <template> <archive>" >&2
  exit 2
}

case "$#:${1:-}" in
  4:brew | 4:scoop | 3:aur | 3:rpm | 3:cachyos | 3:alpine | 3:nixpkgs) ;;
  *) usage ;;
esac
route="$1" template="$2" archive="$3" url="${4:-}"
[[ -f "$template" && -f "$archive" ]] || usage
name="$(basename "$archive")"
[[ "$name" =~ ^dot-([0-9]+\.[0-9]+\.[0-9]+)\.(tar\.gz|zip)$ ]] || usage
version="${BASH_REMATCH[1]}"
sha="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$archive")"

# needs LINE...: the template has each of these lines (extended expressions).
needs() {
  local line
  for line in "$@"; do
    grep -qE "$line" "$template" || {
      echo "render-route.sh: $template has no line $line to rewrite" >&2
      exit 1
    }
  done
}

# _brew: the formula with its url and sha256 lines replaced; both must exist.
_brew() {
  if ! grep -qE '^  url "[^"]*"$' "$template" || ! grep -qE '^  sha256 "[^"]*"$' "$template"; then
    echo "render-route.sh: $template has no url or sha256 line to rewrite" >&2
    exit 1
  fi
  sed -E -e "s|^  url \"[^\"]*\"$|  url \"$url\"|" -e "s|^  sha256 \"[^\"]*\"$|  sha256 \"$sha\"|" "$template"
}

# _scoop: the manifest with version, url, hash and folder set for both
# architectures, as release-distribute-scoop.yml sets them.
_scoop() {
  python3 - "$template" "$version" "$url" "$sha" <<'PY'
import json, sys
template, version, url, sha = sys.argv[1:]
with open(template, encoding="utf-8") as f:
    manifest = json.load(f)
manifest["version"] = version
for arch in ("64bit", "arm64"):
    manifest["architecture"][arch].update(url=url, hash=f"sha256:{sha}", extract_dir=f"dot-{version}")
print(json.dumps(manifest, indent=2))
PY
}

# _aur: the PKGBUILD with its version and checksum lines replaced; both must
# exist.
_aur() {
  if ! grep -qE '^pkgver=' "$template" || ! grep -qE "^sha256sums=\('[^']*'\)\$" "$template"; then
    echo "render-route.sh: $template has no pkgver or sha256sums line to rewrite" >&2
    exit 1
  fi
  sed -E -e "s|^pkgver=.*|pkgver=$version|" -e "s|^sha256sums=.*|sha256sums=('$sha')|" "$template"
}

# _cachyos: the PKGBUILD for a repository where Graphviz is too: another name
# for the package and its command, without what is about the AUR.
_cachyos() {
  needs '^pkgname=dot-cli-git$' '^  make install PREFIX=/usr ' '^provides=' '^conflicts='
  printf '# Maintainer: Sebastien Rousseau <sebastienrousseau@users.noreply.github.com>\n\n'
  _aur | sed -E -e '/^#/d' -e 's|^pkgname=.*|pkgname=dotfiles-cli|' -e '/^provides=/d' \
    -e "s|^conflicts=.*|conflicts=('dot-cli-git')|" -e 's|^  make install |  make install COMMAND=dot-cli |' | sed '/./,$!d'
}

# _alpine: the APKBUILD with its version and checksum.
_alpine() {
  local sha512
  needs '^pkgver=' '^[0-9a-f]{128}  dot-'
  sha512="$(python3 -c 'import hashlib,sys; print(hashlib.sha512(open(sys.argv[1],"rb").read()).hexdigest())' "$archive")"
  sed -E -e '/^# (SPDX|Copyright)/d' -e "s|^pkgver=.*|pkgver=$version|" \
    -e "s|^[0-9a-f]{128}  dot-.*|$sha512  dot-$version.tar.gz|" "$template"
}

# _nixpkgs: pkgs/by-name/do/dotfiles-cli/package.nix, with its version and hash.
_nixpkgs() {
  local sri
  needs '^  version = ' '^    hash = "sha256-'
  sri="sha256-$(python3 -c 'import base64,sys; print(base64.b64encode(bytes.fromhex(sys.argv[1])).decode())' "$sha")"
  sed -E -e '/^# (SPDX|Copyright)/d' -e "s|^  version = .*|  version = \"$version\";|" \
    -e "s|^    hash = .*|    hash = \"$sri\";|" "$template"
}

# _rpm: the spec as a distribution wants it: with the version in it, where our
# own build passes it in, and an entry that names the release, dated by
# SOURCE_DATE_EPOCH when that is set.
_rpm() {
  local now="${SOURCE_DATE_EPOCH:-$(date +%s)}" day
  if ! grep -q '^%{!?pkg_version: ' "$template" || ! grep -q '^%changelog$' "$template"; then
    echo "render-route.sh: $template has no pkg_version or %changelog line to rewrite" >&2
    exit 1
  fi
  day="$(LC_ALL=C date -u -d "@$now" '+%a %b %d %Y' 2>/dev/null || LC_ALL=C date -u -r "$now" '+%a %b %d %Y')"
  awk -v version="$version" -v entry="* $day Sebastien Rousseau <sebastienrousseau@users.noreply.github.com> - $version-1" '
    /^# Build from a release tarball with:$/ { getline; next }
    /^%\{!\?pkg_version: / { next }
    /^# render-route.sh rpm writes / { next }
    /^%global command / { print "# Graphviz has a dot.\n%global command dot-cli"; next }
    { gsub(/%\{pkg_version\}/, version); print }
    /^%changelog$/ { print entry "\n- Release " version "; CHANGELOG.md says what changed.\n" }
  ' "$template"
}

"_$route"
