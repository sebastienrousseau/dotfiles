#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The tools that build a release and the site, when a part of the work fails or
# is not needed: what was published before stays until the new is whole.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── the site and the manual ──────────────────────────────────────────────────
# A repository with only the two scripts, a registry and a python3 that does
# what the builders do to the folders; $BROKEN names the step that fails.
SITE="$WORK/repo"
mkdir -p "$SITE/tools/docs" "$SITE/docs/registry/modules" "$WORK/bin"
for file in build-site.sh build-manual-site.sh; do trace_copy "$REPO_ROOT/tools/docs/$file" "$SITE/tools/docs/$file"; done
echo doc.example.invalid >"$SITE/docs/CNAME"
echo '{}' >"$SITE/docs/registry.json"
echo module >"$SITE/docs/registry/modules/a.tar.gz"
printf '#!/bin/sh\necho "ssg 9.0.0"\n' >"$WORK/bin/ssg"
cat >"$WORK/bin/python3" <<'STAND_IN'
#!/bin/sh
step="${1##*/} $2"
[ "$step" = "${step#*"${BROKEN:-nothing}"}" ] || { echo "$1 failed" >&2; exit 5; }
case "$step" in
  ssg-build.py*) mkdir -p "$3/out" && echo new >"$3/out/index.html" ;;
esac
STAND_IN
chmod +x "${WORK:?}/bin/ssg" "${WORK:?}/bin/python3"
# build SCRIPT: builds into $WORK/public, which holds an older site; sets OUT, RC.
build() {
  rm -rf "${WORK:?}/public"
  mkdir -p "$WORK/public" && echo old | tee "$WORK/public/index.html" >"$WORK/public/gone.html"
  RC=0
  OUT="$(BROKEN="${2:-}" PATH="$WORK/bin:$PATH" "$BASH" "$SITE/tools/docs/$1" --out "$WORK/public" 2>&1)" || RC=$?
  FILES="$(cd "$WORK/public" && find . -type f | LC_ALL=C sort | tr '\n' ' ')$(cat "$WORK/public/index.html")"
}
test_start "a_site_replaces_the_one_before_it_whole"
build build-site.sh
assert_equals "0|./CNAME ./index.html ./manual/index.html ./registry.json ./registry/modules/a.tar.gz new" "$RC|$FILES" "with the manual and the registry"
assert_contains "site: built with ssg 9.0.0 into $WORK/public" "$OUT" "and says where"
build build-manual-site.sh
assert_equals "0|./index.html new" "$RC|$FILES" "so does the manual alone"
assert_contains "manual: built with ssg 9.0.0 into $WORK/public" "$OUT" "and says where"

test_start "a_site_that_cannot_be_finished_leaves_the_old_one"
for step in ssg-build.py finalize; do
  build build-site.sh "$step"
  assert_equals "5|./gone.html ./index.html old" "$RC|$FILES" "the site, when $step fails"
  build build-manual-site.sh "$step"
  assert_equals "5|./gone.html ./index.html old" "$RC|$FILES" "the manual, when $step fails"
done
build build-site.sh finalize-site.py
assert_equals "5|./gone.html ./index.html old" "$RC|$FILES" "the site, when its links do not resolve"

test_start "a_page_that_cannot_be_read_is_not_checked"
with_functions tools/docs/check-manual.sh check_links 'log() { :; }; fail() { echo "$1"; }; MANUAL_DIR=m; mkdir m; echo "[a](b.md)" >m/a.md
  _check_one_link() { echo "$2"; }; grep() { return 2; }; check_links'
assert_contains "cannot read m/a.md, so the link check is not complete" "$OUT" "and the check says so"
with_functions tools/docs/check-manual.sh check_links 'log() { echo "$1"; }; fail() { :; }; MANUAL_DIR=m; mkdir m; echo "[a](b.md)" >m/a.md
  grep() { return 2; }; check_links'
assert_equals "0|checking internal links" "$RC|$OUT" "and not that all links resolve"

# ── the archives ─────────────────────────────────────────────────────────────
test_start "a_system_without_a_rust_target_is_refused"
with_functions tools/release/build-go-helpers.sh _rust_target '_rust_target darwin arm64; _rust_target linux amd64; _rust_target windows amd64'
assert_equals "1|aarch64-apple-darwin
x86_64-unknown-linux-musl" "$RC|$OUT" "and the others have one"

