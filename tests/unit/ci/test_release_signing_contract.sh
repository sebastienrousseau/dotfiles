#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The signing of a release: the steps of release-package-dot.yml and
# security-release.yml run in their order on a sandbox release, with a gh that
# is a folder and a cosign that signs with the hash of what it is given. A
# changed file must stop them.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

SEC="$REPO_ROOT/.github/workflows/security-release.yml"
PKG="$REPO_ROOT/.github/workflows/release-package-dot.yml"

# ── What only the runner can do: tokens, actions and order ──────────────────
test_start "release_jobs_sign_without_a_key"
assert_equals "write write write" "$(config_query "$PKG" '" ".join(d["jobs"]["package"]["permissions"][p] for p in ("contents", "id-token", "attestations"))')" \
  "the package job may sign by its identity and attest"
for job in sbom manifest provenance; do
  assert_equals "write" "$(config_query "$SEC" 'd["jobs"][args[0]]["permissions"]["id-token"]' "$job")" "$job may sign by its identity"
done
for pair in "$PKG package" "$SEC sbom" "$SEC manifest" "$SEC verify-release-integrity"; do
  assert_equals "true" "$(config_query "${pair% *}" '(lambda s: next(i for i, x in enumerate(s) if x.get("uses", "").startswith("sigstore/cosign-installer@")) < next(i for i, x in enumerate(s) if "cosign " in x.get("run", "")))(steps(args[0]))' "${pair##* }")" \
    "${pair##* } installs cosign before it uses it"
done

test_start "release_jobs_wait_for_each_other"
assert_equals "sbom provenance" "$(config_query "$SEC" '" ".join(d["jobs"]["manifest"]["needs"])')" "the manifest covers the provenance"
assert_equals "sbom provenance manifest" "$(config_query "$SEC" '" ".join(d["jobs"]["verify-release-integrity"]["needs"])')" "the check comes last"

# The generator accepts only a version tag, and must not make a second release.
test_start "release_provenance_generator_is_called_by_tag"
assert_equals "slsa-framework/slsa-github-generator/.github/workflows/generator_generic_slsa3.yml@v2.1.0 false" \
  "$(config_query "$SEC" '(lambda j: j["uses"] + " " + json.dumps(j["with"]["upload-assets"]))(d["jobs"]["provenance"])')" "and uploads nothing"

test_start "release_steps_act_on_the_release_asked_for"
assert_equals '${{ inputs.release_tag }}' "$(config_query "$SEC" 'sorted({s["env"]["RELEASE_TAG"] for s in steps() if "gh release" in s.get("run", "")})')" \
  "every step that calls gh release"

if ! runner_tools; then
  test_start "release_steps"
  assert_true "true" "skipped: no bash 4 with GNU tools here, which the steps run on"
  print_summary
  exit 0
fi

# ── The sandbox ─────────────────────────────────────────────────────────────
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/signing.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
STEP_DIR="$WORK/step"
STUBS="$WORK/stubs"
export RELEASE="$WORK/release"
mkdir -p "$STEP_DIR" "$STUBS" "$RELEASE" "$WORK/package" "$WORK/security"

cat >"$STUBS/gh" <<'SH'
#!/usr/bin/env bash
# gh release view|upload|download TAG ...: the release is the folder $RELEASE.
set -eu
[[ "$1 $3" == "release v1.2.3" ]] || exit 1
verb="$2" dir=. files=() patterns=()
shift 3
while (($#)); do
  case "$1" in
    --clobber) ;;
    --json | --jq) shift ;;
    --dir) dir="$2" && shift ;;
    --pattern) patterns+=("$2") && shift ;;
    *) files+=("$1") ;;
  esac
  shift
done
case "$verb" in
  view) ls "$RELEASE" ;;
  upload) cp "${files[@]}" "$RELEASE/" ;;
  download)
    ((${#patterns[@]})) || patterns=($(ls "$RELEASE"))
    for file in "${patterns[@]}"; do cp "$RELEASE/$file" "$dir/"; done
    ;;
esac
SH
cat >"$STUBS/cosign" <<'SH'
#!/usr/bin/env bash
# The signature of a file is its hash; who asks to verify is written down.
set -eu
verb="$1" signature="" certificate="" blob=""
shift
while (($#)); do
  case "$1" in
    --yes) ;;
    --bundle | --signature | --output-signature) signature="$2" && shift ;;
    --certificate | --output-certificate) certificate="$2" && shift ;;
    --certificate-identity | --certificate-identity-regexp | --certificate-oidc-issuer) echo "$2" >>"$RELEASE/../identity" && shift ;;
    *) blob="$1" ;;
  esac
  shift
done
if [[ "$verb" == sign-blob ]]; then
  sha256sum <"$blob" >"$signature"
  [[ -z "$certificate" ]] || echo certificate >"$certificate"
