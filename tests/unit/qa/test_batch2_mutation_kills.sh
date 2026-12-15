#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Targeted mutation-kill tests for batch-2 refactored helpers:
#   tools/docs/check-manual.sh
#   defaults/dot_local/bin/executable_extract
#   install/lib/upgrade_neovim_nightly.sh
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
    printf 'RC=%d\n' "\$rc"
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
    printf 'RC=%d\n' "\$rc"
  " 2>&1
)"
assert_contains "broken link" "$out_bad" "broken link is reported"
assert_contains "RC=1" "$out_bad" "broken link makes check_links return 1"

# 3. install/lib/upgrade_neovim_nightly.sh:40,42 (verify_nvim_checksum)
test_start "upgrade_neovim_verify_checksum_accepts_match_and_rejects_mismatch"
NV_COPY="$WORK/nv_funcs.sh"
: >"$NV_COPY"
in_fn=0
while IFS= read -r line; do
  case "$line" in
    'sha256_file() {' | 'verify_nvim_checksum() {') in_fn=1 ;;
  esac
  if [[ "$in_fn" -eq 1 ]]; then
    printf '%s\n' "$line" >>"$NV_COPY"
    [[ "$line" == '}' ]] && in_fn=0
  fi
done <"$REPO_ROOT/install/lib/upgrade_neovim_nightly.sh"

NV_DIR="$WORK/nv"
mkdir -p "$NV_DIR"
printf 'neovim-payload\n' >"$NV_DIR/nvim-linux-x86_64.tar.gz"
good_sha="$(shasum -a 256 "$NV_DIR/nvim-linux-x86_64.tar.gz" 2>/dev/null | awk '{print $1}' || sha256sum "$NV_DIR/nvim-linux-x86_64.tar.gz" | awk '{print $1}')"
printf '%s  nvim-linux-x86_64.tar.gz\n' "$good_sha" >"$NV_DIR/nvim-linux-x86_64.tar.gz.sha256sum"

(cd "$NV_DIR" && source "$NV_COPY" && verify_nvim_checksum) >/dev/null 2>&1
assert_equals 0 $? "matching checksum passes"

printf '0000000000000000000000000000000000000000000000000000000000000000  nvim-linux-x86_64.tar.gz\n' >"$NV_DIR/nvim-linux-x86_64.tar.gz.sha256sum"
rc=0
(cd "$NV_DIR" && source "$NV_COPY" && verify_nvim_checksum) >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "mismatched checksum exits 1"

# 4. scripts/ops/chezmoi-update.sh:17,18 (--force deduplication and default addition)
test_start "chezmoi_update_deduplicates_force_flag"
CU_BIN="$WORK/cubin"
mkdir -p "$CU_BIN"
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
