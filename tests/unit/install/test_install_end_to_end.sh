#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install.sh from the first line to the last, on a machine without chezmoi:
# the verified chezmoi download, the clone of the release, its flags, and
# the message for each way these fail. curl, git and uname are stubs on
# PATH; the chezmoi that gets installed is a script that logs its calls.
#
# A standalone install.sh is a link to the real one in a directory with no
# tools/ci beside it. It is started by a relative path, which coverage
# traces resolve against the repository.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d -t dot-install-e2e.XXXXXX)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

SYS="$(host_path_without "$WORK/sys" chezmoi curl git uname brew)"
ZEROS="$(printf '0%.0s' {1..64})"

# stub <path> <body>: an executable that logs its name and arguments first.
stub() {
  mkdir -p "${1%/*}"
  printf '#!/usr/bin/env bash\nprintf "%s %%s\\n" "$*" >>"$CALLS"\n%s\n' "${1##*/}" "$2" >"$1"
  chmod +x "$1"
}

# The release archive the curl stub serves, holding a chezmoi that logs.
stub "$WORK/pkg/chezmoi" '[[ "$1" != --version ]] || echo "chezmoi version v9.9.9, commit stub"'
tar -czf "$WORK/release.tar.gz" -C "$WORK/pkg" chezmoi
if command -v sha256sum >/dev/null 2>&1; then
  PIN="$(sha256sum "$WORK/release.tar.gz" | awk '{print $1}')"
else
  PIN="$(shasum -a 256 "$WORK/release.tar.gz" | awk '{print $1}')"
fi

# new_case NAME [OS ARCH]: a case directory in C with a home, the stubs and
# a linked install.sh. curl serves what is in C/serve and fails otherwise;
# git clones an empty tree whose HEAD is the signed tag, unless C/no-shallow
# (a --depth clone fails) or C/no-clone (every clone does) exists.
new_case() {
  C="$WORK/$1"
  mkdir -p "$C/home" "$C/serve"
  : >"$C/calls"
  ln -s "$REPO_ROOT/install.sh" "$C/install.sh"
  stub "$C/bin/uname" "case \"\$1\" in -m) echo ${3:-x86_64} ;; *) echo ${2:-Linux} ;; esac"
  stub "$C/bin/curl" '
while [[ $# -gt 0 ]]; do
  case "$1" in -o) out="$2"; shift ;; https://*) url="$1" ;; esac
  shift
done
[[ -f "$CASE/serve/${url##*/}" ]] || exit 22
cp "$CASE/serve/${url##*/}" "$out"'
  stub "$C/bin/git" '
case "$1" in
  clone)
    if [[ -f "$CASE/no-clone" || ( -f "$CASE/no-shallow" && "$2" == --depth ) ]]; then
      mkdir -p "${@: -1}/partial"
      exit 128
    fi
    mkdir -p "${@: -1}/.git" "${@: -1}/install/lib"
    cp "$CASE/provision.sh" "${@: -1}/install/lib/" 2>/dev/null
    ;;
  cat-file) printf "object x\ntag %s\n\nmessage\n" "$3" ;;
  rev-parse) echo 0123456789abcdef0123456789abcdef01234567 ;;
  config) exit 1 ;;
esac
exit 0'
}

# with_chezmoi [VERSION]: a chezmoi that is already on the case's PATH.
with_chezmoi() {
  stub "$C/bin/chezmoi" "[[ \"\$1\" != --version ]] || echo 'chezmoi version v${1:-9.9.9}, commit stub'"
}

# serve ASSET: put the release archive at ASSET's name.
serve() { cp "$WORK/release.tar.gz" "$C/serve/$1"; }

