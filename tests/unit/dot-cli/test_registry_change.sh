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
# $WORK/break it stops after the first file, as a full disk would; with
# $WORK/readonly nothing it writes can be written to again.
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
  [ ! -e "$WORK/readonly" ] || chmod a-w "$to"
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

test_start "nothing_to_update"
sandbox_dot cli update --yes
assert_equals "0" "$RC" "exit 0"
assert_contains "no modules installed" "$OUT" "it says why"

# Each stand-in fails at one step of an install.
test_start "an_install_that_fails_does_not_say_installed"
module gadget dot_local/bin/executable_dot-gadget=one
publish gadget=1.0.0
# install_fails MESSAGE
install_fails() {
  sandbox_dot cli install gadget --yes
  assert_equals "1" "$RC" "$1: exit 1"
  assert_not_contains "Installed" "$OUT" "$1: and it does not say otherwise"
}
sandbox_stub tar <<'EOF'
"$WORK/base/tar" "$@" || exit
case "$1" in -x*) echo "No space left on device" >&2; exit 2 ;; esac
EOF
install_fails "an archive unpacked in part"
sandbox_unstub tar
sandbox_stub jq <<'EOF'
case "$1" in -s) exit 5 ;; esac
exec "$WORK/base/jq" "$@"
EOF
install_fails "a record that cannot be written"
sandbox_unstub jq
sandbox_stub cp <<'EOF'
case "$*" in */proof/module.tar.gz) exit 1 ;; esac
exec "$WORK/base/cp" "$@"
EOF
install_fails "a proof that cannot be kept"
sandbox_unstub cp
rm -rf "${SANDBOX_HOME:?}/.local" "${SANDBOX_HOME:?}/.cache"

test_start "update_goes_to_the_new_version"
module gadget dot_local/bin/executable_dot-gadget=one dot_config/gadget.conf=one dot_local/share/gadget/old=one
publish gadget=1.0.0
sandbox_dot cli install gadget --yes
assert_equals "0" "$RC" "1.0.0 is installed"
sandbox_dot cli update --yes
assert_contains "v1.0.0 is the newest" "$OUT" "nothing newer"
assert_not_contains "no modules installed" "$OUT" "but a module there is"
module gadget dot_local/bin/executable_dot-gadget=two dot_config/gadget.conf=two dot_local/share/gadget/new=two
publish gadget=1.1.0
before="$(state)"
sandbox_dot cli update gadget
assert_equals "0" "$RC" "a preview is exit 0"
assert_contains "Preview only" "$OUT" "it says so"
assert_contains "share/gadget/old" "$OUT" "it names the file that goes"
assert_equals "$before" "$(state)" "and changes nothing"

# Every way to fail leaves HOME, the record and the proof byte for byte.
# fails MESSAGE TEXT
fails() {
  sandbox_dot cli update gadget --yes
  assert_equals "1" "$RC" "$1: exit 1"
  assert_contains "$2" "$OUT$ERR" "$1: says so"
  assert_equals "$before" "$(state)" "$1: the old version is whole"
}
test_start "an_update_that_fails_keeps_the_old_version"
touch "$WORK/break"
fails "chezmoi stops half-way" "is back as it was"
rm -f "${WORK:?}/break"
touch "$WORK/break" "$WORK/readonly"
fails "a new file that cannot be written to is in the way" "is back as it was"
rm -f "${WORK:?}/break" "${WORK:?}/readonly"
sandbox_stub cp <<'EOF'
case "$*" in */saved/*) echo "No space left on device" >&2; exit 1 ;; esac
exec "$WORK/base/cp" "$@"
EOF
fails "a file that cannot be saved first" "No space left on device"
sandbox_unstub cp
cp "$STUBS/chezmoi" "$WORK/chezmoi"
sandbox_stub chezmoi <<'EOF'
kill -TERM "$PPID" # the update, as a session that ends does
EOF
sandbox_dot cli update gadget --yes
assert_not_equals "0" "$RC" "an update that is stopped is no success"
assert_contains "is back as it was" "$OUT$ERR" "it is undone"
assert_equals "$before" "$(state)" "all of it"
cp "$WORK/chezmoi" "$STUBS/chezmoi"
sandbox_stub mv <<'EOF'
case "$1" in */.gadget.new) exit 1 ;; esac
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
mkdir -p "$SANDBOX_HOME/.local/share/gadget"
echo mine >"$SANDBOX_HOME/.local/share/gadget/new"
before="$(state)"
fails "a file of yours in the way" "a file you already have"
rm -f "${SANDBOX_HOME:?}/.local/share/gadget/new"
echo changed >"$SANDBOX_HOME/.local/bin/dot-gadget"
before="$(state)"
fails "a program that changed" "changed or missing"
assert_contains "puts the module's files back" "$OUT$ERR" "and how to mend it"
echo one >"$SANDBOX_HOME/.local/bin/dot-gadget"
printf x >>"$MODULES/gadget/proof/module.tar.gz"
before="$(state)"
fails "a proof that does not hold" "not the one the signed index names"