else
  [[ -z "$certificate" || -s "$certificate" ]]
  [[ "$(sha256sum <"$blob")" == "$(cat "$signature")" ]]
fi
SH
printf '#!/bin/sh\n' >"$STUBS/sleep"
chmod +x "$STUBS/gh" "$STUBS/cosign" "$STUBS/sleep"
export PATH="$STUBS:$PATH"

# passes FILE JOB STEP [VAR=value...]: run a step that must succeed.
passes() {
  workflow_step "$@"
  assert_equals "0" "$RC" "$3${OUT:+: $OUT}"
}

# ── 1. The packages ─────────────────────────────────────────────────────────
PACKAGES=(dot-1.2.3.tar.gz dot-1.2.3.zip dotfiles-install-1.2.3.sh
  dotfiles-cli_1.2.3_all.deb dotfiles-cli-1.2.3-1.noarch.rpm)
cd "$WORK/package" || exit 1
for file in "${PACKAGES[@]}"; do echo "$file" >"$file"; done
# As tools/release/build-release.sh leaves them for the job.
sha256sum dot-1.2.3.tar.gz dot-1.2.3.zip dotfiles-cli_1.2.3_all.deb dotfiles-cli-1.2.3-1.noarch.rpm >dot-1.2.3.SHA256SUMS
sha256sum dotfiles-install-1.2.3.sh >dotfiles-install-1.2.3.sh.sha256
REF=octo/dotfiles/.github/workflows/release-package-dot.yml@refs/tags/v1.2.3
echo "{}" >dot-1.2.3.cyclonedx.json

test_start "release_is_built_from_its_tag_or_not_at_all"
tag_step() {
  workflow_step "$PKG" tag "Compare the ref with the release" RELEASE_TAG=v1.2.3 DRY_RUN="$1" GITHUB_REF="$2"
}
tag_step false refs/tags/v1.2.3
assert_equals "0" "$RC" "started on the tag: $OUT"
tag_step false refs/heads/main
assert_equals "1" "$RC" "a branch is refused"
tag_step true refs/heads/main
assert_equals "0" "$RC" "but may be rehearsed"
assert_equals "tag" "$(config_query "$PKG" 'd["jobs"]["build"]["needs"]')" "nothing is built before that"

test_start "release_files_changed_since_they_were_built_stop_the_job"
passes "$PKG" package "Check what was built" VERSION=1.2.3
cp dot-1.2.3.zip kept
echo changed >>dot-1.2.3.zip
workflow_step "$PKG" package "Check what was built" VERSION=1.2.3
assert_not_equals "0" "$RC" "before anything is signed"
mv kept dot-1.2.3.zip

test_start "release_packages_are_signed_and_the_signatures_checked"
passes "$PKG" package "Sign installable assets (sigstore keyless)" VERSION=1.2.3
passes "$PKG" package "Verify the bundles we just produced" VERSION=1.2.3 GITHUB_WORKFLOW_REF="$REF"
assert_equals "$(printf '%s.sigstore.json\n' "${PACKAGES[@]}" | LC_ALL=C sort)" "$(printf '%s\n' *.sigstore.json | LC_ALL=C sort)" \
  "one bundle for each package"
assert_contains "https://github.com/$REF" "$(cat "$WORK/identity")" "by this workflow at this tag, and no other"

test_start "release_package_changed_after_signing_stops_the_job"
cp dotfiles-cli_1.2.3_all.deb kept
echo changed >>dotfiles-cli_1.2.3_all.deb
workflow_step "$PKG" package "Verify the bundles we just produced" VERSION=1.2.3 GITHUB_WORKFLOW_REF="$REF"
assert_not_equals "0" "$RC" "its bundle no longer verifies"
mv kept dotfiles-cli_1.2.3_all.deb

test_start "release_packages_have_provenance"
subjects="$(config_query "$PKG" 'next(s["with"]["subject-path"] for s in steps("package") if s.get("uses", "").startswith("actions/attest-build-provenance@"))')"
assert_equals "$(printf '%s\n' "${PACKAGES[@]}" | LC_ALL=C sort)" \
  "$(sed 's/\${{ needs\.build\.outputs\.version }}/1.2.3/' <<<"$subjects" | LC_ALL=C sort)" "every one of them is attested"

test_start "release_packages_are_uploaded_with_their_signatures"
passes "$PKG" package "Upload to release" VERSION=1.2.3 RELEASE_TAG=v1.2.3 GH_TOKEN=none
for file in "${PACKAGES[@]}"; do
  assert_file_exists "$RELEASE/$file.sigstore.json" "$file with its bundle"
done

# ── 2. The SBOM, then the manifest over everything ──────────────────────────
cd "$WORK/security" || exit 1
GIVEN=(RELEASE_TAG=v1.2.3 GH_TOKEN=none)