test_start "the_packer_explains_itself_without_packing"
RC=0
OUT="$(cd "$WORK" && "$BASH" "$REPO_ROOT/tools/release/pack-dot.sh" --help 2>&1)" || RC=$?
assert_equals "0|Usage: pack-dot.sh --version <X.Y.Z> [--output <dir>]" "$RC|$OUT" "with --help"
assert_true '[[ ! -e "$WORK/dist" ]]' "and leaves no folder"
RC=0
OUT="$(cd "$WORK" && "$BASH" "$REPO_ROOT/tools/release/pack-dot.sh" --version v1.2.3 --output refused 2>&1)" || RC=$?
assert_equals "2" "$RC" "a version with a letter before it is refused"
assert_contains "--version X.Y.Z is required" "$OUT" "with the form it takes"
assert_true '[[ ! -e "$WORK/refused" ]]' "and nothing is packed"

test_start "a_bundle_whose_plugins_do_not_run_is_refused"
with_functions tools/release/stage-dot.sh stage_entry_smoke 'mkdir -p d/bin; printf "#!/bin/sh\necho \"\$HOME\" >\"%s/ran\"\nexit \"\$(cat \"%s/answer\")\"\n" "$HOME" "$HOME" >d/bin/dot; chmod +x d/bin/dot
  echo 0 >answer; stage_entry_smoke d; [[ "$(cat ran)" != "$HOME" && ! -e "$(cat ran)" ]] && echo "in a home of its own"; echo 1 >answer; stage_entry_smoke d'
assert_equals "1|in a home of its own
stage-dot: dot fleet namespace fails from d" "$RC|$OUT" "by name"

# ── the runners ──────────────────────────────────────────────────────────────
test_start "a_tool_of_the_runner_is_used_as_it_is"
mkdir -p "$WORK/runner" "$WORK/prefix/bin"
printf '#!/bin/sh\n[ "$1" != --prefix ] || echo "%s/prefix"\n' "$WORK" >"$WORK/bin/brew"
chmod +x "${WORK:?}/bin/brew"
for tool in $(sed -n '/^TOOLS=(/,/^)/p' "$REPO_ROOT/tools/ci/install-test-tools.sh" | tr -d '()' | sed 's/^TOOLS=//;s/#.*//') lonely; do
  ln -sf "$(type -P true)" "$WORK/prefix/bin/${tool##*:}"
done
rm "$WORK/prefix/bin/lonely" && printf '#!/bin/sh\n' >"$WORK/bin/lonely" && chmod +x "${WORK:?}/bin/lonely"
RC=0
OUT="$(PATH="$WORK/bin:$PATH" LINUXBREW="$WORK/bin/brew" RUNNER_TEMP="$WORK/runner" GITHUB_PATH="$WORK/path" RETRY_SECONDS=0 "$BASH" "$REPO_ROOT/tools/ci/install-test-tools.sh" lonely 2>&1)" || RC=$?
assert_equals "0" "$RC" "it is no failure that Homebrew has none: $(tail -n 2 <<<"$OUT")"
assert_contains "the runner has: lonely ($WORK/bin/lonely)" "$OUT" "and where it is, is said"
assert_true '[[ ! -e "$WORK/runner/test-tools/lonely" ]]' "without a link"

test_start "a_guide_is_drilled_on_the_files_alone"
with_functions tools/ci/drill-packager.sh "copy_source unpack" 'ROOT="$HOME/tree"; mkdir -p tree/.git tree/a out; echo x >tree/a/b; echo secret >tree/.git/config; git() { return 1; }; copy_source out; cd out; find . -type f'
assert_equals "0|./a/b" "$RC|$OUT" "from a folder that is no checkout"
with_functions tools/ci/drill-packager.sh drill 'ROOT="$HOME/tree" DOC=guide; git init -q tree; copy_source() { :; }; blocks() { :; }; die() { echo "$1"; exit 1; }
  script() { echo "echo \"dir=\${GIT_DIR:-none}\""; }; drill release 1.0.0 2>/dev/null; (drill mine 1.0.0 2>/dev/null)'
assert_contains "dir=$H/tree/.git" "$OUT" "and a release has the tags of this repository"

print_summary