test_start "update_applies"
module gadget dot_local/bin/executable_dot-gadget=one dot_config/gadget.conf=one dot_local/share/gadget/old=one
publish gadget=1.0.0
sandbox_dot cli install gadget --yes
echo mine >"$SANDBOX_HOME/.config/gadget.conf"
module gadget dot_local/bin/executable_dot-gadget=two dot_config/gadget.conf=two dot_local/share/gadget/new=two
publish gadget=1.1.0
sandbox_dot cli update --yes
assert_equals "0" "$RC" "every module is updated"
assert_contains "from v1.0.0 to v1.1.0" "$OUT" "it says what it did"
assert_not_contains "could not delete" "$OUT$ERR" "and of nothing left over"
assert_equals "two two mine 1.1.0" \
  "$(cat "$SANDBOX_HOME/.local/bin/dot-gadget") $(cat "$SANDBOX_HOME/.local/share/gadget/new") $(cat "$SANDBOX_HOME/.config/gadget.conf") $(installed gadget)" \
  "new files, the edited configuration kept, the new record"
assert_file_not_exists "$SANDBOX_HOME/.local/share/gadget/old" "the dropped file is gone"
assert_equals "gadget" "$(ls -A "$MODULES")" "no working folder is left"
publish gadget=1.0.0
sandbox_dot cli update gadget --yes
assert_contains "is newer than the registry's v1.0.0" "$OUT" "never back to an older version"
assert_equals "1.1.0" "$(installed gadget)" "still 1.1.0"
publish gadget=1.1.0-rc1
sandbox_dot cli update gadget --yes
assert_equals "1.1.0" "$(installed gadget)" "nor to the release candidate before it"

# A disk that fills, or a file that cannot be written, at any one step: the
# Nth call of one command fails. Until no call is left to fail, HOME is
# either the old version, whole, with exit 1, or the new one with exit 0.
test_start "an_update_that_fails_at_any_step_is_undone"
module gadget dot_local/bin/executable_dot-gadget=three dot_config/gadget.conf=three dot_local/share/gadget/newer=three
publish gadget=1.2.0
before="$(state)"
undone=0 wrong=""
cp -R "$SANDBOX_HOME" "$WORK/home.before"
for command in cp rm mv mkdir; do
  for ((nth = 1; nth <= 60; nth++)); do
    echo "$nth" >"$WORK/left"
    sandbox_stub "$command" <<EOF
read -r left <"\$WORK/left"
if [ "\$left" -gt 0 ]; then
  echo \$((left - 1)) >"\$WORK/left"
  [ "\$left" != 1 ] || { echo "No space left on device" >&2; exit 1; }
fi
exec "\$WORK/base/$command" "\$@"
EOF
    sandbox_dot cli update gadget --yes
    left="$(cat "$WORK/left")"
    if [[ "$RC" == 0 ]]; then
      [[ "$(installed gadget) $(cat "$SANDBOX_HOME/.local/bin/dot-gadget") $(ls "$SANDBOX_HOME/.local/share/gadget") $(ls "$MODULES/gadget/proof" | paste -sd' ' -)" == "1.2.0 three newer index.json module.tar.gz url" ]] ||
        wrong+="$command $nth: exit 0 without the new version or its proof"$'\n'
    else
      undone=$((undone + 1))
      # 75: the lock of a run that has ended could not be cleared, so none began
      [[ ("$RC" == 1 || "$RC" == 75) && "$(state)" == "$before" && "$OUT" != *"✓ Updated"* ]] ||
        wrong+="$command $nth: exit $RC, and the old version is not whole"$'\n'
    fi
    # As it was, the cached index too, so that the Nth call stays the same one.
    rm -rf "${SANDBOX_HOME:?}"
    cp -R "$WORK/home.before" "$SANDBOX_HOME"
    [[ "$left" == 0 ]] || break
  done
  sandbox_unstub "$command"
done
assert_equals "" "$wrong" "old or new, never between"
assert_true "[[ $undone -ge 15 ]]" "$undone steps were made to fail"
cp "$STUBS/chezmoi" "$WORK/chezmoi"
sandbox_stub chezmoi </dev/null
fails "chezmoi says it is done and wrote nothing" "is back as it was"
cp "$WORK/chezmoi" "$STUBS/chezmoi"
sandbox_dot cli update gadget
assert_contains "Kept as you edited it" "$(grep -F "$SANDBOX_HOME/.config/gadget.conf" <<<"$OUT")" "a preview names the file that is kept"

