#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# Every step of the upgrade drill (tools/ci/drill-upgrade.sh) can fail. The
# drill changes $HOME, so for real it runs only in CI. Here an installer, dot,
# mise and the job schedulers are stand-ins: with all of them right it passes,
# both ways, and with a single one wrong it stops at that step.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
DRILL="$REPO_ROOT/tools/ci/drill-upgrade.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/drill-upgrade.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
FAKE="$WORK/checkout" WEB="$WORK/web" STUBS="$WORK/stubs"
mkdir -p "$FAKE/tools/ci" "$FAKE/lib/dot" "$FAKE/plugins/doctor/libexec/diagnose" "$FAKE/defaults" "$FAKE/.github/actions/mise-toolchain" "$WEB" "$STUBS"
trace_copy "$DRILL" "$FAKE/tools/ci/"
trace_copy "$REPO_ROOT/tools/ci/upgrade-state.py" "$FAKE/tools/ci/"
trace_copy "$REPO_ROOT/tools/ci/release-stand-in.py" "$FAKE/tools/ci/"
trace_copy "$REPO_ROOT/lib/dot/provision-state.sh" "$FAKE/lib/dot/"
trace_copy "$REPO_ROOT/plugins/doctor/libexec/diagnose/jobs.sh" "$FAKE/plugins/doctor/libexec/diagnose/"
printf 'previous_dotfiles_version = "1.0.0"\n' >"$FAKE/defaults/.chezmoidata.toml"
git -C "$FAKE" init -q
git -C "$FAKE" add -A
git -C "$FAKE" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm test
digest() { { sha256sum "$1" 2>/dev/null || shasum -a 256 "$1"; } | cut -d' ' -f1; }

# The installed dot. ~/.wrong names the step it gets wrong.
cat >"$WORK/dot" <<'EOF'
#!/usr/bin/env bash
set -eu
fake="$HOME/.fake" wrong="$(cat "$HOME/.wrong")" backup="$HOME/.local/share/dotfiles/backups/backup_1"
trees="$HOME/.local/share/mise/installs/dotfiles"
# updated VERSION: what the apply of a new release does.
updated() {
  [[ "$DOTFILES_INSECURE" == 1 ]]
  mkdir -p "$backup"
  printf 'file\t%s\t-\t.config/app\nabsent\t-\t-\t.config/made\n' 644 >"$backup/.backup_manifest"
  cp "$HOME/.config/app" "$backup/app"
  echo new >"$HOME/.config/app"
  echo made >"$HOME/.config/made"
  [[ "$wrong" == update ]] || echo "$1" >"$fake/version"
}
case "$*" in
  --version)
    [[ "$wrong" != install_gone ]] || { echo "dot: its files are gone" >&2 && exit 1; }
    echo "dot $(cat "$fake/version")"
    # As 0.2.580 does on a machine without its locale.
    [[ "$wrong:$(cat "$fake/version")" != *:1.0.0 && "$wrong" != new_shells ]] || echo "bash: warning: setlocale" >&2
    ;;
  "system schedule set weekly")
    [[ "$wrong" != schedule ]] || exit 1 # a Mac's bash 3.2 goes on after a false [[ ]]
    : >"$fake/job"
    : >"$HOME/Library/LaunchAgents/com.sebastienrousseau.dot-maintenance.plist"
    echo "<key>KeepAlive</key>" >"$HOME/Library/LaunchAgents/com.sebastienrousseau.ollama.plist"
    ;;
  "doctor --json")
    [[ "$wrong:$(cat "$fake/version")" != doctor:2.0.0 ]] && status=pass || status=warn
    [[ "$wrong" != hidden || -s "$HOME/.profile_read" ]] || hidden='{"check":"login bash","status":"warn","message":"~/.bash_profile hides ~/.profile, so a new bash may not find dot; add this line to it: . ~/.profile"},'
    printf '{"results":['"${hidden:-}"'{"check":"fish","status":"warn","message":"optional"},{"check":"jobs","status":"%s","message":"m"}]}' "$status"
    [[ "$wrong:$(cat "$fake/version")" != doctor_status:2.0.0 ]]
    ;;
  "config update")
    # Its chezmoi does not start in a folder that mise does not trust.
    [[ "$PWD" == "$(cd "$HOME" && pwd -P)" ]] || { echo "mise ERROR not trusted" >&2 && exit 1; }
    tag="$(git ls-remote --tags --refs https://github.com/sebastienrousseau/dotfiles.git)"
    updated "${tag##*/v}"
    ;;
  "system update")
    tag="$(python3 -c 'import json, os, urllib.request
