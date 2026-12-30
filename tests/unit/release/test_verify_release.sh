#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# Drives tools/release/verify-release.sh against a made-up release and stand-in
# `gh` and `cosign`. A stand-in signature is a file that says who signed what:
# "<certificate identity> <sha256>". The stand-ins compare both, as the real
# ones do, so a changed file, another signer and a missing or extra file must
# each fail. No request leaves this machine.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

# macOS has shasum; the script runs where releases are checked, on Linux.
command -v sha256sum >/dev/null 2>&1 || {
  echo "SKIP: sha256sum is not installed"
  echo "RESULTS:0:0:0"
  exit 0
}

WORK="$(mktemp -d -t dot-verify-release.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
export STATE="$WORK/state" ISSUER="https://token.actions.githubusercontent.com"
mkdir -p "$WORK/bin" "$STATE"
WHO="https://github.com/sebastienrousseau/dotfiles/.github/workflows"

cat >"$WORK/bin/signed" <<'EOF'
#!/usr/bin/env bash
# signed SIGNATURE IDENTITY ISSUER FILE
[[ "$3" == "$ISSUER" ]] || { echo "wrong issuer: $3"; exit 1; }
[[ "$(cat "$1")" == "$2 $(sha256sum "$4" | cut -d' ' -f1)" ]] || { echo "none of the expected identities matched"; exit 1; }
EOF
cat >"$WORK/bin/cosign" <<'EOF'
#!/usr/bin/env bash
shift # verify-blob
while [[ $# -gt 1 ]]; do
  case "$1" in
    --bundle | --signature) signature="$2" ;;
    --certificate-identity) identity="$2" ;;
    --certificate-oidc-issuer) issuer="$2" ;;
    --certificate) ;;
    *) echo "unknown flag: $1"; exit 1 ;;
  esac
  shift 2