# run_install [VAR=VALUE...] -- [ARGS...]: the case's install.sh; output in
# OUT, status in RC. $INSTALLER replaces the linked script.
run_install() {
  local -a vars=()
  while [[ "$1" != -- ]]; do
    vars+=("$1")
    shift
  done
  shift
  RC=0
  OUT="$(cd "$C" && env -u SOURCE_DIR -u DOTFILES_PROVISION -u DOTFILES_MINIMAL -u DOTFILES_SILENT \
    -u DOTFILES_NONINTERACTIVE -u CODESPACES -u REMOTE_CONTAINERS -u CHEZMOI_VERSION -u CHEZMOI_SHA256 \
    -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CONFIG_HOME -u MISE_DATA_DIR \
    CASE="$C" CALLS="$C/calls" HOME="$C/home" TMPDIR="$C" PATH="$C/bin:$SYS" \
    ${vars[@]+"${vars[@]}"} bash "${INSTALLER:-install.sh}" "$@" 2>&1 </dev/null)" || RC=$?
}

# downloaded: the file names curl was asked for.
downloaded() { sed -n 's|^curl .*/||p' "$C/calls" | paste -sd' ' -; }

# ── the chezmoi download ────────────────────────────────────────────────

test_start "a_standalone_install_downloads_chezmoi_and_applies"
new_case fresh
serve chezmoi_9.9.9_linux_amd64.tar.gz
run_install CHEZMOI_VERSION=9.9.9 CHEZMOI_SHA256="$PIN" --
assert_equals "0" "$RC" "install.sh succeeds"
assert_contains "Using embedded checksum verifier" "$OUT" "with no helper script beside it"
assert_equals "chezmoi_9.9.9_linux_amd64.tar.gz chezmoi_9.9.9_checksums.txt" "$(downloaded)" "it asks for this machine's archive"
assert_contains "--proto =https --tlsv1.2" "$(cat "$C/calls")" "over TLS only"
assert_equals "-rwxr-xr-x" "$(ls -l "$C/home/.local/bin/chezmoi" | cut -c1-10)" "chezmoi is installed"
assert_contains "chezmoi apply" "$(cat "$C/calls")" "and applies the dotfiles"
assert_dir_exists "$C/home/.dotfiles/.git" "from the cloned release"
assert_contains "git clone --depth 1 --branch v" "$(cat "$C/calls")" "cloned by its tag"
assert_contains "Success!" "$OUT" "the end is reached"
assert_contains "No git identity detected" "$OUT" "with a hint for a missing git identity"
assert_contains "set git_name and git_email under [data] in " "$OUT" "kept where the next apply does not drop it"
assert_equals "" "$(find "$C" -maxdepth 1 -name 'tmp.*' -print)" "no temporary directory is left"

test_start "each_platform_downloads_its_own_archive"
for platform in "Darwin arm64 darwin_arm64" "Darwin x86_64 darwin_amd64" "Linux aarch64 linux_arm64"; do
  read -r os arch name <<<"$platform"
  new_case "$name" "$os" "$arch"
  serve "chezmoi_9.9.9_$name.tar.gz"
  run_install CHEZMOI_VERSION=9.9.9 CHEZMOI_SHA256="$PIN" --
  assert_equals "0" "$RC" "$os on $arch installs"
  assert_contains "chezmoi_9.9.9_$name.tar.gz" "$(downloaded)" "chezmoi_$name"
done

# 2.75.0 is pinned in install.sh for every platform; the stub archive is not
# that release, so each of them must refuse it, whatever CHEZMOI_SHA256 says.
test_start "an_archive_that_is_not_the_pinned_release_is_refused"
for platform in "Darwin arm64 darwin_arm64" "Darwin x86_64 darwin_amd64" "Linux aarch64 linux_arm64" "Linux x86_64 linux_amd64"; do
  read -r os arch name <<<"$platform"
  new_case "pin-$name" "$os" "$arch"
  serve "chezmoi_2.75.0_$name.tar.gz"
  run_install CHEZMOI_VERSION=2.75.0 CHEZMOI_SHA256="$PIN" --
  assert_equals "1" "$RC" "$name: install.sh fails"
  assert_contains "chezmoi_2.75.0_$name.tar.gz" "$(downloaded)" "$name: after the download"
  assert_file_not_exists "$C/home/.local/bin/chezmoi" "$name: nothing is installed"
done
assert_contains "Refusing to fall back to an unverified remote script" "$OUT" "the user is told why"
assert_contains "chezmoi installation failed" "$OUT" "and that the install stopped"
assert_not_contains "git clone" "$(cat "$C/calls")" "before anything was cloned"

