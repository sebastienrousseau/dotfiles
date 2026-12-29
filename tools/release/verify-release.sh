#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# verify-release.sh <vX.Y.Z> [--dir <folder>]
#
# Verify a published release, v0.2.576 or later, as someone who does not trust
# it would. <folder> holds its files already downloaded; without it they are
# downloaded. Every line that is not true of the release is printed, and the
# exit is 1 if there is one:
#   - GitHub says the release is immutable, and its release attestation holds;
#   - every expected file is there;
#   - the signed manifest covers every file, and every file matches it;
#   - each installable file has a Sigstore bundle, and a GitHub attestation
#     (SLSA provenance), made by this repository's packaging workflow on this
#     tag and by nothing else;
#   - both SBOMs have what their format requires (check-sbom.py);
#   - the SBOM is signed by the release's signing workflow on this tag.
# It does not check the SLSA provenance of the SBOM (.intoto.jsonl), which
# needs slsa-verifier (docs/security/VERIFY_RELEASE.md), beyond its digest.
# Needs gh (signed in, or GH_TOKEN), cosign and sha256sum.
# =============================================================================
set -euo pipefail

REPO="${DOTFILES_RELEASE_REPO:-sebastienrousseau/dotfiles}"
ISSUER="https://token.actions.githubusercontent.com"
FAILED=0
# Absolute: the checks run from inside the folder of downloaded files.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  echo "usage: verify-release.sh <vX.Y.Z> [--dir <folder>]" >&2
  exit 2
}

# check <what> <command...>: one line for what holds, or what does not, with
# the command's own words.
check() {
  local what="$1" out
  shift
  if out="$("$@" 2>&1)"; then
    printf 'ok    %s\n' "$what"
  else
    printf 'FAIL  %s\n' "$what"
    printf '%s\n' "$out" | tail -n 5 | sed 's/^/        /'
    FAILED=1
  fi
}

# identity <workflow file>: the certificate name of that workflow on this tag.
identity() { printf 'https://github.com/%s/.github/workflows/%s@refs/tags/%s\n' "$REPO" "$1" "$TAG"; }

# installables: the files a user runs or installs. The Debian, Fedora and
# Windows files came with v0.2.577.
installables() {
  local platform platforms="linux-amd64 linux-arm64 darwin-amd64 darwin-arm64"
  printf '%s\n' "dot-$VERSION.tar.gz" "dot-$VERSION.zip" "dotfiles-install-$VERSION.sh"
  if [[ "$VERSION" != 0.2.576 ]]; then
    printf '%s\n' "dotfiles-cli_${VERSION}_all.deb" "dotfiles-cli-$VERSION-1.noarch.rpm"
    platforms="$platforms windows-amd64 windows-arm64"
  fi
  for platform in $platforms; do
    printf '%s\n' "dot-helpers-$VERSION-$platform.tar.gz"
  done
}

is_immutable() {
  [[ "$(gh release view "$TAG" --repo "$REPO" --json isImmutable --jq .isImmutable)" == true ]] || {
    echo "GitHub reports that its files can still be replaced"
    return 1
  }
}

# all_present: every file a release has, by name.
all_present() {
  local file missing=0
  while IFS= read -r file; do
    [[ -s "$file" ]] || {
      echo "missing: $file"
      missing=1
    }
  done < <(
    installables | sed 'p; s/$/.sigstore.json/'
    printf '%s\n' ALL_SHA256SUMS ALL_SHA256SUMS.sig ALL_SHA256SUMS.pem SHA256SUMS \
      dotfiles-sbom.spdx.json dotfiles-sbom.spdx.json.sig dotfiles-sbom.spdx.json.pem \
      dotfiles-sbom.spdx.json.intoto.jsonl "dot-$VERSION.cyclonedx.json" \
      "dot-$VERSION.SHA256SUMS" "dot-helpers-$VERSION.SHA256SUMS"
  )
  return "$missing"
}

# every_file_listed: no file beside the manifest that the manifest leaves out.
every_file_listed() {
  local file unlisted=0
  for file in *; do
    [[ "$file" != ALL_SHA256SUMS* ]] || continue
    # From 0.2.580 SHA256SUMS is that same list, which cannot name itself.
    [[ "$file" != SHA256SUMS ]] || ! cmp -s SHA256SUMS ALL_SHA256SUMS || continue
    awk -v name="$file" '$2 == name { found = 1 } END { exit !found }' ALL_SHA256SUMS || {
      echo "not in the manifest: $file"
      unlisted=1
    }
  done
  return "$unlisted"
}

# signed_by <workflow> <file> <cosign option...>
signed_by() {
  local workflow="$1" file="$2"
  shift 2
  cosign verify-blob "$@" --certificate-identity "$(identity "$workflow")" \
    --certificate-oidc-issuer "$ISSUER" "$file"
}

attested_by() {
  gh attestation verify "$2" --repo "$REPO" --cert-identity "$(identity "$1")" \
    --cert-oidc-issuer "$ISSUER" --source-ref "refs/tags/$TAG" --deny-self-hosted-runners
}

# by_a_builder <signed_by|attested_by> <file> <option...>: a file to install is
# signed by the workflow that publishes it or, for SLSA level 3, by the one
# that builds it, whose steps no caller can change.
by_a_builder() {
  local how="$1"
  shift
  "$how" release-package-dot.yml "$@" || "$how" release-build.yml "$@"
}

verify_files() {
  local file
  check "every expected file is there" all_present
  for file in ALL_SHA256SUMS dotfiles-sbom.spdx.json; do
    check "$file: signed by security-release.yml on $TAG" \
      signed_by security-release.yml "$file" --certificate "$file.pem" --signature "$file.sig"
  done
  check "every file matches the signed manifest" sha256sum --quiet --strict -c ALL_SHA256SUMS
  check "the signed manifest lists every file" every_file_listed
  check "both SBOMs can be read" python3 "$HERE/check-sbom.py" \
    dotfiles-sbom.spdx.json "dot-$VERSION.cyclonedx.json"
  while IFS= read -r file; do
    check "$file: Sigstore bundle" by_a_builder signed_by "$file" --bundle "$file.sigstore.json"
    check "$file: SLSA provenance" by_a_builder attested_by "$file"
  done < <(installables)
}

main() {
  local dir=""
  [[ $# -eq 1 || ($# -eq 3 && "$2" == --dir) ]] || usage
  [[ "$1" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
  TAG="$1" VERSION="${1#v}" dir="${3:-}"
  if [[ -z "$dir" ]]; then
    dir="$(mktemp -d)"
    DOWNLOADED="$dir"
    trap 'rm -rf "${DOWNLOADED:?}"' EXIT
    gh release download "$TAG" --repo "$REPO" --dir "$dir"
  fi
  check "$TAG is immutable" is_immutable
  check "$TAG: GitHub's release attestation" gh release verify "$TAG" --repo "$REPO"
  cd "$dir"
  verify_files
  [[ "$FAILED" -eq 0 ]] || {
    echo "verify-release: $TAG does NOT verify" >&2
    exit 1
  }
  echo "verify-release: $TAG verifies"
}

main "$@"
