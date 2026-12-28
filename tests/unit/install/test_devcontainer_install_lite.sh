#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# Behavioural test for .devcontainer/install-lite.sh. sudo, dpkg-query, curl
# and gpg are stubs that record their arguments, and HOME is a temporary
# folder, so nothing is installed and nothing reaches the network.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

LITE="$REPO_ROOT/.devcontainer/install-lite.sh"
EZA_FPR="1548BC8A4B4D2688F9B0DAF7EC29E2090CE3FD43"

if [[ -e /etc/apt/keyrings/gierens.gpg || -e /etc/apt/sources.list.d/gierens.list ]]; then
  echo "SKIP: this host already has the eza apt repository"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/lite.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
PRESENT="$WORK/present"
mkdir -p "$STUBS" "$PRESENT"
SYS="$(host_path_without "$WORK/sys" zoxide eza starship)"

cat >"$STUBS/sudo" <<STUB
#!/bin/sh
echo "sudo \$*" >>"$WORK/log"
case "\$1" in gpg | tee) cat >/dev/null ;; esac
exit 0
STUB
# dpkg-query: the packages named in FAKE_DEBS are installed.
cat >"$STUBS/dpkg-query" <<'STUB'
#!/bin/sh
for last; do :; done
case " $FAKE_DEBS " in *" $last "*) echo 'install ok installed' ;; *) exit 1 ;; esac
STUB
# curl: serves the eza key, refuses every release archive.
cat >"$STUBS/curl" <<STUB
#!/bin/sh
echo "curl \$*" >>"$WORK/log"
case "\$*" in *deb.asc) echo key ;; *) exit 22 ;; esac
STUB
cat >"$STUBS/gpg" <<'STUB'
#!/bin/sh
printf 'pub:::\nfpr:::::::::%s:\n' "$FAKE_FPR"
STUB
printf '#!/bin/sh\necho x86_64\n' >"$STUBS/uname"
chmod +x "${STUBS:?}"/*
for tool in zoxide eza starship; do
  printf '#!/bin/sh\nexit 0\n' >"$PRESENT/$tool"
done
chmod +x "${PRESENT:?}"/*

# run_lite <home> <path-prefix> <debs> <fingerprint>: sets OUT, RC and LOG.
run_lite() {
  mkdir -p "$WORK/$1"
  : >"$WORK/log"
  RC=0
  OUT="$(env -i HOME="$WORK/$1" PATH="$2$STUBS:$SYS" FAKE_DEBS="$3" FAKE_FPR="$4" \
    bash "$LITE" 2>&1 </dev/null)" || RC=$?
  LOG="$(cat "$WORK/log")"
}

ALL_DEBS="curl git neovim fzf ripgrep fd-find bat"

test_start "lite_installs_the_missing_packages_in_order"
run_lite h1 "$PRESENT:" "curl git" "$EZA_FPR"
assert_equals 0 "$RC" "the bootstrap succeeds"
assert_equals "sudo apt-get update -qq
sudo apt-get install -y neovim
sudo apt-get install -y fzf
sudo apt-get install -y ripgrep
sudo apt-get install -y fd-find
sudo apt-get install -y bat" "$LOG" "only missing packages are installed, after one index update"
assert_contains "curl is already installed" "$OUT" "an installed package is reported"

test_start "lite_leaves_installed_tools_alone"
for tool in zoxide eza starship; do
  assert_contains "$tool is already installed" "$OUT" "$tool is kept"
done
assert_contains "Lite bootstrap complete." "$OUT" "the run ends"

test_start "lite_writes_a_minimal_zshrc_once"
assert_file_contains "$WORK/h1/.zshrc" "export DOTFILES_CONTAINER=1" "the container zshrc is written"
echo "# mine" >>"$WORK/h1/.zshrc"
run_lite h1 "$PRESENT:" "$ALL_DEBS" "$EZA_FPR"
assert_equals "# mine" "$(tail -n 1 "$WORK/h1/.zshrc")" "a zshrc it wrote is not written again"
assert_not_contains "Writing minimal" "$OUT" "nor announced"
mkdir -p "$WORK/h2"
echo "other" >"$WORK/h2/.zshrc"
run_lite h2 "$PRESENT:" "$ALL_DEBS" "$EZA_FPR"
assert_not_contains "other" "$(cat "$WORK/h2/.zshrc")" "a zshrc from elsewhere is replaced"

test_start "lite_adds_the_eza_repository_for_the_pinned_key"
run_lite h3 "" "$ALL_DEBS" "$EZA_FPR"
assert_equals 0 "$RC" "refused downloads do not end the bootstrap"
assert_equals "sudo mkdir -p /etc/apt/keyrings
sudo gpg --batch --dearmor -o /etc/apt/keyrings/gierens.gpg
sudo tee /etc/apt/sources.list.d/gierens.list
sudo apt-get update -qq
sudo apt-get install -y eza" "$(grep -A 9 keyrings <<<"$LOG" | grep '^sudo')" \
  "key, source list, index, package"
assert_contains "Warning: zoxide failed verification or download, skipping" "$OUT" "zoxide is skipped"
assert_contains "Warning: starship failed verification or download, skipping" "$OUT" "starship is skipped"

test_start "lite_refuses_another_eza_key"
run_lite h4 "" "$ALL_DEBS" "0000"
assert_equals 0 "$RC" "a wrong key does not end the bootstrap"
assert_contains "eza signing key is not the pinned $EZA_FPR, skipping" "$OUT" "the refusal is reported"
assert_contains "sudo rm -f /etc/apt/keyrings/gierens.gpg" "$LOG" "the key is removed"
assert_not_contains "install -y eza" "$LOG" "eza is not installed"

print_summary