test_start "a_version_without_a_pin_needs_one_from_the_user"
new_case nopin
serve chezmoi_9.9.9_linux_amd64.tar.gz
run_install CHEZMOI_VERSION=9.9.9 --
assert_equals "1" "$RC" "install.sh fails"
assert_contains "No pinned SHA-256 for chezmoi_9.9.9_linux_amd64.tar.gz; export CHEZMOI_SHA256" "$OUT" "and says what to set"
assert_equals "" "$(downloaded)" "nothing is downloaded"

test_start "a_checksums_file_that_disagrees_stops_the_install"
new_case disagree
serve chezmoi_9.9.9_linux_amd64.tar.gz
printf '%s  chezmoi_9.9.9_linux_amd64.tar.gz\n' "$ZEROS" >"$C/serve/chezmoi_9.9.9_checksums.txt"
run_install CHEZMOI_VERSION=9.9.9 CHEZMOI_SHA256="$PIN" --
assert_equals "1" "$RC" "install.sh fails"
assert_contains "Release checksums file disagrees with the pinned SHA-256 for chezmoi_9.9.9_linux_amd64.tar.gz" "$OUT" "and says why"
assert_file_not_exists "$C/home/.local/bin/chezmoi" "nothing is installed"
printf '%s  chezmoi_9.9.9_linux_amd64.tar.gz\n' "$PIN" >"$C/serve/chezmoi_9.9.9_checksums.txt"
run_install CHEZMOI_VERSION=9.9.9 CHEZMOI_SHA256="$PIN" --
assert_equals "0" "$RC" "one that agrees does not"

test_start "an_unsupported_machine_is_named"
new_case bsd FreeBSD riscv64
run_install --
assert_equals "1" "$RC" "install.sh fails"
assert_contains "Unsupported OS for chezmoi bootstrap: freebsd on riscv64" "$OUT" "and names the system"

test_start "a_checkout_installs_with_its_helper_script"
new_case helper
serve chezmoi_9.9.9_linux_amd64.tar.gz
INSTALLER="$REPO_ROOT/install.sh" run_install CHEZMOI_VERSION=9.9.9 CHEZMOI_SHA256="$PIN" --
assert_equals "0" "$RC" "install.sh succeeds"
assert_contains "Using checksum-verified installer" "$OUT" "through tools/ci/install-chezmoi-verified.sh"
assert_file_exists "$C/home/.local/bin/chezmoi" "which installs chezmoi"

test_start "an_old_chezmoi_is_replaced"
new_case old
serve chezmoi_9.9.9_linux_amd64.tar.gz
with_chezmoi 9.8.0
run_install CHEZMOI_VERSION=9.9.9 CHEZMOI_SHA256="$PIN" --
assert_equals "0" "$RC" "install.sh succeeds"
assert_contains "$C/bin/chezmoi is older than 9.9.9, which these dotfiles need: chezmoi version v9.8.0" "$OUT" "the old copy is named"
assert_file_exists "$C/home/.local/bin/chezmoi" "and a new one installed"

# ── arguments ───────────────────────────────────────────────────────────

test_start "silent_and_force_flags"
new_case flags
with_chezmoi
run_install -- --silent --force v1.2.3
assert_equals "0" "$RC" "install.sh succeeds"
assert_not_contains "==>" "$OUT" "--silent prints no steps"
assert_not_contains "Success!" "$OUT" "nor the end"
assert_contains "chezmoi apply --force --no-tty" "$(cat "$C/calls")" "--force applies without prompting"
assert_contains "git clone --depth 1 --branch v1.2.3" "$(cat "$C/calls")" "the version is the one asked for"

test_start "an_unknown_option_is_refused"
new_case badflag
for flag in --bogus -x; do
  run_install -- "$flag"
  assert_equals "1" "$RC" "$flag fails"
  assert_contains "Unknown option: $flag" "$OUT" "and is named"
done
assert_equals "" "$(cat "$C/calls")" "before anything ran"