test_start "release_sbom_is_signed"
echo '{"sbom":1}' >dotfiles-sbom.spdx.json
passes "$SEC" sbom "Calculate hash"
HASH="$(sed -n 's/^hash=//p' "$STEP_DIR/output")"
passes "$SEC" sbom "Sign SBOM with Cosign (keyless via Fulcio + Rekor)"
passes "$SEC" sbom "Attach SBOM + Cosign artefacts to the release" "${GIVEN[@]}"

test_start "release_manifest_waits_for_every_file"
mkdir -p provenance
echo provenance >provenance/dotfiles-sbom.spdx.json.intoto.jsonl
passes "$SEC" manifest "Attach the SLSA provenance to the release" "${GIVEN[@]}"
workflow_step "$SEC" manifest "Wait for complete release asset set and download" "${GIVEN[@]}"
assert_equals "1" "$RC" "the manual is not there yet"
assert_contains "Timed out waiting for prerequisite release assets: dotfiles-manual.SHA256SUMS dotfiles-md.tar.gz dotfiles.html.gz dotfiles.epub dotfiles.pdf dotfiles.txt.gz html.tar.gz" "$OUT" \
  "and it names those files alone"
for file in dotfiles-manual.SHA256SUMS dotfiles-md.tar.gz dotfiles.html.gz dotfiles.epub dotfiles.pdf dotfiles.txt.gz html.tar.gz; do
  echo "$file" >"$RELEASE/$file"
done
passes "$SEC" manifest "Wait for complete release asset set and download" "${GIVEN[@]}"

test_start "release_manifest_covers_every_file"
passes "$SEC" manifest "Build ALL_SHA256SUMS (excludes manifest's own .sig/.pem/itself)"
assert_equals "$(printf '%s\n' "$RELEASE"/* | sed 's|.*/||' | sort)" "$(sed 's/^[0-9a-f]*  //' assets/ALL_SHA256SUMS)" "of the release"
assert_equals "$(cat assets/ALL_SHA256SUMS)" "$(cat assets/SHA256SUMS)" "and so does SHA256SUMS"
passes "$SEC" manifest "Build ALL_SHA256SUMS (excludes manifest's own .sig/.pem/itself)"
assert_not_contains "  SHA256SUMS" "$(cat assets/ALL_SHA256SUMS)" "a second run does not list the first one's"
passes "$SEC" manifest "Sign ALL_SHA256SUMS with Cosign (keyless)"
passes "$SEC" manifest "Upload signed manifest to release" "${GIVEN[@]}"

# ── 3. The check of what was published ──────────────────────────────────────
VERIFY=verify-release-integrity
test_start "release_integrity_check_accepts_what_was_signed"
: >"$WORK/identity"
passes "$SEC" "$VERIFY" "Verify SBOM hash" EXPECTED_HASH_B64="$HASH"
passes "$SEC" "$VERIFY" "Verify provenance asset exists on release" "${GIVEN[@]}"
passes "$SEC" "$VERIFY" "Download cosign signature + certificate from the release" "${GIVEN[@]}"
passes "$SEC" "$VERIFY" "Verify SBOM signature with Cosign" REPO=octo/dotfiles
passes "$SEC" "$VERIFY" "Download release assets for manifest verification" "${GIVEN[@]}"
passes "$SEC" "$VERIFY" "Verify signed manifest and every covered asset" REPO=octo/dotfiles
assert_equals "^https://github.com/octo/dotfiles/
https://token.actions.githubusercontent.com" "$(LC_ALL=C sort -u "$WORK/identity")" "and signed by a workflow of this repository"

test_start "release_integrity_check_refuses_a_changed_file"
echo changed >>release-assets/dot-1.2.3.zip
workflow_step "$SEC" "$VERIFY" "Verify signed manifest and every covered asset" REPO=octo/dotfiles
assert_not_equals "0" "$RC" "an asset"
assert_contains "dot-1.2.3.zip: FAILED" "$OUT" "which it names"
echo changed >>release-assets/ALL_SHA256SUMS
workflow_step "$SEC" "$VERIFY" "Verify signed manifest and every covered asset" REPO=octo/dotfiles
assert_not_contains "FAILED" "$OUT" "a changed manifest is not even read"
assert_not_equals "0" "$RC" "but refused"
echo changed >>dotfiles-sbom.spdx.json
workflow_step "$SEC" "$VERIFY" "Verify SBOM hash" EXPECTED_HASH_B64="$HASH"
assert_equals "1" "$RC" "and the SBOM"
rm "${RELEASE:?}/dotfiles-sbom.spdx.json.intoto.jsonl"
workflow_step "$SEC" "$VERIFY" "Verify provenance asset exists on release" "${GIVEN[@]}"
assert_equals "1" "$RC" "or a release without provenance"

print_summary
