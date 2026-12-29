#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The Perplexity CLI in `dot ai`: its installer runs only when it matches the
# pinned checksum, an installed CLI updates itself, and Codex and Perplexity
# each get a short file that sends them to the standards in ~/Code.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t ai-perplexity.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
BIN="$WORK/bin"
CALLS="$WORK/calls"
mkdir -p "$BIN" "$WORK/home"
: >"$CALLS"

# The one the manifest pins; the installer must fetch it.
URL="$(awk '$2 ~ "^https://releases.perplexity.ai/" { print $2 }' "$REPO_ROOT/security/remote-installers.sha256")"

# The fixture installer records its environment, then exits INSTALLER_RC.
cat >"$WORK/installer.sh" <<SH
#!/bin/sh
echo "installer no-path=\${PERPLEXITY_NO_MODIFY_PATH:-}" >>"$CALLS"
exit "\${INSTALLER_RC:-0}"
SH
# curl: copy the fixture to -o's file and record the URL (the last word).
cat >"$BIN/curl" <<SH
#!/usr/bin/env bash
for last; do :; done
echo "curl \$last" >>"$CALLS"
while [[ \$# -gt 0 ]]; do
  [[ "\$1" == -o ]] && cp "$WORK/installer.sh" "\$2"
  shift
done
SH
chmod +x "$BIN/curl"

# pin SHA: a manifest that pins the installer's URL to SHA.
pin() { printf '%s  %s\n' "$1" "$URL" >"$WORK/manifest"; }

# install: run install_perplexity_native; sets RC and OUT, empties CALLS first.
install() {
  : >"$CALLS"
  RC=0
  OUT="$(HOME="$WORK/home" PATH="$BIN:/usr/bin:/bin" DOTFILES_INSTALLER_MANIFEST="$WORK/manifest" \
    bash -c '
      set -euo pipefail
      source "$1/lib/dot/utils.sh"
      source "$1/plugins/ai/libexec/ai/ai-install.sh"
      install_perplexity_native' _ "$REPO_ROOT" 2>&1)" || RC=$?
}

sum="$({ sha256sum "$WORK/installer.sh" 2>/dev/null || shasum -a 256 "$WORK/installer.sh"; } | awk '{print $1}')"

test_start "perplexity_installer_is_pinned_to_one_release"
assert_equals "1" "$(grep -c . <<<"$URL")" "the manifest has a checksum for one URL"
assert_contains "-install-build-" "$URL" "the URL names one build, not the installer that changes"

test_start "perplexity_installs_from_the_pinned_installer"
pin "$sum"
install
assert_equals "0" "$RC" "rc"
assert_file_contains "$CALLS" "curl $URL" "the pinned URL is fetched"
assert_file_contains "$CALLS" "installer no-path=1" "it runs, and leaves the shell files alone"

test_start "perplexity_installer_with_another_checksum_never_runs"
pin "$(printf '%064d' 0)"
install
assert_equals "0" "$RC" "a failed download does not stop a bulk install"
assert_equals "0" "$(grep -c '^installer' "$CALLS")" "the installer is not run"
assert_contains "validation failed" "$OUT" "the failure is reported"

test_start "perplexity_failed_install_is_reported"
pin "$sum"
export INSTALLER_RC=1
install
unset INSTALLER_RC
assert_equals "0" "$RC" "rc"
assert_contains "install failed" "$OUT" "the failure is reported"

test_start "perplexity_already_installed_updates_itself"
printf '#!/bin/sh\necho "perplexity $*" >>"%s"\n' "$CALLS" >"$BIN/perplexity"
chmod +x "$BIN/perplexity"
install
assert_equals "perplexity update" "$(cat "$CALLS")" "only perplexity update runs"
assert_equals "0" "$RC" "a finished update is a success"
printf '#!/bin/sh\nexit 1\n' >"$BIN/perplexity"
install
assert_equals "0" "$RC" "a failed update does not stop a bulk install"
assert_contains "update failed" "$OUT" "the failed update is reported"

test_start "codex_and_perplexity_are_sent_to_the_standards"
if command -v chezmoi >/dev/null 2>&1; then
  # The maintainer's own files: see tests/unit/misc/test_maintainer_only.sh.
  printf '[data.features]\nmaintainer = true\n' >"$WORK/chezmoi.toml"
  rc=0
  env -i HOME="$WORK/home" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" \
    --source "$REPO_ROOT" --destination "$WORK/home" --persistent-state "$WORK/state" \
    apply --force --no-tty --exclude=scripts \
    "$WORK/home/.codex" "$WORK/home/.perplexity" >"$WORK/apply.log" 2>&1 || rc=$?
  assert_equals "0" "$rc" "both folders apply"
  for agent in codex perplexity; do
    file="$WORK/home/.$agent/AGENTS.md"
    assert_file_exists "$file" "$agent has a personal instructions file"
    # shellcheck disable=SC2088 # the literal text the agent reads
    assert_file_contains "$file" "~/Code/AGENTS.md" "$agent is told to read the standards"
    # Both tools cut long instruction files short: this one must stay small.
    assert_equals "yes" "$([[ "$(wc -c <"$file")" -lt 4096 ]] && echo yes || echo no)" \
      "$agent's file is under 4 KB"
  done
  # shellcheck disable=SC2012 # one known path
  assert_equals "drwx------" "$(ls -ld "$WORK/home/.perplexity" | cut -c1-10)" \
    "the .perplexity folder, which can hold a sign-in, is private"
else
  printf '%b\n' "  ${YELLOW}∼${NC} skipped: chezmoi is not installed"
fi

test_summary
