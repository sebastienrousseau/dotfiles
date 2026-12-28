#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

SCRIPT_FILE="$REPO_ROOT/tools/docs/build-manual.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "script_exists"
assert_file_exists "$SCRIPT_FILE" "build-manual.sh must exist"

test_start "script_valid_syntax"
if bash -n "$SCRIPT_FILE" 2>/dev/null; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST"
fi

test_start "script_help_documents_formats"
help_out="$(bash "$SCRIPT_FILE" --help 2>&1 || true)"
assert_contains "Usage:" "$help_out" "build-manual --help prints usage"

# Slice 2: drive line coverage. build-manual.sh's no-arg + unknown-flag
# paths both fall through to a full `pandoc` build that writes
# docs/manual/{command,concept}-index.md back to the real repo
# (the script resolves $REPO_ROOT via BASH_SOURCE, bypassing the
# sandbox cwd). Limit ourselves to the --help mode here.
cov_exercise_script_help_only "$SCRIPT_FILE"

# The builder resolves the repository from its own path and writes indexes back,
# so it runs from a copy, with a stub pandoc that keeps pandoc's contract: with
# --fail-if-warnings a warning is exit 3.
COPY="$DOTFILES_COV_TMPDIR/copy"
STUBS="$DOTFILES_COV_TMPDIR/stubs"
mkdir -p "$COPY/tools" "$STUBS"
cp -R "$REPO_ROOT/tools/docs" "$COPY/tools/docs"
cp -R "$REPO_ROOT/docs" "$COPY/docs"
cp -R "$REPO_ROOT/plugins" "$COPY/plugins"
mkdir -p "$COPY/defaults"
cp "$REPO_ROOT/defaults/.chezmoidata.toml" "$COPY/defaults/"
cat >"$STUBS/pandoc" <<'EOF'
#!/usr/bin/env bash
strict=0 to="" out=""
while (($#)); do
  case "$1" in
    --fail-if-warnings) strict=1 ;;
    -t) to="$2" ;;
    -o) out="$2" ;;
  esac
  shift
done
if [[ "$to" == "${WARN_ON:-none}" ]]; then
  echo "[WARNING] Missing character: There is no ✓ in font" >&2
  ((strict)) && exit 3
fi
[[ -z "$out" ]] || echo "$to" >"$out"
EOF
printf '#!/bin/sh\nexit 0\n' >"$STUBS/xelatex"
chmod +x "$STUBS/pandoc" "$STUBS/xelatex"

# build_copy FORMAT: a full build in which pandoc warns about that format.
build_copy() {
  B_OUT="$(WARN_ON="$1" PATH="$STUBS:$PATH" bash "$COPY/tools/docs/build-manual.sh" --clean 2>&1)"
  B_RC=$?
}

test_start "build_manual_writes_every_format"
build_copy none
assert_equals "0" "$B_RC" "a build without warnings succeeds ($(tail -1 <<<"$B_OUT"))"
assert_file_exists "$COPY/_build/manual/dotfiles.pdf" "the PDF is there"

for format in html5 pdf epub3 plain; do
  test_start "build_manual_denies_warnings_$format"
  build_copy "$format"
  assert_equals "3" "$B_RC" "a warning in $format fails the build"
  assert_contains "Missing character" "$B_OUT" "and is shown"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