test_start "a_container_gets_the_minimal_profile"
new_case container
with_chezmoi
run_install DOTFILES_CONTAINER= CODESPACES=true -- --provision
assert_equals "0" "$RC" "install.sh succeeds"
assert_contains "Detected container environment" "$OUT" "and says so"
assert_file_contains "$C/home/.config/chezmoi/chezmoi.toml" 'profile = "minimal"' "the profile is in the host's config"
assert_not_contains "Provisioning toolchain" "$OUT" "and nothing is provisioned"

# ── provisioning ────────────────────────────────────────────────────────

test_start "provision_runs_the_clone_s_library"
new_case provision
with_chezmoi
printf 'run_provision() { echo "provision $*" >>"$CALLS"; }\n' >"$C/provision.sh"
run_install -- --provision
assert_equals "0" "$RC" "install.sh --provision succeeds"
assert_equals "chezmoi apply|provision $C/home/.dotfiles|chezmoi apply --force" \
  "$(grep '^provision\|^chezmoi apply' "$C/calls" | sed 's/ $//' | paste -sd'|' -)" \
  "it applies, provisions, and applies again with the new tools"
run_install -- --all
assert_contains "provision $C/home/.dotfiles --all" "$(cat "$C/calls")" "--all runs every script"

test_start "a_failed_provisioning_says_how_to_go_on"
printf 'run_provision() { return 4; }\n' >"$C/home/.dotfiles/install/lib/provision.sh"
run_install -- --provision
assert_equals "1" "$RC" "install.sh fails"
assert_contains "Provisioning failed (above). Fix it, then re-run: bash \"$C/home/.dotfiles/install.sh\" --provision" "$OUT" "with the command to run again"

# ── the clone ───────────────────────────────────────────────────────────

test_start "a_failed_shallow_clone_is_retried_in_full"
new_case full
with_chezmoi
: >"$C/no-shallow"
run_install -- v1.2.3
assert_equals "0" "$RC" "install.sh succeeds"
assert_contains "git checkout v1.2.3" "$(cat "$C/calls")" "the full clone is put on the tag"
assert_dir_exists "$C/home/.dotfiles/.git" "and becomes the source"
assert_dir_not_exists "$C/home/.dotfiles/partial" "without what the first one left"

test_start "a_release_that_cannot_be_cloned"
new_case noclone
with_chezmoi
: >"$C/no-clone"
run_install -- v1.2.3
assert_equals "1" "$RC" "install.sh fails"
assert_contains "Could not clone release v1.2.3." "$OUT" "and names the release"
assert_equals "" "$(find "$C/home" -name '.dotfiles*' -print)" "no partial clone is left"

test_start "a_directory_in_the_way_is_not_touched"
new_case inway
with_chezmoi
mkdir -p "$C/home/.dotfiles"
echo mine >"$C/home/.dotfiles/notes"
run_install --
assert_equals "1" "$RC" "install.sh fails"
assert_contains "$C/home/.dotfiles exists and is not empty; move it aside and re-run." "$OUT" "and says what to do"
assert_equals "mine" "$(cat "$C/home/.dotfiles/notes")" "the directory is as it was"
assert_equals "$C/home/.dotfiles" "$(find "$C/home" -maxdepth 1 -name '.dotfiles*' -print)" "and no clone is left beside it"

# ── another shell ───────────────────────────────────────────────────────

# bash without its version variable looks to the guard as dash does.
test_start "a_shell_that_is_not_bash_is_told_so"
RC=0
OUT="$(bash -c 'unset BASH_VERSION; . "$1"' _ "$REPO_ROOT/install.sh" 2>&1)" || RC=$?
assert_equals "1" "$RC" "the script stops"
assert_contains "install.sh requires bash. Run:  bash install.sh" "$OUT" "and says how to run it"
if command -v dash >/dev/null 2>&1; then
  RC=0
  OUT="$(dash "$REPO_ROOT/install.sh" 2>&1)" || RC=$?
  assert_equals "1" "$RC" "dash stops too"
  assert_contains "install.sh requires bash. Run:  bash install.sh" "$OUT" "with the same words"
else
  echo "  SKIP: dash is not installed"
fi

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
