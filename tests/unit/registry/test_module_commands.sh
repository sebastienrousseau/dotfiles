#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# A plugin of someone else's, from its files to `dot hello`: built, published
# in a signed index and installed with `dot cli install`, with nothing of dot's
# own changed. It runs only as long as the signature, the archive and the
# installed files agree (lib/dot/user-commands.sh and
# plugins/cli/libexec/registry/registry-run.sh).
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v jq >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: jq or chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-module-commands.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
H="$WORK/home"
MODULES="$H/.local/share/dotfiles/modules"
SRC="$WORK/src/hello-1.0.0"
mkdir -p "$H/.local/bin" "$WORK/tools" "$SRC/dot_local/bin" "$SRC/dot_local/share/hello" "$SRC/dot_config/hello"

# minisign: a signature is the key and the digest of what it signs.
cat >"$WORK/tools/minisign" <<'EOF'
#!/bin/sh
while [ $# -gt 0 ]; do
  case "$1" in -m) m="$2"; shift ;; -x) x="$2"; shift ;; -p) p="$2"; shift ;; esac
  shift
done
[ "$(cat "$x")" = "$(cat "$p") $(cksum <"$m")" ]
EOF
chmod +x "${WORK:?}/tools/minisign"
echo "their key" >"$WORK/key"

# The plugin: a program, a file it reads and a setting.
cat >"$SRC/dot_local/bin/executable_dot-hello" <<'EOF'
#!/bin/sh
echo "$(cat "$HOME/.local/share/hello/greeting") $*"
exit 7
EOF
echo Hello >"$SRC/dot_local/share/hello/greeting"
echo 'loud = false' >"$SRC/dot_config/hello/config.toml"
tar -czf "$WORK/hello.tar.gz" -C "$WORK/src" hello-1.0.0
digest="$(sha256sum "$WORK/hello.tar.gz" 2>/dev/null || shasum -a 256 "$WORK/hello.tar.gz")"
jq -n --arg url "file://$WORK/hello.tar.gz" --arg sha "${digest%% *}" \
  '{version: 1, updated: "2026-01-01T00:00:00Z", modules: [
    {name: "hello", version: "1.0.0", description: "Says hello", archive_url: $url, sha256: $sha}]}' \
  >"$WORK/index.json"
echo "their key $(cksum <"$WORK/index.json")" >"$WORK/index.json.minisig"

EXTRA=""
dot() {
  RC=0
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$WORK/tools:$PATH" NO_COLOR=1 TERM=dumb \
    TMPDIR="$WORK" DOTFILES_REGISTRY_URL="file://$WORK/index.json" DOTFILES_REGISTRY_PUBKEY="$WORK/key" \
    ${EXTRA:+"$EXTRA"} bash "$REPO_ROOT/bin/dot" "$@" 2>&1 </dev/null)" || RC=$?
}

test_start "a_plugin_of_someone_elses_becomes_a_word"
dot hello
assert_equals "127" "$RC" "dot does not know the word before"
printf '#!/bin/sh\necho stray\n' >"$H/.local/bin/dot-hello"
chmod +x "${H:?}/.local/bin/dot-hello"
dot hello
assert_equals "127" "$RC" "nor a program of that name with no module installed"
assert_equals "0" "$(grep -cx stray <<<"$OUT")" "which does not run"
rm "${H:?}/.local/bin/dot-hello"
dot cli install hello --yes
assert_equals "0" "$RC" "it installs: $OUT"
assert_contains "dot hello" "$OUT" "and says which word is new"
dot hello big world
assert_equals "Hello big world" "$OUT" "dot hello runs it with the words after it, and says nothing itself"
assert_equals "7" "$RC" "its exit status is dot's"
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'dot-registry.*')" "the check leaves nothing behind"

test_start "a_module_whose_program_is_gone_brings_no_word"
mv "$H/.local/bin/dot-hello" "$WORK/program"
dot hello
assert_equals "127" "$RC" "the word is unknown again"
mv "$WORK/program" "$H/.local/bin/dot-hello"

test_start "your_settings_are_yours"
echo 'loud = true' >"$H/.config/hello/config.toml"
dot hello
assert_equals "7" "$RC" "an edited file in ~/.config does not stop it"

# refused WHY EXPECTED: dot hello does not run, and says EXPECTED.
refused() {
  dot hello
  assert_equals "1" "$RC" "$1: it does not run"
  assert_not_contains "Hello" "$OUT" "$1: not even a part"
  assert_contains "$2" "$OUT" "$1: and dot says why"
}
swap() { cp "$1" "$WORK/saved" && printf '%s\n' "$2" >>"$1"; }
back() { cat "$WORK/saved" >"$1"; }

test_start "nothing_that_changed_since_runs"
for file in .local/bin/dot-hello .local/share/hello/greeting; do
  swap "$H/$file" '# changed'
  refused "$file" "$H/$file"
  back "$H/$file"
done
swap "$MODULES/hello/proof/module.tar.gz" x
refused "the kept archive" "not the one the signed index names"
back "$MODULES/hello/proof/module.tar.gz"
swap "$MODULES/hello/proof/index.json" ' '
refused "the kept index" "signature verification FAILED"
back "$MODULES/hello/proof/index.json"
mv "$MODULES/hello/proof/index.json.minisig" "$WORK/sig"
refused "no signature" "signature missing"
mv "$WORK/sig" "$MODULES/hello/proof/index.json.minisig"
echo "another key" >"$WORK/key"
refused "a key that was replaced" "signature verification FAILED"
echo "their key" >"$WORK/key"
dot hello
assert_equals "7" "$RC" "put back, it runs again"

test_start "a_record_alone_is_not_enough"
printf '#!/bin/sh\necho planted\n' >"$H/.local/bin/dot-planted"
chmod +x "${H:?}/.local/bin/dot-planted"
cp "$MODULES/hello/installed.json" "$WORK/record"
jq --arg f "$H/.local/bin/dot-planted" '.files += [$f]' "$WORK/record" >"$MODULES/hello/installed.json"
dot planted
assert_equals "1" "$RC" "a program only the record names does not run"
assert_equals "0" "$(grep -cx planted <<<"$OUT")" "at all"
cp "$WORK/record" "$MODULES/hello/installed.json"
dot planted
assert_equals "127" "$RC" "one that no module names is an unknown word"

test_start "a_module_from_before_is_asked_to_be_installed_again"
rm -r "${MODULES:?}/hello/proof"
refused "no proof" "run 'dot cli install hello --yes'"

test_start "an_unsigned_index_stays_for_development"
rm "$WORK/index.json.minisig"
rm -rf "${H:?}/.cache"
EXTRA=DOTFILES_REGISTRY_UNSIGNED=1
dot cli install hello --yes
assert_equals "0" "$RC" "it installs when you say so: $OUT"
dot hello
assert_equals "7" "$RC" "and runs when you say so"
assert_contains "NOT verified" "$OUT" "with a warning"
EXTRA=""
refused "without saying so" "signature missing"

test_start "a_word_dot_has_is_never_a_modules"
cp "$H/.local/bin/dot-hello" "$H/.local/bin/dot-version"
dot version
assert_not_contains "Hello" "$OUT" "dot version stays dot's"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