base = json.loads(os.environ["MISE_URL_REPLACEMENTS"])["https://api.github.com/repos/sebastienrousseau/dotfiles/releases"]
print(json.load(urllib.request.urlopen(base + "/latest"))["tag_name"])')"
    mkdir -p "$trees/${tag#v}"
    updated "${tag#v}"
    [[ "$wrong" != update_tools ]] || { echo "Mise tools  log tail:" && exit 1; }
    [[ "$wrong" != update_dotfiles ]] || { echo "Dotfiles    log tail:" && exit 1; }
    ;;
  "config apply") [[ "$wrong" != second_apply ]] || echo again >"$HOME/.config/app" ;;
  "doctor rollback --force")
    : >"$backup/.undone"
    [[ "$wrong" == rollback ]] || { cp "$backup/app" "$HOME/.config/app" && rm "$HOME/.config/made"; }
    ;;
  *) echo "fake dot: $*" >&2 && exit 9 ;;
esac
EOF
# The setup: dot, the chezmoi and the shell files that an apply would write.
cat >"$WORK/install.sh" <<'EOF'
set -eu
[ "$*" = --provision ]
mkdir -p "$HOME/.local/bin" "$HOME/.config" "$HOME/.fake"
cp "$DRILL_TEST/dot" "$HOME/.local/bin/dot"
cp "$DRILL_TEST/mise" "$HOME/.local/bin/mise"
printf '#!/bin/sh\nprintf "%%s\\n" "$HOME/.config/app" "$HOME/.config/made"\n' >"$HOME/.local/bin/chezmoi"
chmod 755 "${HOME:?}/.local/bin/"*
echo 1.0.0 >"$HOME/.fake/version"
echo old >"$HOME/.config/app"
chmod 644 "$HOME/.config/app"
echo 'export PATH="$HOME/.local/bin:$PATH"' >"$HOME/.zprofile"
# As 0.2.580 on GitHub's Ubuntu: bash finds dot only once a newer one is there.
echo '[ "$(cat "$HOME/.fake/version")" = 1.0.0 ] || export PATH="$HOME/.local/bin:$PATH"' >"$HOME/.bash_profile"
echo 'setopt noclobber # as in our own zsh' >>"$HOME/.zprofile"
case "$(cat "$HOME/.wrong")" in hidden*)
  mv "$HOME/.bash_profile" "$HOME/.profile"
  echo 'echo read >|"$HOME/.profile_read"' >>"$HOME/.profile"
  echo ': an installer made this' >"$HOME/.bash_profile"
  ;;
esac
[ "$(cat "$HOME/.wrong")" != install ] || echo 0.9.0 >"$HOME/.fake/version"
EOF
cat >"$WORK/mise" <<'EOF'
#!/bin/sh
trees="$HOME/.local/share/mise/installs/dotfiles"
case "$*" in
  "use -g --pin "*@1.0.0) mkdir -p "$trees" && tar -xzf "$DRILL_TEST/web/dot-1.0.0.tar.gz" -C "$trees" && mv "$trees/dot-1.0.0" "$trees/1.0.0" ;;
  "where "*) echo "$trees/1.0.0" ;;
  prune) [ "$(cat "$HOME/.wrong")" = prune ] || rm -rf "${trees:?}/1.0.0" ;;
esac
EOF
# In place of the network and of the system's own programs.
printf '#!/usr/bin/env bash\nfor url in "$@"; do :; done\nwhile [[ "$1" != -o ]]; do shift; done\ncp "$DRILL_TEST/web/${url##*/}" "$2"\n' >"$STUBS/curl"
printf '#!/bin/sh\n[ "$1" != -s ] || { echo "${FAKE_OS:-Linux}"; exit; }\nexec /usr/bin/uname "$@"\n' >"$STUBS/uname"
cat >"$STUBS/systemctl" <<'EOF'
#!/bin/sh
case "$*" in
  *is-enabled*dot-maintenance*) [ -e "$HOME/.fake/job" ] && [ "$(cat "$HOME/.wrong")" != jobs_gone ] ;;
  *is-enabled*) exit 1 ;;
  *show*) [ "$(cat "$HOME/.wrong")" = jobs ] && echo ExecMainStatus=203 || echo ExecMainStatus=0 ;;
esac
EOF
cat >"$STUBS/launchctl" <<'EOF'
#!/bin/sh
runs="$HOME/.fake/runs-${2##*.}"
[ "$1" != kickstart ] || { for t in "$@"; do :; done; n="$HOME/.fake/runs-${t##*.}"; echo $(($(cat "$n" 2>/dev/null || echo 1) + 1)) >"$n"; }
[ "$1" != print ] || printf '\tstate = %s\n\truns = %s\n\tlast exit code = %s\n' \
  "$(case "$2" in (*ollama) echo running ;; (*) echo "not running" ;; esac)" "$(cat "$runs" 2>/dev/null || echo 1)" \
  "$([ "$(cat "$HOME/.wrong")" = jobs ] && echo 78 || echo 0)"
