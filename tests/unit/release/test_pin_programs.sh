#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/release/pin-programs.py: the list of the files that an apply installs of
# the programs with a repository of their own. It is whole or empty, and is
# written only from files that their release lists and GitHub attests.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pin-programs.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
LIST="$WORK/root/lib/dot/programs.sha256"
mkdir -p "$WORK/root/lib/dot" "$WORK/root/defaults" "$WORK/bin" "$WORK/up"
printf 'dotfiles_version = "1.2.3"\n' >"$WORK/root/defaults/.chezmoidata.toml"
empty() { printf '# what this is\n' >"$LIST"; }
empty

# A gh with the releases in $WORK/up, and what it attests in $WORK/attested.
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/calls"
case "$1 $2" in
  "release download")
    name="${5#*/}"
    [[ -d "$FAKE/up/$name-$3" ]] || { echo "release not found" >&2; exit 1; }
    cp "$FAKE/up/$name-$3"/* "$7/"
    ;;
  "attestation verify") [[ "$5" == "sebastienrousseau/$(cat "$FAKE/attested/$(sha256sum "$3" | cut -c1-64)" 2>/dev/null)" && "$7" == refs/tags/v1.2.3 ]] ;;
esac
STUB
chmod +x "${WORK:?}/bin/gh"
command -v sha256sum >/dev/null 2>&1 || {
  printf '#!/bin/sh\nexec shasum -a 256 "$@"\n' >"${WORK:?}/bin/sha256sum"
  chmod +x "${WORK:?}/bin/sha256sum"
}
export PATH="$WORK/bin:$PATH" FAKE="$WORK"

# releases: 1.2.3 of each program, all of it right.
releases() {
  local program system folder
  rm -rf "${WORK:?}/up" "${WORK:?}/attested"
  mkdir -p "$WORK/up" "$WORK/attested"
  for program in dot-ai dot-mcp dot-policy dot-ui; do
    folder="$WORK/up/$program-v1.2.3"
    mkdir "$folder"
    for system in darwin-amd64 darwin-arm64 linux-amd64 linux-arm64; do
      echo "$program for $system" >"$folder/$program-1.2.3-$system.tar.gz"
    done
    (cd "$folder" && sha256sum -- *.tar.gz >SHA256SUMS)
    while read -r digest _; do echo "$program" >"$WORK/attested/$digest"; done <"$folder/SHA256SUMS"
  done
}
pinned() {
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/release/pin-programs.py" --root "$WORK/root" "$@" 2>&1)" || RC=$?
  # One line for each file that was checked, so that the minute is not silent.
  CHECKED="$(grep -c ': GitHub attests it$' <<<"$OUT")"
  OUT="$(grep -v ': GitHub attests it$' <<<"$OUT")"
}

test_start "no_program_may_be_pinned_but_not_in_a_release"
pinned
assert_equals "0" "$RC" "until they are released: $OUT"
pinned --release
assert_equals "1|pin-programs: no program is pinned" "$RC|$OUT" "a release installs them from their own repositories"

test_start "the_list_is_written_from_the_releases"
releases
pinned --version 1.2.3
assert_equals "0|pin-programs: 16 files are pinned" "$RC|$OUT" "all four for all four systems"
assert_equals "16" "$CHECKED" "and each was named when it was checked"
assert_equals "# what this is" "$(head -n 1 "$LIST")" "what the list says about itself stays"
sum="$(sha256sum "$WORK/up/dot-ui-v1.2.3/dot-ui-1.2.3-linux-arm64.tar.gz" | cut -c1-64)"
assert_equals "$sum  https://github.com/sebastienrousseau/dot-ui/releases/download/v1.2.3/dot-ui-1.2.3-linux-arm64.tar.gz" \
  "$(grep 'dot-ui-.*linux-arm64' "$LIST")" "a digest and an address in each line"
assert_equals "16" "$(grep -c '^attestation verify' "$WORK/calls")" "each is attested"
pinned --release
assert_equals "0" "$RC" "and good for a release: $OUT"
cp "$LIST" "$WORK/good"

test_start "the_installer_reads_what_was_written"
assert_equals "$(grep 'dot-ai-.*linux-amd64' "$LIST")" "$(
  cp "$REPO_ROOT"/lib/dot/{install-go-helper,verified-download}.sh "$WORK/root/lib/dot/"
  source "$WORK/root/lib/dot/install-go-helper.sh"
  _dot_helper_platform() { echo linux-amd64; }
  _dot_program_pin dot-ai
)" "the line for this program and system"

test_start "a_file_that_is_not_right_changes_nothing"
echo other >"$WORK/up/dot-policy-v1.2.3/dot-policy-1.2.3-linux-amd64.tar.gz"
pinned --version 1.2.3
assert_equals "1" "$RC" "not what SHA256SUMS names"
assert_contains "dot-policy-1.2.3-linux-amd64.tar.gz is not the file that SHA256SUMS names" "$OUT" "and it says which"
releases
rm "$WORK/attested/$(sha256sum "$WORK/up/dot-ui-v1.2.3/dot-ui-1.2.3-darwin-arm64.tar.gz" | cut -c1-64)"
pinned --version 1.2.3
assert_equals "1" "$RC" "not attested"
pinned --version 1.2.4
assert_equals "1" "$RC" "not released"
pinned --version soon
assert_equals "2" "$RC" "not a version"
assert_equals "" "$(diff "$WORK/good" "$LIST")" "the list is as it was"

test_start "a_list_that_is_not_whole_is_a_fault"
# with SED: the good list, changed.
with() {
  sed "$1" "$WORK/good" >"$LIST"
  pinned
}
with '/dot-mcp-.*linux-amd64/d'
assert_equals "1|pin-programs: dot-mcp for linux-amd64 is missing" "$RC|$OUT" "a computer would go without"
with '/dot-mcp-.*linux-amd64/p'
assert_contains "dot-mcp for linux-amd64 is not one of ours, or is there twice" "$OUT" "two for one system"
with '/dot-ui-.*linux-amd64/s/1\.2\.3/1.2.2/g'
assert_equals "1|pin-programs: more than one version: 1.2.2, 1.2.3" "$RC|$OUT" "they release together"
with 's/1\.2\.3/1.2.4/g'
assert_contains "1.2.4 is not at or before 1.2.3" "$OUT" "newer than the dotfiles"
with 's/1\.2\.3/1.2.2/g'
assert_equals "0" "$RC" "the version before serves while the next one is made"
pinned --release
assert_equals "1|pin-programs: 1.2.2 is not 1.2.3" "$RC|$OUT" "but not in a release"
with 's|github.com/sebastienrousseau/dot-ai|github.com/somebody/dot-ai|'
assert_equals "1" "$RC" "another owner"
with 's|/dot-ai/releases|/dot-ui/releases|'
assert_contains "not a file of a release" "$OUT" "another repository"

print_summary