test_start "remove"
module other dot_local/share/gadget/new=two dot_local/share/other=two
publish gadget=1.1.0 other=1.0.0
sandbox_dot cli install other --yes
before="$(state)"
sandbox_dot cli remove gadget
assert_equals "0" "$RC" "a preview is exit 0"
assert_contains "Preview only" "$OUT" "it says so"
assert_equals "$before" "$(state)" "and changes nothing"
sandbox_dot cli remove gadget --yes --dry-run
assert_equals "$before" "$(state)" "--dry-run after --yes is a preview"
sandbox_stub rm <<'EOF'
case "$*" in *dot-gadget*) exit 1 ;; esac
exec "$WORK/base/rm" "$@"
EOF
sandbox_dot cli remove gadget --yes
sandbox_unstub rm
assert_equals "1" "$RC" "a file that cannot be deleted is a failure"
assert_contains "could not remove ~/.local/bin/dot-gadget" "$ERR" "which names it"
assert_equals "$before" "$(state)" "and stops there"
cp -R "$MODULES/gadget" "$MODULES/.gadget.old" # an update could not delete it
sandbox_dot cli remove gadget --yes
assert_equals "0" "$RC" "removed"
assert_contains "Removed" "$OUT" "and it says so"
assert_file_not_exists "$SANDBOX_HOME/.local/bin/dot-gadget" "the program is gone"
assert_equals "mine" "$(cat "$SANDBOX_HOME/.config/gadget.conf")" "an edited file stays"
assert_contains "not what the module installed" "$OUT" "and is named"
assert_equals "two" "$(cat "$SANDBOX_HOME/.local/share/gadget/new")" "a file another module has stays"
assert_equals "other" "$(ls -A "$MODULES")" "the record is gone, a left-over copy too, the other's is not"

# What another module has is asked of its record. One that cannot be read, or
# one an update was killed over, is no "no".
test_start "remove_keeps_what_another_module_may_have"
module gadget dot_local/bin/executable_dot-gadget=two dot_config/gadget.conf=two dot_local/share/gadget/new=two
publish gadget=1.1.0 other=1.0.0
shared() { # shared WHAT: install gadget and other, let WHAT happen to other, remove gadget
  rm -rf "${MODULES:?}" "${SANDBOX_HOME:?}/.local/share/gadget" "${SANDBOX_HOME:?}/.config/gadget.conf"
  sandbox_dot cli install gadget --yes
  sandbox_dot cli install other --yes
  "$1"
  sandbox_dot cli remove gadget --yes
  assert_equals "0" "$RC" "$1: removed"
  assert_equals "two" "$(cat "$SANDBOX_HOME/.local/share/gadget/new" 2>&1)" "$1: the file they share stays"
  assert_contains "another module has it too" "$OUT" "$1: and it says why"
}
a_damaged_record() { echo '{"name":' >"$MODULES/other/installed.json"; }
an_empty_record() { : >"$MODULES/other/installed.json"; }
a_record_without_files() { echo '{"name":"other","version":"1.0.0"}' >"$MODULES/other/installed.json"; }
an_update_killed_half_way() { mv "$MODULES/other" "$MODULES/.other.old"; }
for what in a_damaged_record an_empty_record a_record_without_files an_update_killed_half_way; do shared "$what"; done

test_start "a_link_you_put_in_place_of_a_file_is_yours"
rm -rf "${MODULES:?}" "${SANDBOX_HOME:?}/.local/share/gadget"
sandbox_dot cli install gadget --yes
mkdir -p "$SANDBOX_HOME/mine"
mv "$SANDBOX_HOME/.config/gadget.conf" "$SANDBOX_HOME/mine/gadget.conf"
ln -s ../mine/gadget.conf "$SANDBOX_HOME/.config/gadget.conf"
module gadget dot_local/bin/executable_dot-gadget=four dot_config/gadget.conf=four dot_local/share/gadget/new=two
publish gadget=1.3.0 other=1.0.0
sandbox_dot cli update gadget --yes
assert_equals "0|../mine/gadget.conf|two" "$RC|$(readlink "$SANDBOX_HOME/.config/gadget.conf")|$(cat "$SANDBOX_HOME/mine/gadget.conf")" "an update leaves it, though its content is the module's"
sandbox_dot cli remove gadget --yes
assert_equals "../mine/gadget.conf" "$(readlink "$SANDBOX_HOME/.config/gadget.conf")" "and so does a removal"
rm -rf "${SANDBOX_HOME:?}/.config/gadget.conf" "${SANDBOX_HOME:?}/.local/share/gadget"

test_start "remove_only_what_dot_installed"
mkdir -p "$MODULES/stranger"
before="$(state)"
for name in gadget stranger; do
  sandbox_dot cli remove "$name" --yes
  assert_equals "1" "$RC" "$name: exit 1"
  assert_contains "not installed by dot" "$ERR" "$name: says so"
  assert_equals "1" "$(grep -c . <<<"$ERR")" "$name: and nothing more"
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
assert_equals "1" "$RC" "a version that is a path is refused"
assert_contains "damaged" "$ERR" "as a damaged record"
assert_not_contains "Remove" "$OUT" "before any plan is made"

test_start "refusals"
sandbox_dot cli remove --yes
assert_equals "64" "$RC" "remove needs a name"
assert_contains "dot cli remove <name>" "$ERR" "and shows how"
sandbox_dot cli remove ../x --yes
assert_equals "64" "$RC" "a name that is a path"
sandbox_dot cli update other extra
assert_equals "64" "$RC" "one module at a time"
assert_contains "dot cli update [<name>]" "$ERR" "with its own usage"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
