#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2034 # SANDBOX_ENV is cli_sandbox.sh's
# `dot cli update` and `dot cli remove`: a preview changes nothing, an update
# that fails at any step leaves the old version whole, and a removal deletes
# only what the module installed. The index is a local file:// one, unsigned
# on purpose; curl and chezmoi are stubs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

INDEX="$WORK/index.json"
MODULES="$SANDBOX_HOME/.local/share/dotfiles/modules"
SANDBOX_ENV=(DOTFILES_REGISTRY_URL="file://$INDEX" DOTFILES_REGISTRY_UNSIGNED=1)

sandbox_stub curl <<'EOF'
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift ;;
    file://*) url="${1#file://}" ;;
  esac
  shift
done
[ -f "$url" ] && cp "$url" "$out"
EOF
# chezmoi for plain files: dot_ and executable_ names, copied into place. With
# $WORK/break it stops after the first file, as a full disk would.
sandbox_stub chezmoi <<'EOF'
while [ $# -gt 0 ]; do
  case "$1" in
    --source) src="$2"; shift ;;
    --destination) dst="$2"; shift ;;
  esac
  shift
done
cd "$src" && find . -type f | sort | while read -r file; do
  to="$dst/$(printf '%s' "${file#./}" | sed 's/executable_//g; s/dot_/./g')"
  mkdir -p "${to%/*}" && cp "$file" "$to" || exit 1
  [ ! -e "$WORK/break" ] || exit 1
done
EOF

digest() { { sha256sum "$1" 2>/dev/null || shasum -a 256 "$1"; } | awk '{ print $1 }'; }

# module NAME FILE=TEXT...: a new tree for NAME.
module() {
  local name="$1" pair
  shift
  rm -rf "${WORK:?}/tree/$name"
  for pair in "$@"; do
    mkdir -p "$WORK/tree/$name/$(dirname "${pair%%=*}")"
    printf '%s\n' "${pair#*=}" >"$WORK/tree/$name/${pair%%=*}"
  done
}
# publish NAME=VERSION...: an index of these, from their trees. The cached
# index goes, as it does after six hours.
publish() {
  local pair name version archive
  rm -rf "${SANDBOX_HOME:?}/.cache"
  for pair in "$@"; do
    name="${pair%%=*}" version="${pair#*=}"
    archive="$WORK/$name-$version.tar.gz"
    tar -czf "$archive" -C "$WORK/tree" "$name"
    jq -n --arg n "$name" --arg v "$version" --arg u "file://$archive" --arg s "$(digest "$archive")" \
      '{name: $n, version: $v, description: "fixture", archive_url: $u, sha256: $s}'
  done | jq -s '{version: 1, modules: .}' >"$INDEX"
}
# state: every file below HOME but the cache, with its content.
state() { (cd "$SANDBOX_HOME" && find . -path ./.cache -prune -o -path ./.local/state -prune -o -type f -print | sort | xargs cksum); }
installed() { jq -r .version "$MODULES/$1/installed.json"; }

test_start "update_goes_to_the_new_version"
module tool dot_local/bin/executable_dot-tool=one dot_config/tool.conf=one dot_local/share/tool/old=one
publish tool=1.0.0
sandbox_dot cli install tool --yes
assert_equals "0" "$RC" "1.0.0 is installed"
sandbox_dot cli update --yes
assert_contains "v1.0.0 is the newest" "$OUT" "nothing newer"
module tool dot_local/bin/executable_dot-tool=two dot_config/tool.conf=two dot_local/share/tool/new=two
publish tool=1.1.0
before="$(state)"
sandbox_dot cli update tool
assert_equals "0" "$RC" "a preview is exit 0"
assert_contains "Preview only" "$OUT" "it says so"
assert_contains "share/tool/old" "$OUT" "it names the file that goes"
assert_equals "$before" "$(state)" "and changes nothing"

# Every way to fail leaves HOME, the record and the proof byte for byte.
# fails MESSAGE TEXT
fails() {
  sandbox_dot cli update tool --yes
  assert_equals "1" "$RC" "$1: exit 1"
  assert_contains "$2" "$OUT$ERR" "$1: says so"
  assert_equals "$before" "$(state)" "$1: the old version is whole"
}
test_start "an_update_that_fails_keeps_the_old_version"
touch "$WORK/break"
fails "chezmoi stops half-way" "is back as it was"
rm -f "${WORK:?}/break"
sandbox_stub mv <<'EOF'
case "$1" in */.tool.new) exit 1 ;; esac
exec "$WORK/base/mv" "$@"
EOF
fails "the last step, the new record, fails" "is back as it was"
sandbox_unstub mv
cp "$INDEX" "$WORK/good"
jq '.modules[0].sha256 = ("0" * 64)' "$WORK/good" >"$INDEX"
rm -rf "${SANDBOX_HOME:?}/.cache"
fails "another archive" "SHA-256 mismatch"
jq '.modules = []' "$WORK/good" >"$INDEX"
rm -rf "${SANDBOX_HOME:?}/.cache"
fails "a module the index dropped" "module not found"
cp "$WORK/good" "$INDEX"
rm -rf "${SANDBOX_HOME:?}/.cache"
mkdir -p "$SANDBOX_HOME/.local/share/tool"
echo mine >"$SANDBOX_HOME/.local/share/tool/new"
before="$(state)"
fails "a file of yours in the way" "a file you already have"
rm -f "${SANDBOX_HOME:?}/.local/share/tool/new"
echo changed >"$SANDBOX_HOME/.local/bin/dot-tool"
before="$(state)"
fails "a program that changed" "changed or missing"
echo one >"$SANDBOX_HOME/.local/bin/dot-tool"
printf x >>"$MODULES/tool/proof/module.tar.gz"
before="$(state)"
fails "a proof that does not hold" "not the one the signed index names"