EOF
printf '#!/bin/sh\nPATH=/usr/bin:/bin exec sleep 0.1\n' >"$STUBS/sleep"
chmod 755 "${STUBS:?}/"*
mkdir -p "$WORK/dot-1.0.0" "$WORK/mise-tree/mise/bin"
cp "$WORK/install.sh" "$WORK/dot-1.0.0/install.sh"
cp "$WORK/install.sh" "$WEB/dotfiles-install-1.0.0.sh"
cp "$WORK/mise" "$WORK/mise-tree/mise/bin/mise"
tar -czf "$WEB/dot-1.0.0.tar.gz" -C "$WORK" dot-1.0.0
for target in linux-x64 macos-arm64; do tar -czf "$WEB/mise-v9.0.0-$target.tar.gz" -C "$WORK/mise-tree" mise; done
printf '      MISE_VERSION: "9.0.0"\n      MISE_SHA256_LINUX_X64: %s\n      MISE_SHA256_MACOS_ARM64: %s\n' \
  "$(digest "$WEB/mise-v9.0.0-linux-x64.tar.gz")" "$(digest "$WEB/mise-v9.0.0-macos-arm64.tar.gz")" \
  >"$FAKE/.github/actions/mise-toolchain/action.yml"
for file in dot-1.0.0.tar.gz dotfiles-install-1.0.0.sh; do printf '%s  %s\n' "$(digest "$WEB/$file")" "$file"; done >"$WORK/pins"
cp "$WORK/pins" "$FAKE/tools/ci/upgrade-from.sha256"
printf 'the next release' >"$WORK/dot-2.0.0.tar.gz"

# drill WAY WRONG [NAME=VALUE...]: the whole drill in a home of its own; OUT, RC.
RUNS=0
drill() {
  local way="$1" home
  RUNS=$((RUNS + 1))
  home="$WORK/home-$RUNS"
  mkdir -p "$home/Library/LaunchAgents"
  echo "$2" >"$home/.wrong"
  shift 2
  RC=0
  OUT="$(env -u GITHUB_ACTIONS -u GH_TOKEN -u XDG_RUNTIME_DIR -u XDG_STATE_HOME -u XDG_DATA_HOME -u XDG_CONFIG_HOME \
    HOME="$home" PATH="$STUBS:$PATH" DRILL_TEST="$WORK" DRILL_DISPOSABLE=1 DRILL_SHELLS="zsh bash" COV_ROOT="$FAKE" "$@" \
    bash "$FAKE/tools/ci/drill-upgrade.sh" "$way" "$WORK/dot-2.0.0.tar.gz" </dev/null 2>&1)" || RC=$?
}

test_start "the_release_it_starts_from_is_pinned"
# The drill of this checkout looks for the pins first, then at the machine.
printf 'an archive' >"$WORK/dot-3.0.0.tar.gz"
mkdir "$WORK/nobody"
RC=0
OUT="$(env -u GITHUB_ACTIONS -u DRILL_DISPOSABLE HOME="$WORK/nobody" bash "$DRILL" clone "$WORK/dot-3.0.0.tar.gz" 2>&1)" || RC=$?
assert_equals 2 "$RC" "exit 2, on a machine that is somebody's"
assert_contains "machine you can throw away" "$OUT" "for that reason, not for a missing pin"

test_start "it_runs_only_where_nothing_can_be_lost"
drill clone nothing DRILL_DISPOSABLE=
assert_equals 2 "$RC" "exit 2"
assert_contains "machine you can throw away" "$OUT" "and says why"
assert_false "[[ -e '$WORK/home-$RUNS/.local' ]]" "the home is untouched"
RC=0
OUT="$(DRILL_DISPOSABLE=1 bash "$DRILL" brew "$WORK/dot-2.0.0.tar.gz" 2>&1)" || RC=$?
assert_equals "2 1" "$RC $(grep -c "usage:" <<<"$OUT")" "nor for a way it does not know"

test_start "a_release_is_pinned_once_and_only_when_it_is_genuine"
cat >"$STUBS/gh" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  release) [[ "$*" == "release download v1.0.0 "* ]] && cp "$DRILL_TEST/web/$7" "$9/" ;;
  attestation) [[ ! -e "$DRILL_TEST/forged" ]] ;;
