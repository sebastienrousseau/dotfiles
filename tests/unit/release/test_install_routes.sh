#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The install-routes workflow's two helpers (WP-B3.6, F23):
# render-route.sh points the Homebrew formula or Scoop manifest at a locally
# built archive, and check-route-version.sh fails a leg whose installed dot
# does not report the release version. Runs both on fixture archives and
# stand-in commands.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

RENDER="$REPO_ROOT/tools/ci/render-route.sh"
CHECK="$REPO_ROOT/tools/ci/check-route-version.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# A fixture archive and its hash, as the build job names them.
printf 'fixture\n' >"$WORK/dot-9.8.7.tar.gz"
printf 'fixture\n' >"$WORK/dot-9.8.7.zip"
SHA="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$WORK/dot-9.8.7.tar.gz")"

# run <cmd...>: exit code in $RC, combined output in $OUT.
run() {
  RC=0
  OUT="$("$@" 2>&1)" || RC=$?
}

# A stand-in installed dot printing <version>.
fake_dot() {
  printf '#!/usr/bin/env bash\necho "dot %s"\n' "$1" >"$WORK/dot"
  chmod +x "$WORK/dot"
}

test_start "the_right_version_passes"
fake_dot 9.8.7
run bash "$CHECK" brew 9.8.7 "$WORK/dot" --version
assert_equals "0" "$RC" "dot 9.8.7 for release 9.8.7"

test_start "a_wrong_version_fails_the_leg"
fake_dot 9.8.6
run bash "$CHECK" brew 9.8.7 "$WORK/dot" --version
assert_equals "1" "$RC" "dot 9.8.6 for release 9.8.7"

test_start "the_failure_names_the_route_and_both_versions"
assert_contains "brew: installed version is 9.8.6, want 9.8.7" "$OUT" "route, got and want"

test_start "a_failing_command_fails_the_leg"
run bash "$CHECK" nix 9.8.7 false
assert_equals "1" "$RC" "the installed command must run"

test_start "no_version_in_the_output_fails_the_leg"
run bash "$CHECK" npm 9.8.7 echo "no version here"
assert_equals "1" "$RC" "output without a version"

test_start "a_command_that_fails_after_printing_the_version_fails_the_leg"
printf '#!/usr/bin/env bash\necho "dot 9.8.7"\nexit 3\n' >"$WORK/dot"
run bash "$CHECK" brew 9.8.7 "$WORK/dot" --version
assert_equals "1" "$RC" "the exit code counts, not only the output"

test_start "the_first_version_printed_is_dot_s"
printf '#!/usr/bin/env bash\necho "dot 9.8.7 (chezmoi 2.1.0)"\n' >"$WORK/dot"
run bash "$CHECK" brew 9.8.7 "$WORK/dot" --version
assert_equals "0" "$RC" "a later version (a dependency's) is ignored"

test_start "check_without_a_command_is_a_usage_error"
run bash "$CHECK" brew 9.8.7
assert_equals "2" "$RC" "route, version and a command"

test_start "check_usage_error"
run bash "$CHECK" brew v9.8.7 true
assert_equals "2" "$RC" "the release version is X.Y.Z"

test_start "brew_formula_points_at_the_archive"
run bash "$RENDER" brew "$REPO_ROOT/pkg/brew/dot.rb" "$WORK/dot-9.8.7.tar.gz" "file://$WORK/dot-9.8.7.tar.gz"
assert_contains "  url \"file://$WORK/dot-9.8.7.tar.gz\"" "$OUT" "the url line"

test_start "brew_formula_carries_the_archive_hash"
assert_contains "  sha256 \"$SHA\"" "$OUT" "the sha256 line"

test_start "brew_formula_keeps_the_rest"
assert_contains "class Dot < Formula" "$OUT" "the formula body is unchanged"

test_start "brew_formula_without_a_url_line_is_refused"
printf 'class Dot < Formula\nend\n' >"$WORK/bad.rb"
run bash "$RENDER" brew "$WORK/bad.rb" "$WORK/dot-9.8.7.tar.gz" "file://$WORK/dot-9.8.7.tar.gz"
assert_equals "1" "$RC" "a template the release cannot rewrite either"

test_start "brew_formula_without_a_sha256_line_is_refused"
printf 'class Dot < Formula\n  url "https://x/dot-1.0.0.tar.gz"\nend\n' >"$WORK/bad.rb"
run bash "$RENDER" brew "$WORK/bad.rb" "$WORK/dot-9.8.7.tar.gz" "file://$WORK/dot-9.8.7.tar.gz"
assert_equals "1" "$RC" "both lines must be there to rewrite"

test_start "scoop_manifest_points_at_the_archive"
run bash "$RENDER" scoop "$REPO_ROOT/pkg/scoop/dot.json" "$WORK/dot-9.8.7.zip" "http://127.0.0.1:8000/dot-9.8.7.zip"
assert_equals "9.8.7|http://127.0.0.1:8000/dot-9.8.7.zip|sha256:$SHA|dot-9.8.7|http://127.0.0.1:8000/dot-9.8.7.zip|sha256:$SHA|dot-9.8.7" \
  "$(printf '%s' "$OUT" | python3 -c 'import json,sys; d=json.load(sys.stdin); a=d["architecture"]; print("|".join([d["version"]] + [a[k][f] for k in ("64bit","arm64") for f in ("url","hash","extract_dir")]))')" \
  "version, and url, hash and folder for both architectures"

