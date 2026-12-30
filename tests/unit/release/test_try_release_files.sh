#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The scripts CI tries a release's files with must fail when a file is bad:
# tools/ci/check-installed-dot.sh (every package) and
# tools/ci/run-go-helpers.sh (P1.11), on stand-in programs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-try-release.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/helpers"

run() {
  RC=0
  OUT="$("$@" 2>&1)" || RC=$?
}

# installed VERSION FOUND CHECK...: a dot whose doctor finds FOUND on PATH and
# fails each CHECK.
installed() {
  local version="$1" found="$2" name
  shift 2
  {
    printf '{"results":[{"check":"dot PATH","status":"pass","message":"%s"}' "$found"
    for name in "$@"; do printf ',{"check":"%s","status":"fail","message":"missing"}' "$name"; done
    echo ']}'
  } >"$WORK/report.json"
  cat >"$WORK/bin/dot" <<EOF
#!/usr/bin/env bash
[[ "\$1" != --version ]] || { echo "dot $version"; exit 0; }
echo "\$HOME" >"$WORK/home"
cat "$WORK/report.json"
exit 1
EOF
  chmod +x "${WORK:?}/bin/dot"
}
check() { run bash "$REPO_ROOT/tools/ci/check-installed-dot.sh" deb 9.8.7 "$WORK/bin/dot" "$@"; }

if command -v jq >/dev/null 2>&1; then
  test_start "an_installed_dot_that_works_passes"
  installed 9.8.7 "$WORK/bin/dot" "chezmoi state" .zshrc fish_plugins
  check
  assert_equals "0" "$RC" "a new home has no dotfiles: $OUT"
  assert_false '[[ "$(cat "$WORK/home")" == "$HOME" || -e "$(cat "$WORK/home")" ]]' "it ran in a home of its own, now gone"

  test_start "a_missing_dependency_fails"
  installed 9.8.7 "$WORK/bin/dot" chezmoi
  check
  assert_equals "1" "$RC" "chezmoi, where the package should bring it"
  assert_contains "faults the installed dot: chezmoi: missing" "$OUT" "and is named"
  check no-chezmoi
  assert_equals "0" "$RC" "not where the distribution has none"
  installed 9.8.7 "$WORK/bin/dot" git
  check no-chezmoi
  assert_equals "1" "$RC" "any other always"

  test_start "a_wrong_dot_fails"
  installed 9.8.6 "$WORK/bin/dot"
  check
  assert_equals "1" "$RC" "another version"
  installed 9.8.7 /usr/bin/env
  check
  assert_equals "1" "$RC" "another dot on PATH"
  installed 9.8.7 "$WORK/bin/dot"
  echo "Traceback" >"$WORK/report.json"
  check
  assert_equals "1" "$RC" "a report that is not JSON"
else
  echo "SKIP: jq is not installed"
fi

# archive PLATFORM SUFFIX VERSION [FILE...]: helpers of VERSION, less FILEs.
archive() {
  local platform="$1" suffix="$2" version="$3" file
  shift 3
  rm -rf "${WORK:?}/helpers"
  mkdir "$WORK/helpers"
  for file in LICENSE-APACHE LICENSE-MIT THIRD-PARTY-LICENSES.txt; do echo terms >"$WORK/helpers/$file"; done
  for file in dot-ai-tui dot-mcp dot-policy dot-ui; do
    printf '#!/usr/bin/env bash\n[[ "$1" == --version ]] && echo "%s %s"\n' "$file" "$version" >"$WORK/helpers/$file$suffix"
  done
  chmod +x "${WORK:?}"/helpers/dot-*
  for file in "$@"; do rm "${WORK:?}/helpers/$file"; done
  tar -czf "$WORK/dot-helpers-9.8.7-$platform.tar.gz" -C "$WORK/helpers" .
}
try() { run bash "$REPO_ROOT/tools/ci/run-go-helpers.sh" "$WORK/dot-helpers-9.8.7-$1.tar.gz" 9.8.7; }

test_start "helpers_that_run_pass"
archive linux-amd64 "" 9.8.7
try linux-amd64
assert_equals "0" "$RC" "all four report the version: $OUT"
archive windows-amd64 .exe 9.8.7 dot-ui.exe dot-ai-tui.exe
try windows-amd64
assert_equals "0" "$RC" "with .exe on Windows, which gets two: $OUT"

test_start "helpers_that_do_not_run_fail"
archive linux-amd64 "" dev
try linux-amd64
assert_equals "1" "$RC" "no version built in"
archive linux-amd64 "" 9.8.7 dot-ui
try linux-amd64
assert_equals "1" "$RC" "a program missing"
archive linux-amd64 "" 9.8.7 THIRD-PARTY-LICENSES.txt
try linux-amd64
assert_equals "1" "$RC" "licences missing"
assert_contains "no THIRD-PARTY-LICENSES.txt" "$OUT" "and named"

test_start "usage"
run bash "$REPO_ROOT/tools/ci/run-go-helpers.sh" "$WORK/none.tar.gz" 9.8.7
assert_equals "2" "$RC" "no archive"
run bash "$REPO_ROOT/tools/ci/check-installed-dot.sh" deb 9.8.7 "$WORK/none"
assert_equals "2" "$RC" "no dot"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
