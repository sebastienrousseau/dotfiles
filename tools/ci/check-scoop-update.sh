#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-scoop-update.sh <scoop's bin/checkver.ps1> [manifest]
#
# Have Scoop itself bring a copy of the manifest (default pkg/scoop/dot.json)
# up to date from its `checkver` and `autoupdate` fields, as a bucket's
# maintenance does, and compare the result with the latest published release:
# the version, and the url, checksum and folder for both architectures. Needs
# PowerShell and the network.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RELEASES="https://github.com/sebastienrousseau/dotfiles/releases"
checkver="${1:-}"
manifest="${2:-$ROOT/pkg/scoop/dot.json}"
if [[ ! -f "$checkver" || ! -f "$manifest" ]]; then
  echo "usage: check-scoop-update.sh <checkver.ps1> [manifest]" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
mkdir "$work/bucket"
cp "$manifest" "$work/bucket/dot.json"
folder="$work/bucket"
! command -v cygpath >/dev/null 2>&1 || folder="$(cygpath -w "$folder")"
pwsh -NoProfile -File "$checkver" -App dot -Dir "$folder" -Update

latest="$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' "$RELEASES/latest")"
tag="${latest##*/}"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "check-scoop-update: no latest release at $RELEASES" >&2
  exit 1
}
name="dot-${tag#v}"
sha="$(curl -fsSL --retry 3 "$RELEASES/download/$tag/$name.SHA256SUMS" | awk -v zip="$name.zip" '$2 == zip { print $1 }')"
python3 -I - "$work/bucket/dot.json" "${tag#v}" "$RELEASES/download/$tag/$name.zip" "$sha" "$name" <<'PY'
import json, sys
path, version, *want = sys.argv[1:]
with open(path, encoding="utf-8-sig") as f:
    manifest = json.load(f)
wrong = [] if manifest["version"] == version else [f"version is {manifest['version']}, the latest release is {version}"]
for arch in ("64bit", "arm64"):
    got = manifest["architecture"][arch]
    for field, value in zip(("url", "hash", "extract_dir"), want):
        have = got[field].removeprefix("sha256:")
        if have != value:
            wrong.append(f"{arch} {field} is {have}, want {value}")
if wrong:
    sys.exit("check-scoop-update: Scoop's update does not match the release:\n  " + "\n  ".join(wrong))
print(f"check-scoop-update: OK (Scoop updates the manifest to {version})")
PY
