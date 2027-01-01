#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# build-distribution-package.sh <alpine|cachyos|nixpkgs> <dot-X.Y.Z.tar.gz>
#
# Build the package as the distribution would, from the recipe that
# render-route.sh writes for the archive, and use it beside Graphviz, which
# has a command dot too. alpine and cachyos run as root in a container of
# theirs (cachyos: Arch Linux), nixpkgs where Nix is.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
route="${1:-}" archive="${2:-}"
[[ -f "$archive" ]] || route=""
case "$route" in
  alpine | cachyos | nixpkgs) ;;
  *)
    echo "usage: build-distribution-package.sh <alpine|cachyos|nixpkgs> <dot-X.Y.Z.tar.gz>" >&2
    exit 2
    ;;
esac
archive="$(cd "$(dirname "$archive")" && pwd)/${archive##*/}"
version="${archive##*/dot-}"
version="${version%.tar.gz}"

render() { bash "$ROOT/tools/ci/render-route.sh" "$route" "$ROOT/pkg/$1" "$archive"; }

# as_builder COMMAND: neither abuild nor makepkg runs as root.
as_builder() { su builder -s /bin/bash -c "cd '$work' && $1"; }

# beside_graphviz: the package's command answers, and Graphviz's is still there.
beside_graphviz() {
  bash "$ROOT/tools/ci/check-route-version.sh" "$route" "$version" dot-cli --version
  dot -V 2>&1 | grep -i graphviz
}

build_alpine() {
  apk add --quiet alpine-sdk atools graphviz python3
  adduser -D -G abuild builder
  render alpine/APKBUILD >"$work/APKBUILD"
  mkdir -p /var/cache/distfiles
  cp "$archive" /var/cache/distfiles/
  chown -R builder:abuild "$work" /var/cache/distfiles
  apkbuild-lint "$work/APKBUILD"
  as_builder 'abuild-keygen -an'
  cp /home/builder/.abuild/*.rsa.pub /etc/apk/keys/
  chown builder /home/builder
  # -r: abuild installs what the package needs, through doas or sudo.
  echo 'permit nopass :abuild' >/etc/doas.conf
  as_builder 'abuild -r'
  find /home/builder/packages -name "dotfiles-cli-$version-*.apk" -exec apk add --quiet {} +
  beside_graphviz
}

build_cachyos() {
  local needs
  useradd -m builder
  render aur/PKGBUILD >"$work/PKGBUILD"
  cp "$archive" "$work/"
  chown -R builder "$work"
  needs="$(as_builder 'makepkg --printsrcinfo' | sed -n 's/^\t\(make\)\{0,1\}depends = //p' | tr '\n' ' ')"
  # shellcheck disable=SC2086 # one word for each package
  pacman -Syu --noconfirm --needed graphviz namcap $needs >/dev/null
  as_builder makepkg
  namcap "$work/PKGBUILD" "$work"/*.pkg.tar.zst | tee "$work/namcap"
  ! grep -q ' E: ' "$work/namcap"
  pacman -U --noconfirm "$work"/*.pkg.tar.zst >/dev/null
  beside_graphviz
}

build_nixpkgs() {
  render nixpkgs/package.nix >"$work/package.nix"
  # The archive of a release that is not out yet: Nix finds it by its hash.
  nix-store --add-fixed sha256 "$archive" >/dev/null
  nix build --impure --print-build-logs --out-link "$work/result" --expr "
    let pkgs = (builtins.getFlake \"git+file://$ROOT?shallow=1\").inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
    in pkgs.buildEnv { name = \"both\"; paths = [ (pkgs.callPackage $work/package.nix { }) pkgs.graphviz ]; }"
  PATH="$work/result/bin:$PATH" beside_graphviz
}

work="$(mktemp -d "${TMPDIR:-/tmp}/distribution-package.XXXXXX")"
trap 'rm -rf "${work:?}"' EXIT
chmod 0755 "${work:?}"
"build_$route"
echo "build-distribution-package: $route: OK"
