#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Every place that turns `chezmoi status`/`verify` into a drift verdict must
# exclude the `always` entry type. defaults/run_before_macos-icloud-symlinks
# is pending on every apply by design, so without the flag a synchronised
# macOS machine reads as drifted forever (v0.2.520 regression).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "always_run_script_exists_so_the_guard_is_load_bearing"
assert_file_exists "$REPO_ROOT/defaults/run_before_macos-icloud-symlinks.sh.tmpl" \
  "the always-run hook this guard exists for is still in the tree"

# A chezmoi that lists the always-run script as pending unless told not to,
# as the real one does, and records what it was asked.
CALLS="$DOTFILES_COV_TMPDIR/chezmoi.calls"
mkdir -p "$DOTFILES_COV_TMPDIR/drift-bin"
cat >"$DOTFILES_COV_TMPDIR/drift-bin/chezmoi" <<SH
#!/bin/sh
echo "\$*" >>"$CALLS"
case "\$*" in
  *--exclude=always*) ;;
  status*) echo " R macos-icloud-symlinks.sh" ;;
  verify*) exit 1 ;;
  source-path) echo "$REPO_ROOT/defaults" ;;
esac
SH
chmod +x "${DOTFILES_COV_TMPDIR:?}/drift-bin/chezmoi"

for caller in plugins/doctor/libexec/diagnose.sh plugins/doctor/libexec/health.sh plugins/doctor/libexec/scorecard.sh \
  plugins/doctor/libexec/drift-dashboard.sh "bin/dot fleet status" "bin/dot fleet drift"; do
  test_start "drift_caller_excludes_always_$(tr -c 'a-z0-9\n' '_' <<<"${caller##*/}")"
  read -r -a words <<<"$caller"
  : >"$CALLS"
  PATH="$DOTFILES_COV_TMPDIR/drift-bin:/usr/bin:/bin" NO_COLOR=1 DOTFILES_NONINTERACTIVE=1 \
    bash "$REPO_ROOT/${words[0]}" ${words[@]+"${words[@]:1}"} </dev/null >/dev/null 2>&1 || true
  asked="$(awk '$1 == "status" || $1 == "verify"' "$CALLS")"
  assert_not_empty "$asked" "$caller asks chezmoi"
  assert_equals "" "$(grep -v -- '--exclude=always' <<<"$asked")" "and never about always-run scripts"
done

print_summary
