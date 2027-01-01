#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/release/pin-parts.py: the one file of each part with a repository of its
# own that `dot cli install <part>` installs. It is written only from files that
# their release lists and GitHub attests, and no part may be lost.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pin-parts.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
T="$WORK/root" LIST="$WORK/root/lib/dot/parts.sha256"
mkdir -p "$T/lib/dot/data" "$T/defaults" "$WORK/bin" "$WORK/up"
printf 'dotfiles_version = "1.2.3"\n' >"$T/defaults/.chezmoidata.toml"
printf 'grp|a|A|fleet secret|\ngrp|b|B|tool|\n' >"$T/lib/dot/data/groups.txt"
printf '# what this is\n' >"$LIST"
for part in fleet secret tool; do
  mkdir -p "$T/plugins/$part"
  : >"$T/plugins/$part/dot-plugin.toml"
done

# A gh with the releases in $WORK/up; it attests what no file $WORK/forged names.
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/calls"
case "$1 $2" in
  "release download") cp "$FAKE/up/${5#*/}-$3"/* "$7/" ;;
  "attestation verify") [[ ! -e "$FAKE/forged" && "$7" == refs/tags/v1.2.3 && "$8 $9" == "--signer-workflow sebastienrousseau/dotfiles/.github/workflows/reusable-part-release.yml" ]] ;;
esac
STUB
chmod +x "${WORK:?}/bin/gh"
export PATH="$WORK/bin:$PATH" FAKE="$WORK"
digest() { python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"; }
for part in fleet secret; do
  mkdir "$WORK/up/dot-$part-v1.2.3"
  file="$WORK/up/dot-$part-v1.2.3/dot-$part-1.2.3.tar.gz"
  echo "the files of $part" >"$file"
  printf '%s  dot-%s-1.2.3.tar.gz\n' "$(digest "$file")" "$part" >"${file%/*}/SHA256SUMS"
done
parts() {
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/release/pin-parts.py" --root "$T" "$@" 2>&1)" || RC=$?
  # One line for each file that was checked, so that the minute is not silent.
  CHECKED="$(grep -c ': GitHub attests it$' <<<"$OUT")"
  OUT="$(grep -v ': GitHub attests it$' <<<"$OUT")"
}

test_start "every_part_may_come_with_dot"
parts --release
assert_equals "0|pin-parts: every part comes with dot" "$RC|$OUT" "also in a release"

test_start "a_part_that_is_nowhere_is_a_fault"
rm -r "${T:?}/plugins/fleet"
parts
assert_equals "1|pin-parts: fleet is neither in plugins/ nor in the list" "$RC|$OUT" "nobody could install it"

test_start "the_line_of_a_part_is_written_from_its_release"
parts --version 1.2.3 fleet
assert_equals "0|pin-parts: 1 parts have a repository of their own" "$RC|$OUT" "and now it can be installed"
assert_equals "# what this is
$(digest "$WORK/up/dot-fleet-v1.2.3/dot-fleet-1.2.3.tar.gz")  https://github.com/sebastienrousseau/dot-fleet/releases/download/v1.2.3/dot-fleet-1.2.3.tar.gz" \
  "$(cat "$LIST")" "its digest and address, under the comment"
parts --version 1.2.3 secret
assert_equals "0|pin-parts: 2 parts have a repository of their own" "$RC|$OUT" "the one that is listed stays"
parts --release
assert_equals "0" "$RC" "good for a release: $OUT"
cp "$LIST" "$WORK/good"

test_start "the_installer_finds_what_was_written"
assert_equals "$(awk '/dot-secret/' "$LIST")" "$(
  cp "$REPO_ROOT/lib/dot/verified-download.sh" "$T/lib/dot/"
  SDK="$T/lib/dot" SCRIPT_DIR="$REPO_ROOT/plugins/cli/libexec"
  source "$REPO_ROOT/plugins/cli/libexec/part-fetch.sh"
  part_pin secret
)" "dot cli install reads the same line"

test_start "a_file_that_is_not_right_changes_nothing"
touch "$WORK/forged"
parts --version 1.2.3
assert_equals "1" "$RC" "one that the shared workflow did not make"
rm "$WORK/forged"
echo other >"$WORK/up/dot-fleet-v1.2.3/dot-fleet-1.2.3.tar.gz"
parts --version 1.2.3
assert_contains "dot-fleet-1.2.3.tar.gz is not the file that SHA256SUMS names" "$OUT" "one that its release does not list"
parts --version 1.2.4
assert_equals "1" "$RC" "one that is not released"
assert_equals "$(cat "$WORK/good")" "$(cat "$LIST")" "the list is as it was"
for words in "--version soon" "--version 1.2.3 flet" "fleet"; do
  # shellcheck disable=SC2086
  parts $words
  assert_equals "2" "$RC" "'$words' is bad usage"
done

test_start "a_line_that_is_wrong_is_a_fault"
# with SED: the good list, changed.
with() {
  sed "$1" "$WORK/good" >"$LIST"
  parts
}
with '/dot-fleet/s/1\.2\.3/1.2.4/g'
assert_equals "1|pin-parts: fleet: 1.2.4 is not at or before 1.2.3" "$RC|$OUT" "newer than the dotfiles"
with '/dot-fleet/s/1\.2\.3/1.2.2/g'
assert_equals "0" "$RC" "the version before serves while the next one is made"
parts --release
assert_equals "1|pin-parts: fleet: 1.2.2 is not 1.2.3" "$RC|$OUT" "but not in a release"
with '/dot-secret/p'
assert_equals "1|pin-parts: secret is there twice" "$RC|$OUT" "two for one part"
with '/dot-fleet/s|releases/download/v1.2.3|releases/download/v1.2.2|'
assert_contains "not the file of a part" "$OUT" "the file of another version"
with 's|sebastienrousseau/dot-fleet|somebody/dot-fleet|'
assert_contains "not the file of a part" "$OUT" "another owner"

print_summary