esac
EOF
chmod 755 "${STUBS:?}/gh"
pin() {
  RC=0
  OUT="$(PATH="$STUBS:$PATH" DRILL_TEST="$WORK" bash "$FAKE/tools/ci/drill-upgrade.sh" --pin "$@" 2>&1)" || RC=$?
}
: >"$FAKE/tools/ci/upgrade-from.sha256"
: >"$WORK/forged"
pin 1.0.0
assert_not_equals "0" "$RC" "one that GitHub did not build is refused"
assert_equals "" "$(cat "$FAKE/tools/ci/upgrade-from.sha256")" "and not written down"
rm "$WORK/forged"
pin 1.0.0
pin 1.0.0
assert_equals "0|$(cat "$WORK/pins")" "$RC|$(cat "$FAKE/tools/ci/upgrade-from.sha256")" "both files, each once"
pin v1
assert_equals "2" "$RC" "a word that is no version is a mistake"
sed 's/^/x/' "$WORK/pins" >"$FAKE/tools/ci/upgrade-from.sha256"
drill clone nothing
assert_contains "has no digest for dot-1.0.0.tar.gz" "$OUT" "a line that only ends in a digest is none"
cp "$WORK/pins" "$FAKE/tools/ci/upgrade-from.sha256"

if ! env -i PATH=/usr/bin:/bin zsh -c : 2>/dev/null; then
  echo "SKIP: zsh is not installed in the system's folders"
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit 0
fi

test_start "an_update_with_nothing_wrong_passes"
steps="$(bash "$DRILL" --list | sed 's/^/== /')"
for way in clone mise; do
  drill "$way" nothing
  assert_equals 0 "$RC" "$way: $(tail -3 <<<"$OUT")"
  assert_equals "$steps" "$(grep '^== ' <<<"$OUT")" "$way: every step, in order"
  drill "$way" nothing FAKE_OS=Darwin
  assert_equals "0 drill: launchd runs ollama|drill: launchd runs dot-maintenance" \
    "$RC $(grep 'launchd runs' <<<"$OUT" | paste -sd'|' -)" "$way: on a Mac too, with launchd's jobs"
done

test_start "each_thing_that_goes_wrong_stops_it_at_its_step"
for wrong in install install_gone schedule update new_shells jobs jobs_gone doctor doctor_status second_apply rollback; do
  drill clone "$wrong"
  step="${wrong%_gone}"
  assert_equals "1 drill: stopped at the step ${step%_status}" "$RC $(tail -1 <<<"$OUT" | sed 's/ after.*//')" "$wrong"
done
drill clone install_gone
assert_contains 'dot: its files are gone' "$OUT" "a dot that does not say its version is quoted"
drill clone jobs FAKE_OS=Darwin
assert_contains 'the exit status of dot-maintenance: expected "0", got "78"' "$OUT" "a job that fails on a Mac"
drill mise prune
assert_contains "still there after a prune" "$OUT" "a prune that leaves the old release"
drill clone new_shells
assert_contains 'what a new zsh has dot warn of: expected "", got "bash: warning: setlocale"' "$OUT" "a warning that the new release still gives"

test_start "the_advice_of_dot_doctor_is_followed"
drill clone hidden
assert_equals 0 "$RC" "a ~/.bash_profile that hides ours gets the line that it asks for"
assert_equals ". ~/.profile" "$(tail -1 "$WORK/home-$RUNS/.bash_profile")" "at its end"
drill clone hidden_and_not_said
assert_contains "stopped at the step new_shells" "$OUT" "without the advice, a bash that does not find dot stops the drill"

test_start "a_machine_with_dotfiles_is_not_fresh"
mkdir -p "$WORK/home-$((RUNS + 1))/.dotfiles"
drill clone nothing
assert_equals 1 "$RC" "it fails"
assert_contains "there is a dot here already: this is not a fresh machine" "$OUT" "and says why"
assert_false "[[ -e '$WORK/home-$RUNS/.local' ]]" "with nothing installed over it"

test_start "only_the_dotfiles_phase_of_a_released_update_counts"
drill mise update_tools
assert_equals 0 "$RC" "a tool that did not install is a warning"
assert_contains "::warning::dot system update of 1.0.0 exited 1" "$OUT" "which is shown"
drill mise update_dotfiles
assert_contains "stopped at the step update" "$OUT" "the dotfiles are not"

test_start "a_file_that_is_not_the_pinned_one_is_not_run"
sed 's/^[0-9a-f]\{8\}/00000000/' "$WORK/pins" >"$FAKE/tools/ci/upgrade-from.sha256"
for way in clone mise; do
  drill "$way" nothing
  assert_contains "the SHA-256 of" "$OUT" "$way: it says so"
  assert_false "[[ -e '$WORK/home-$RUNS/.local' ]]" "$way: before it changes anything"
done
: >"$FAKE/tools/ci/upgrade-from.sha256"
drill clone nothing
assert_contains "Add it: bash tools/ci/drill-upgrade.sh --pin" "$OUT" "and without a pin, how to add one"
assert_not_contains "the SHA-256 of" "$OUT" "with nothing downloaded"
cp "$WORK/pins" "$FAKE/tools/ci/upgrade-from.sha256"

test_start "too_slow_is_a_failure"
drill clone nothing DRILL_BUDGET=-1
assert_contains "over its -1s budget" "$OUT" "with the time"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
