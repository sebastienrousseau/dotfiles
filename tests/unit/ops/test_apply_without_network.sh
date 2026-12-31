#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# chezmoi downloads a file for the dotfiles (defaults/.chezmoiexternal.toml.tmpl)
# and applies nothing at all when it cannot, whatever its flags. All a user saw
# was `Get "https://...": dial tcp: lookup github.com`, and after `dot config
# apply` the advice to turn the backup off, which changes nothing about it.
# Now every route that applies names the file and the command that applies the
# rest. A stand-in chezmoi fails with the messages of chezmoi 2.75.0.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"
source "$SCRIPT_DIR/../../framework/generations_fixture.sh"
new_home

URL="https://github.com/sebastienrousseau/euxis/archive/refs/tags/v0.0.20.tar.gz"
HOW="DOTFILES_EXTERNALS=0 dot config apply"
UPDATE="$REPO_ROOT/scripts/ops/chezmoi-update.sh"

# The source that the stand-in names: without one there is nothing to apply.
mkdir -p "$H/installs/github-sebastienrousseau-dotfiles/9.9.9/defaults"

# chezmoi_says MESSAGE: what the stand-in fails with, asked or applying.
chezmoi_says() {
  printf '%s\n' "$1" >"$WORK/message"
  cat >"$WORK/stubs/chezmoi" <<EOF
#!$REAL_BASH
case "\$1 \${2:-}" in
  source-path*) echo "$H/installs/github-sebastienrousseau-dotfiles/9.9.9/defaults"; exit 0 ;;
  *--help*) exit 0 ;;
esac
[[ "\$1" != apply ]] || : >"$WORK/applied"
cat "$WORK/message" >&2
exit 1
EOF
  chmod +x "$WORK/stubs/chezmoi"
}

test_start "apply_names_the_download_that_failed"
for message in "chezmoi: Get \"$URL\": dial tcp: lookup github.com: no such host" \
  "chezmoi: .euxis/data: $URL: 503 Service Unavailable" \
  "chezmoi: .euxis/data: $URL: unexpected EOF"; do
  chezmoi_says "$message"
  run "$APPLY"
  assert_equals 1 "$RC" "the apply fails: $message"
  assert_contains "$message" "$OUT" "chezmoi's own words are kept"
  assert_contains "could not be downloaded: $URL" "$OUT" "the file is named"
  assert_contains "$HOW" "$OUT" "and how to apply the rest"
  assert_not_contains "DOTFILES_BACKUP_ON_APPLY" "$OUT" "no advice that does not help"
  assert_equals 1 "$(grep -c "could not be downloaded" <<<"$OUT")" "said once"
  assert_file_not_exists "$WORK/applied" "chezmoi did not apply"
done

test_start "apply_without_a_backup_names_it_too"
EXTRA=(DOTFILES_BACKUP_ON_APPLY=0)
run "$APPLY"
EXTRA=()
assert_equals 1 "$RC" "the apply fails"
assert_contains "could not be downloaded: $URL" "$OUT" "the file is named"

test_start "updates_name_it"
cat >"$WORK/stubs/mise" <<EOF
#!$REAL_BASH
case "\$1" in
  latest) echo 9.9.9 ;;
  where) echo "$H/installs/github-sebastienrousseau-dotfiles/9.9.9" ;;
esac
EOF
chmod +x "$WORK/stubs/mise"
mkdir -p "$H/installs/github-sebastienrousseau-dotfiles/9.9.9/defaults"
echo defaults >"$H/installs/github-sebastienrousseau-dotfiles/9.9.9/.chezmoiroot"
EXTRA=(DOTFILES_INSECURE=1)
run "$UPDATE"
EXTRA=()
assert_equals 1 "$RC" "dot config update fails: $OUT"
assert_file_exists "$WORK/applied" "it was the apply that failed"
assert_contains "could not be downloaded: $URL" "$OUT" "the file is named"
assert_contains "$HOW" "$OUT" "and how to apply the rest"

test_start "another_failure_is_not_called_a_download"
chezmoi_says 'chezmoi: .zshrc: template: dot_zshrc.tmpl:3: error calling gitHubLatestRelease: Get "https://api.github.com/x": EOF'
rm -f "$WORK/applied"
run "$APPLY"
assert_equals 1 "$RC" "the apply fails"
assert_not_contains "$HOW" "$OUT" "nothing is said of a download"
assert_contains "DOTFILES_BACKUP_ON_APPLY=0" "$OUT" "the general advice stays"

test_start "the_setting_leaves_the_download_out"
if command -v chezmoi >/dev/null 2>&1; then
  printf '[data]\n' >"$WORK/chezmoi.toml"
  # render [SETTING]: the list of downloads, as chezmoi reads it.
  render() {
    env ${1:+"$1"} chezmoi --source "$REPO_ROOT/defaults" --config "$WORK/chezmoi.toml" \
      --destination "$WORK/home" execute-template <"$REPO_ROOT/defaults/.chezmoiexternal.toml.tmpl"
  }
  assert_not_contains "url" "$(render DOTFILES_EXTERNALS=0)" "0 leaves it out"
  assert_contains "url" "$(render DOTFILES_EXTERNALS=1)" "1 keeps it"
  assert_contains "url" "$(render)" "and so does no setting"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