done
exec signed "$signature" "${identity:-}" "${issuer:-}" "$1"
EOF
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "release view") cat "$STATE/immutable" ;;
  "release verify") [[ "$(cat "$STATE/immutable")" == true ]] || { echo "no attestations for tag $3"; exit 1; } ;;
  "release download")
    while [[ "$1" != --dir ]]; do shift; done
    cp "$STATE/published"/* "$2/"
    ;;
  "attestation verify")
    file="$3"
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --cert-identity) identity="$2" ;;
        --cert-oidc-issuer) issuer="$2" ;;
        --source-ref) [[ "$2" == refs/tags/v9.9.9 ]] || exit 1 ;;
      esac
      shift
    done
    signed "$STATE/provenance/$file" "$identity" "$issuer" "$file"
    ;;
esac
EOF
chmod +x "${WORK:?}"/bin/*

# The least that check-sbom.py accepts of each format.
GOOD_CYCLONEDX='{"bomFormat":"CycloneDX","specVersion":"1.7","version":1,"metadata":{"timestamp":"2026-12-28T12:57:18Z"},"components":[{"type":"library","name":"one"}]}'
GOOD_SPDX='{"spdxVersion":"SPDX-2.3","dataLicense":"CC0-1.0","SPDXID":"SPDXRef-DOCUMENT","name":"dot","documentNamespace":"https://example.com/1","creationInfo":{"created":"2026-12-28T12:57:18Z","creators":["Tool: x"]},"packages":[{"name":"one","SPDXID":"SPDXRef-one","downloadLocation":"NONE"}]}'

sum() { sha256sum "$1" | cut -d' ' -f1; }
# sign_manifest DIR: list every file, then sign the list, as the release does.
sign_manifest() {
  (
    cd "$1" || exit 1
    rm -f ALL_SHA256SUMS*
    [[ -n "${OLD_SUMS:-}" ]] || rm -f SHA256SUMS
    sha256sum -- * >"$STATE/sums"
    mv "$STATE/sums" ALL_SHA256SUMS
    [[ -n "${OLD_SUMS:-}" ]] || cp ALL_SHA256SUMS SHA256SUMS
    echo "$WHO/security-release.yml@refs/tags/v9.9.9 $(sum ALL_SHA256SUMS)" >ALL_SHA256SUMS.sig
    echo certificate >ALL_SHA256SUMS.pem
  )
}
# release DIR: every file of a good v9.9.9.
release() {
  local file
  rm -rf "${STATE:?}/provenance" "${1:?}"
  mkdir -p "$1" "$STATE/provenance"
  echo true >"$STATE/immutable"
  for file in dot-9.9.9.tar.gz dot-9.9.9.zip dotfiles-install-9.9.9.sh dotfiles-cli_9.9.9_all.deb \
    dotfiles-cli-9.9.9-1.noarch.rpm dot-helpers-9.9.9-{linux,darwin,windows}-{amd64,arm64}.tar.gz; do
    echo "$file" >"$1/$file"
    echo "$WHO/${SIGNER:-release-package-dot.yml}@refs/tags/v9.9.9 $(sum "$1/$file")" |
      tee "$1/$file.sigstore.json" >"$STATE/provenance/$file"
  done
  for file in SHA256SUMS dotfiles-manual.SHA256SUMS dotfiles-sbom.spdx.json dotfiles-sbom.spdx.json.pem dotfiles-sbom.spdx.json.intoto.jsonl \
    dot-9.9.9.cyclonedx.json dot-9.9.9.SHA256SUMS dot-helpers-9.9.9.SHA256SUMS; do
    echo "$file" >"$1/$file"
  done
  printf '%s\n' "$GOOD_CYCLONEDX" >"$1/dot-9.9.9.cyclonedx.json"
  printf '%s\n' "$GOOD_SPDX" >"$1/dotfiles-sbom.spdx.json"
  echo "$WHO/security-release.yml@refs/tags/v9.9.9 $(sum "$1/dotfiles-sbom.spdx.json")" >"$1/dotfiles-sbom.spdx.json.sig"
  sign_manifest "$1"
}
verify() {
  RC=0
  OUT="$(PATH="$WORK/bin:$PATH" bash "$REPO_ROOT/tools/release/verify-release.sh" "$@" 2>&1)" || RC=$?
  FAILS="$(printf '%s\n' "$OUT" | sed -n 's/^FAIL  //p')"
}

test_start "a_good_release_verifies"
release "$WORK/good"
verify v9.9.9 --dir "$WORK/good"
assert_equals "0|" "$RC|$FAILS" "nothing fails"
assert_equals "11" "$(grep -c '^ok .*Sigstore bundle' <<<"$OUT")" "with a bundle for each of the eleven installable files"
assert_equals "11" "$(grep -c '^ok .*SLSA provenance' <<<"$OUT")" "and provenance"

test_start "the_build_workflow_may_sign_its_own_files"
SIGNER=release-build.yml release "$WORK/bad"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "0|" "$RC|$FAILS" "which is what SLSA level 3 needs"
echo "$WHO/release-build.yml@refs/tags/v9.9.9 $(sum "$WORK/bad/ALL_SHA256SUMS")" >"$WORK/bad/ALL_SHA256SUMS.sig"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "1|ALL_SHA256SUMS: signed by security-release.yml on v9.9.9" "$RC|$FAILS" "but not the manifest"

test_start "sha256sums_is_the_manifest_or_is_listed_in_it"
OLD_SUMS=1 release "$WORK/bad"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "0|" "$RC|$FAILS" "until 0.2.579 it was the manual's, and the manifest lists it"
release "$WORK/bad"
echo "$(printf '%064d' 0)  dot-9.9.9.zip" >"$WORK/bad/SHA256SUMS"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "1|the signed manifest lists every file" "$RC|$FAILS" "one that says something else fails"
assert_contains "not in the manifest: SHA256SUMS" "$OUT" "and is named"

test_start "without_a_folder_it_downloads_the_release"
release "$STATE/published"
verify v9.9.9
assert_equals "0|" "$RC|$FAILS" "and verifies what it got"

test_start "a_release_that_can_still_change_fails"
echo false >"$STATE/immutable"
verify v9.9.9 --dir "$WORK/good"
assert_equals "1|v9.9.9 is immutable
v9.9.9: GitHub's release attestation" "$RC|$FAILS" "on both of GitHub's answers"

test_start "a_changed_file_fails"
release "$WORK/bad"
echo more >>"$WORK/bad/dotfiles-cli_9.9.9_all.deb"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "1|every file matches the signed manifest
dotfiles-cli_9.9.9_all.deb: Sigstore bundle
dotfiles-cli_9.9.9_all.deb: SLSA provenance" "$RC|$FAILS" "on its digest, its bundle and its provenance"

test_start "a_malformed_sbom_fails"
release "$WORK/bad"
echo '{"bomFormat":"CycloneDX"}' >"$WORK/bad/dot-9.9.9.cyclonedx.json"
sign_manifest "$WORK/bad"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "1|both SBOMs can be read" "$RC|$FAILS" "though it is signed for"

test_start "a_changed_manifest_fails"
release "$WORK/bad"
echo >>"$WORK/bad/dot-9.9.9.cyclonedx.json"
(cd "$WORK/bad" && sed "s/^[0-9a-f]*  dot-9.9.9.cyclonedx.json/$(sum dot-9.9.9.cyclonedx.json)  dot-9.9.9.cyclonedx.json/" \
  ALL_SHA256SUMS >"$WORK/sums" && mv "$WORK/sums" ALL_SHA256SUMS && cp ALL_SHA256SUMS SHA256SUMS)
verify v9.9.9 --dir "$WORK/bad"
assert_equals "1|ALL_SHA256SUMS: signed by security-release.yml on v9.9.9" "$RC|$FAILS" "though every digest agrees with it"

test_start "another_signer_in_this_repository_fails"
for who in "$WHO/ci.yml@refs/tags/v9.9.9" "$WHO/release-package-dot.yml@refs/heads/main" "$WHO/release-package-dot.yml@refs/tags/v9.9.8" \
  "$WHO/release-build.yml@refs/heads/main" "$WHO/release-build.yml@refs/tags/v9.9.8" "$WHO/my-release-build.yml@refs/tags/v9.9.9"; do
  release "$WORK/bad"
  echo "$who $(sum "$WORK/bad/dot-9.9.9.zip")" >"$WORK/bad/dot-9.9.9.zip.sigstore.json"
  echo "$who $(sum "$WORK/bad/dot-9.9.9.zip")" >"$STATE/provenance/dot-9.9.9.zip"
  sign_manifest "$WORK/bad"
  verify v9.9.9 --dir "$WORK/bad"
  assert_equals "1|dot-9.9.9.zip: Sigstore bundle
dot-9.9.9.zip: SLSA provenance" "$RC|$FAILS" "${who##*workflows/}"
done

test_start "a_missing_file_fails"
release "$WORK/bad"
rm "$WORK/bad/dotfiles-cli-9.9.9-1.noarch.rpm" "$WORK/bad/dotfiles-cli-9.9.9-1.noarch.rpm.sigstore.json"
sign_manifest "$WORK/bad"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "1" "$RC" "though the manifest never listed it"
assert_contains "missing: dotfiles-cli-9.9.9-1.noarch.rpm" "$OUT" "and is named"

test_start "a_file_nobody_signed_for_fails"
release "$WORK/bad"
echo evil >"$WORK/bad/install.exe"
verify v9.9.9 --dir "$WORK/bad"
assert_equals "1|the signed manifest lists every file" "$RC|$FAILS" "an extra file"
assert_contains "not in the manifest: install.exe" "$OUT" "is named"

test_start "usage"
for args in "" "9.9.9" "v9.9.9 --dir" "v9.9.9 --folder x"; do
  read -r -a words <<<"$args"
  verify ${words[@]+"${words[@]}"}
  assert_equals "2" "$RC" "'$args' is a usage error"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
