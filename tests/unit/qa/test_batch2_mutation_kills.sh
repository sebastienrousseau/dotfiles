#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Targeted mutation-kill tests for batch-2 refactored helpers:
#   tools/docs/check-manual.sh
#   defaults/dot_local/bin/executable_extract
#   scripts/ops/chezmoi-update.sh
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/batch2-mut-kills.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# 1. defaults/dot_local/bin/executable_extract:56 (unsupported archive exits 1)
test_start "extract_rejects_unsupported_extension"
rc=0
sh "$REPO_ROOT/defaults/dot_local/bin/executable_extract" "file.unknown" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "unsupported extension exits 1"

# 2. tools/docs/check-manual.sh:50,51,56,58,60,69 (_check_one_link & check_links)
test_start "check_manual_link_resolution_and_broken_detection"
CM_COPY="$WORK/cm.sh"
: >"$CM_COPY"
while IFS= read -r line; do
  [[ "$line" == 'main "$@"' || "$line" == 'main' ]] && continue
  printf '%s\n' "$line" >>"$CM_COPY"
done <"$REPO_ROOT/tools/docs/check-manual.sh"

MREPO="$WORK/mrepo"
mkdir -p "$MREPO/docs/manual/sub" "$MREPO/docs/other"
printf '# Target\n' >"$MREPO/docs/manual/sub/target.md"
printf '# Other\n' >"$MREPO/docs/other/root.md"
printf '# Up\n' >"$MREPO/docs/manual/up.md"
cat >"$MREPO/docs/manual/sub/good.md" <<'MD'
[anchor](#local)
[rel](target.md)
[parent](../up.md)
[root](/docs/other/root.md)
MD

out_good="$(
  bash -c "
    source '$CM_COPY'
    REPO_ROOT='$MREPO'
    MANUAL_DIR='$MREPO/docs/manual'
    rc=0
    check_links || rc=\$?
    printf 'RC=%d\n' \$rc
  " 2>&1
)"
assert_contains "RC=0" "$out_good" "valid relative, parent, root, and anchor links exit 0"
assert_contains "all internal links resolve" "$out_good" "prints all internal links resolve"

printf '[broken](does-not-exist.md)\n' >>"$MREPO/docs/manual/sub/good.md"
out_bad="$(
  bash -c "
    source '$CM_COPY'
    REPO_ROOT='$MREPO'
    MANUAL_DIR='$MREPO/docs/manual'
    rc=0
    check_links || rc=\$?
    printf 'FAILS=%d\n' \$FAILS
  " 2>&1
)"
assert_contains "broken link" "$out_bad" "broken link is reported"
assert_contains "FAILS=1" "$out_bad" "and counted, which fails the run after the other checks"

# 3. scripts/ops/chezmoi-update.sh:17,18 (--force deduplication and default addition)
test_start "chezmoi_update_deduplicates_force_flag"
CU_BIN="$WORK/cubin"
mkdir -p "$CU_BIN" "$WORK/cu_home"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >"%s/chezmoi.args"\n' "$WORK" >"$CU_BIN/chezmoi"
chmod +x "$CU_BIN/chezmoi"

HOME="$WORK/cu_home" XDG_STATE_HOME="$WORK/cu_state" PATH="$CU_BIN:$PATH" \
  DOTFILES_CHEZMOI_UPDATE_FLAGS="--force" \
  bash "$REPO_ROOT/scripts/ops/chezmoi-update.sh" >/dev/null 2>&1
assert_equals 0 $? "chezmoi-update with --force exits 0"
assert_equals "update --force" "$(cat "$WORK/chezmoi.args")" "--force is not duplicated"

HOME="$WORK/cu_home" XDG_STATE_HOME="$WORK/cu_state" PATH="$CU_BIN:$PATH" \
  DOTFILES_CHEZMOI_UPDATE_FLAGS="" \
  bash "$REPO_ROOT/scripts/ops/chezmoi-update.sh" >/dev/null 2>&1
assert_equals 0 $? "chezmoi-update with empty flags exits 0"
assert_equals "update --force" "$(cat "$WORK/chezmoi.args")" "--force is added when missing"

print_summary