test_start "update_applies"
module tool dot_local/bin/executable_dot-tool=one dot_config/tool.conf=one dot_local/share/tool/old=one
publish tool=1.0.0
sandbox_dot cli install tool --yes
echo mine >"$SANDBOX_HOME/.config/tool.conf"
module tool dot_local/bin/executable_dot-tool=two dot_config/tool.conf=two dot_local/share/tool/new=two
publish tool=1.1.0
sandbox_dot cli update --yes
assert_equals "0" "$RC" "every module is updated"
assert_contains "from v1.0.0 to v1.1.0" "$OUT" "it says what it did"
assert_equals "two two mine 1.1.0" \
  "$(cat "$SANDBOX_HOME/.local/bin/dot-tool") $(cat "$SANDBOX_HOME/.local/share/tool/new") $(cat "$SANDBOX_HOME/.config/tool.conf") $(installed tool)" \
  "new files, the edited configuration kept, the new record"
assert_file_not_exists "$SANDBOX_HOME/.local/share/tool/old" "the dropped file is gone"
assert_equals "tool" "$(ls -A "$MODULES")" "no working folder is left"
publish tool=1.0.0
sandbox_dot cli update tool --yes
assert_contains "is newer than the registry's v1.0.0" "$OUT" "never back to an older version"
assert_equals "1.1.0" "$(installed tool)" "still 1.1.0"

test_start "remove"
module other dot_local/share/tool/new=two dot_local/share/other=two
publish tool=1.1.0 other=1.0.0
sandbox_dot cli install other --yes
before="$(state)"
sandbox_dot cli remove tool
assert_equals "0" "$RC" "a preview is exit 0"
assert_contains "Preview only" "$OUT" "it says so"
assert_equals "$before" "$(state)" "and changes nothing"
sandbox_dot cli remove tool --yes --dry-run
assert_equals "$before" "$(state)" "--dry-run after --yes is a preview"
sandbox_dot cli remove tool --yes
assert_equals "0" "$RC" "removed"
assert_file_not_exists "$SANDBOX_HOME/.local/bin/dot-tool" "the program is gone"
assert_equals "mine" "$(cat "$SANDBOX_HOME/.config/tool.conf")" "an edited file stays"
assert_contains "not what the module installed" "$OUT" "and is named"
assert_equals "two" "$(cat "$SANDBOX_HOME/.local/share/tool/new")" "a file another module has stays"
assert_equals "other" "$(ls -A "$MODULES")" "the record is gone, the other's is not"

test_start "remove_only_what_dot_installed"
mkdir -p "$MODULES/stranger"
before="$(state)"
for name in tool stranger; do
  sandbox_dot cli remove "$name" --yes
  assert_equals "1" "$RC" "$name: exit 1"
  assert_contains "not installed by dot" "$ERR" "$name: says so"
done
mkdir -p "$MODULES/bad/1.0.0/dot_."
echo x >"$MODULES/bad/1.0.0/dot_./victim"
echo '{"name":"bad","version":"1.0.0"}' >"$MODULES/bad/installed.json"
echo x >"$WORK/victim"
sandbox_dot cli remove bad --yes
assert_equals "1" "$RC" "a path out of HOME is refused"
assert_equals "x" "$(cat "$WORK/victim")" "and nothing there is deleted"
echo '{"name":"bad","version":"../other"}' >"$MODULES/bad/installed.json"
sandbox_dot cli remove bad --yes
assert_contains "damaged" "$ERR" "a version that is a path is refused"

test_start "refusals"
sandbox_dot cli remove --yes
assert_equals "64" "$RC" "remove needs a name"
sandbox_dot cli remove ../x --yes
assert_equals "64" "$RC" "a name that is a path"
sandbox_dot cli update other extra
assert_equals "64" "$RC" "one module at a time"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