test_start "an_archive_not_named_for_a_version_is_refused"
printf 'x\n' >"$WORK/dot.tar.gz"
run bash "$RENDER" brew "$REPO_ROOT/pkg/brew/dot.rb" "$WORK/dot.tar.gz" "file://$WORK/dot.tar.gz"
assert_equals "2" "$RC" "dot-X.Y.Z archives only"

test_start "an_archive_named_only_for_a_version_is_refused"
printf 'x\n' >"$WORK/9.8.7.tar.gz"
run bash "$RENDER" brew "$REPO_ROOT/pkg/brew/dot.rb" "$WORK/9.8.7.tar.gz" "file://$WORK/9.8.7.tar.gz"
assert_equals "2" "$RC" "the dot- prefix is part of the name"

# field FILE EXPRESSION: what bash, as makepkg does, reads from a PKGBUILD.
field() { bash -c 'source "$1" && eval "printf %s \"$2\""' _ "$1" "$2"; }

test_start "aur_pkgbuild_carries_the_version_and_hash"
run bash "$RENDER" aur "$REPO_ROOT/pkg/aur/PKGBUILD" "$WORK/dot-9.8.7.tar.gz"
printf '%s\n' "$OUT" >"$WORK/PKGBUILD"
assert_equals "0|9.8.7|$SHA" "$RC|$(field "$WORK/PKGBUILD" '$pkgver')|$(field "$WORK/PKGBUILD" '${sha256sums[*]}')" "from the archive"
assert_equals "dot-9.8.7.tar.gz::https://github.com/sebastienrousseau/dotfiles/releases/download/v9.8.7/dot-9.8.7.tar.gz" \
  "$(field "$WORK/PKGBUILD" '${source[*]}')" "and names that release's archive"

test_start "aur_template_matches_no_archive"
assert_equals "$(printf '0%.0s' {1..64})" "$(field "$REPO_ROOT/pkg/aur/PKGBUILD" '${sha256sums[*]}')" "it does not tell makepkg to skip the check"

test_start "aur_pkgbuild_without_its_lines_is_refused"
for line in 'pkgver=1.0.0' "sha256sums=('SKIP')"; do
  printf '%s\n' "$line" >"$WORK/bad"
  run bash "$RENDER" aur "$WORK/bad" "$WORK/dot-9.8.7.tar.gz"
  assert_equals "1" "$RC" "only $line"
done

test_start "cachyos_pkgbuild_has_a_name_and_a_command_of_its_own"
run bash "$RENDER" cachyos "$REPO_ROOT/pkg/aur/PKGBUILD" "$WORK/dot-9.8.7.tar.gz"
printf '%s\n' "$OUT" >"$WORK/PKGBUILD"
assert_equals "0|dotfiles-cli|9.8.7|$SHA|dot-cli-git|" "$RC|$(field "$WORK/PKGBUILD" '$pkgname|$pkgver|${sha256sums[*]}|${conflicts[*]}|${provides[*]:-}')" "from the AUR's"
assert_contains "make install COMMAND=dot-cli " "$OUT" "Graphviz keeps dot"

test_start "alpine_apkbuild_carries_the_version_and_hash"
run bash "$RENDER" alpine "$REPO_ROOT/pkg/alpine/APKBUILD" "$WORK/dot-9.8.7.tar.gz"
printf '%s\n' "$OUT" >"$WORK/APKBUILD"
SHA512="$(python3 -c 'import hashlib,sys; print(hashlib.sha512(open(sys.argv[1],"rb").read()).hexdigest())' "$WORK/dot-9.8.7.tar.gz")"
assert_equals "0|9.8.7|$SHA512 dot-9.8.7.tar.gz" "$RC|$(field "$WORK/APKBUILD" '$pkgver|$(echo $sha512sums)')" "from the archive"

test_start "nixpkgs_package_carries_the_version_and_hash"
run bash "$RENDER" nixpkgs "$REPO_ROOT/pkg/nixpkgs/package.nix" "$WORK/dot-9.8.7.tar.gz"
SRI="$(python3 -c 'import base64,sys; print(base64.b64encode(bytes.fromhex(sys.argv[1])).decode())' "$SHA")"
assert_contains 'version = "9.8.7";' "$OUT" "its version"
assert_contains "hash = \"sha256-$SRI\";" "$OUT" "its hash, as Nix writes it"

test_start "a_recipe_without_its_lines_is_refused"
: >"$WORK/bad"
for route in cachyos alpine nixpkgs; do
  run bash "$RENDER" "$route" "$WORK/bad" "$WORK/dot-9.8.7.tar.gz"
  assert_equals "1" "$RC" "$route"
done

test_start "render_usage_error"
run bash "$RENDER" aur "$REPO_ROOT/pkg/aur/PKGBUILD" "$WORK/dot-9.8.7.tar.gz" "file://x"
assert_equals "2" "$RC" "a PKGBUILD names its own url"
run bash "$RENDER" brew "$REPO_ROOT/pkg/brew/dot.rb" "$WORK/dot-9.8.7.tar.gz"
assert_equals "2" "$RC" "a formula needs one"
run bash "$RENDER" apt "$REPO_ROOT/pkg/aur/PKGBUILD" "$WORK/dot-9.8.7.tar.gz"
assert_equals "2" "$RC" "an unknown route"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
