#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# plugins/security/libexec/security-score.sh scores what each probe command
# reports: gpg's secret keys, ufw's and firewalld's state, lsblk and mount
# for disk and home encryption, git's commit.gpgsign. Each case runs the
# script as Linux, in a fresh HOME, with stubs for the probes and nothing
# else on PATH, and checks the line the probe decides.
# A probe that is installed but reports "off" must score as off:
# firewall-cmd --state prints "not running" when firewalld is stopped, and
# that line contains "running".

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"

SCORE="$REPO_ROOT/plugins/security/libexec/security-score.sh"
WORK="$(mktemp -d -t security-score.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
dot_fixture_basebin "$WORK/base" git

# probe NAME OUTPUT: a stub NAME that prints OUTPUT.
probe() {
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$2" >"$STUBS/$1"
  chmod +x "$STUBS/$1"
}

# fresh: a new stub dir that reports Linux with systemd's ufw unit down,
# an empty global git config, an empty sysfs, and a home with an empty source.
fresh() {
  STUBS="$(mktemp -d "$WORK/stubs.XXXXXX")"
  probe uname Linux
  printf '#!/bin/sh\nexit 1\n' >"$STUBS/systemctl"
  chmod +x "$STUBS/systemctl"
  GITCONFIG="$STUBS/gitconfig"
  : >"$GITCONFIG"
  SYSFS="$(mktemp -d "$WORK/sys.XXXXXX")"
  ETC="$(mktemp -d "$WORK/etc.XXXXXX")"
  HOMEDIR="$(mktemp -d "$WORK/home.XXXXXX")"
  mkdir "$HOMEDIR/.gnupg"    # without it nobody asks gpg, which would make it
  mkdir "$HOMEDIR/.dotfiles" # the source that is searched for secrets
}

# score [ARG...]: run the script; OUT holds what it printed. DOT_SYSFS points at
# $SYSFS, empty unless a case adds to it: the runner's own /sys (a dm-0
# device, a VM's DMI name) would decide the disk encryption line. DOT_ETC
# does the same for its /etc/ufw.
score() {
  OUT="$(env -i "${TRACE_ENV[@]}" ${AGENT:+SSH_AUTH_SOCK="$AGENT"} HOME="$HOMEDIR" PATH="$STUBS:${BASE:-$WORK/base}" GIT_CONFIG_GLOBAL="$GITCONFIG" DOT_SYSFS="$SYSFS" DOT_ETC="$ETC" \
    DOT_SOCKETFILTERFW="$STUBS/socketfilterfw" bash "$SCORE" "$@" 2>&1)" || true
}

# score_at_terminal: the same, as a person at a terminal sees it.
score_at_terminal() {
  OUT="$(at_terminal "" env -i "${TRACE_ENV[@]}" TERM=xterm HOME="$HOMEDIR" PATH="$STUBS:$WORK/base" \
    GIT_CONFIG_GLOBAL="$GITCONFIG" DOT_SYSFS="$SYSFS" DOT_ETC="$ETC" bash "$SCORE" 2>&1)" || true
}

# lacks NEEDLE MSG: OUT does not contain NEEDLE.
lacks() {
  assert_equals "absent" "$([[ "$OUT" == *"$1"* ]] && echo present || echo absent)" "$2"
}

test_start "gpg_without_a_secret_key_is_partial_credit"
fresh
probe gpg ""
score
assert_contains "Signing key configured (3/10 pts)" "$OUT" "gpg installed, no secret key: 3 points"
lacks "Signing key configured (GPG)" "not the full GPG credit"

test_start "gpg_with_a_secret_key_is_full_credit"
fresh
probe gpg "sec   ed25519 2026-01-01 [SC]"
score
assert_contains "Signing key configured (GPG) (10/10 pts)" "$OUT" "a secret key: 10 points"

# ufw ENABLED POLICY: an installed ufw whose unit systemd reports active, as
# it does also while ufw is off.
ufw() {
  mkdir -p "$ETC/ufw" "$ETC/default"
  printf 'ENABLED=%s\n' "$1" >"$ETC/ufw/ufw.conf"
  printf 'DEFAULT_INPUT_POLICY="%s"\n' "$2" >"$ETC/default/ufw"
  printf '#!/bin/sh\nprintf "LoadState=loaded\\nActiveState=active\\nUnitFileState=enabled\\n"\n' >"$STUBS/systemctl"
}

test_start "ufw_installed_but_inactive_is_no_firewall"
fresh
ufw no DROP
score
assert_contains "Firewall enabled (0/5 pts)" "$OUT" "ufw off, its unit active: 0 points"

test_start "ufw_active_is_a_firewall"
fresh
ufw yes DROP
score
assert_contains "Firewall enabled (5/5 pts)" "$OUT" "ufw on: 5 points"
ufw yes ACCEPT
score
assert_contains "Firewall enabled (0/5 pts)" "$OUT" "ufw on, letting everything in: 0 points"

test_start "little_snitch_is_a_firewall_while_it_runs"
fresh
probe uname Darwin
printf '#!/bin/sh\n[ "$2" = "Little Snitch" ]\n' >"$STUBS/pgrep"
chmod +x "$STUBS/pgrep"
score
assert_contains "Firewall enabled (Little Snitch) (5/5 pts)" "$OUT" "wherever it is installed"

test_start "a_mac_answers_for_its_firewall_and_its_disk"
fresh
probe uname Darwin
probe socketfilterfw "Firewall is enabled. (State = 1)"
probe fdesetup "FileVault is On."
score
assert_contains "Firewall enabled (5/5 pts)" "$OUT" "its own firewall is on"
assert_contains "Disk encryption (FileVault) (10/10 pts)" "$OUT" "FileVault too"
probe socketfilterfw "Firewall is disabled. (State = 0)"
probe fdesetup "FileVault is Off."
probe pgrep "" && printf '#!/bin/sh\nexit 1\n' >"$STUBS/pgrep"
probe diskutil "|   FileVault:                 Yes (Unlocked)"
score
[[ -d "/Applications/Little Snitch.app" ]] || assert_contains "Firewall enabled (0/5 pts)" "$OUT" "it is off"
assert_contains "Disk encryption (APFS FileVault) (10/10 pts)" "$OUT" "a volume that diskutil calls encrypted"
probe diskutil "|   FileVault:                 No"
score
assert_contains "Disk encryption (FileVault) (0/10 pts)" "$OUT" "neither is"

test_start "each_kind_of_ssh_key_has_its_credit"
fresh
printf '#!/bin/sh\nexit 1\n' >"$STUBS/pgrep" && chmod +x "$STUBS/pgrep"
score
for line in "SSH directory exists (0/5" "SSH key present (0/10" "SSH agent running (0/5" "SSH config present (2/5"; do
  assert_contains "$line pts)" "$OUT" "a home without a key"
done
mkdir -m 755 "$HOMEDIR/.ssh"
: >"$HOMEDIR/.ssh/id_rsa"
score
assert_contains "SSH directory permissions (700) (2/5 pts)" "$OUT" "a folder others can read"
assert_contains "SSH key present (RSA) (5/10 pts)" "$OUT" "an old kind of key"
assert_contains "Generate ED25519 SSH key" "$OUT" "and a better one is recommended"
chmod 700 "$HOMEDIR/.ssh"
: >"$HOMEDIR/.ssh/id_ed25519" && : >"$HOMEDIR/.ssh/config"
AGENT="$HOMEDIR/agent" score
for line in "SSH directory permissions (700) (5/5" "ED25519 SSH key (modern) (10/10" "SSH agent running (5/5" "SSH config present (5/5"; do
  assert_contains "$line pts)" "$OUT" "all in order"
done
lacks "Generate ED25519 SSH key" "and nothing is recommended"

test_start "an_ssh_key_that_exists_signs"
fresh
printf '[gpg]\n\tformat = ssh\n[user]\n\tsigningkey = ~/signing.pub\n' >"$GITCONFIG"
score
assert_contains "Signing key configured (0/10 pts)" "$OUT" "git names a key that is not there"
: >"$HOMEDIR/signing.pub"
score
assert_contains "Signing key configured (SSH) (10/10 pts)" "$OUT" "and one that is"

test_start "without_git_nothing_of_it_counts"
fresh
dot_fixture_basebin "$WORK/no-git"
BASE="$WORK/no-git" score
assert_contains "Git installed (0/20 pts)" "$OUT" "no git, no points"
lacks "Commit signing enabled" "and git is asked nothing"

test_start "a_terminal_with_gum_has_a_column_of_points"
fresh
probe gum ""
score
assert_contains "SSH config present (2/5 pts)" "$OUT" "without a terminal they follow the words"
score_at_terminal
assert_equals "SSH config present 2/5 pts" "$(grep -o 'SSH config present.*pts' <<<"$OUT" | tr -s ' ')" "at one they do not"

test_start "a_password_in_the_source_costs_its_points"
fresh
score
assert_contains "No hardcoded secrets (5/5 pts)" "$OUT" "an empty source has none"
echo 'my_password = "letmein"' >"$HOMEDIR/.dotfiles/b.toml"
score
assert_contains "No hardcoded secrets (0/5 pts)" "$OUT" "a password in quotes is one"

# graded: score, then set GRADE, and COLOUR, in which the bar is at a terminal.
graded() {
  score
  GRADE="$(sed -n 's/^  Score: [#-]* //p' <<<"$OUT")"
  score_at_terminal
  COLOUR="$(sed -n 's/^  Score: \([^#-]*\)#.*/\1/p' <<<"$OUT" | cat -v)"
}

test_start "the_grade_and_its_colour_follow_the_points"
fresh
graded
assert_equals "9%  Grade: F" "$GRADE" "nothing is set up"
low="$COLOUR"
probe age "" && probe sops "" && probe lsblk crypt
ufw yes DROP
printf '[commit]\n\tgpgsign = true\n[user]\n\tname = A\n\temail = a@example.invalid\n[credential]\n\thelper = cache\n' >"$GITCONFIG"
mkdir -m 700 "$HOMEDIR/.ssh"
: >"$HOMEDIR/.ssh/config"
graded
assert_equals "62%  Grade: C" "$GRADE" "no key and no agent"
middle="$COLOUR"
mkdir -p "$HOMEDIR/.config/secrets"
: >"$HOMEDIR/.ssh/id_ed25519"
probe gpg "sec   ed25519"
graded
assert_equals "85%  Grade: A-" "$GRADE" "all but the key of age and an agent"
assert_contains "Secrets in dedicated location" "$OUT" "a folder of their own for the secrets"
assert_equals "3" "$(printf '%s\n' "$low" "$middle" "$COLOUR" | grep -v '^$' | sort -u | wc -l | tr -d ' ')" "each has a colour of its own"

test_start "an_unknown_word_changes_nothing"
score --json
json="$OUT"
score --wash --json
assert_equals "$json" "$OUT" "the report is the same"

test_start "firewalld_not_running_is_no_firewall"
fresh
probe firewall-cmd "not running"
score
assert_contains "Firewall enabled (0/5 pts)" "$OUT" "firewalld stopped: 0 points"

test_start "firewalld_running_is_a_firewall"
fresh
printf '#!/bin/sh\n[ "$1" = --state ] && echo running || echo public\n' >"$STUBS/firewall-cmd"
chmod +x "$STUBS/firewall-cmd"
score
assert_contains "Firewall enabled (5/5 pts)" "$OUT" "firewalld running: 5 points"

test_start "a_crypt_device_is_luks"
fresh
probe lsblk "sda2 8:2 0 100G 0 part
  luks-1 253:0 0 100G 0 crypt /"
score
assert_contains "Disk encryption (LUKS) (10/10 pts)" "$OUT" "lsblk shows a crypt device"

test_start "a_device_mapper_device_with_a_crypt_identifier_is_luks"
fresh
probe lsblk "sda2 8:2 0 100G 0 part /"
mkdir -p "$SYSFS/block/dm-0/dm" "$SYSFS/block/dm-1/dm"
echo LVM-abc >"$SYSFS/block/dm-0/dm/uuid"
echo CRYPT-LUKS2-abc-root >"$SYSFS/block/dm-1/dm/uuid"
score
assert_contains "Disk encryption (LUKS) (10/10 pts)" "$OUT" "the second device is encrypted"

test_start "an_lvm_volume_is_not_encryption"
fresh
probe lsblk "vg-root 253:0 0 100G 0 lvm /"
mkdir -p "$SYSFS/block/dm-0/dm"
echo LVM-abc >"$SYSFS/block/dm-0/dm/uuid"
score
assert_contains "Disk encryption (0/10 pts)" "$OUT" "device mapper alone encrypts nothing"

test_start "an_apple_t2_chip_encrypts_the_disk"
fresh
probe lspci "02:00.1 Non-VGA unclassified device: Apple Inc. T2 Secure Enclave Processor"
score
assert_contains "Hardware encryption (Apple T2) (10/10 pts)" "$OUT" "lspci names it"

test_start "an_ecryptfs_mount_is_home_encryption"
fresh
probe lsblk "sda2 8:2 0 100G 0 part /"
probe mount "/home/.ecryptfs/u/.Private on /home/u type ecryptfs (rw)"
score
assert_contains "Home encryption (ecryptfs) (10/10 pts)" "$OUT" "mount shows ecryptfs"

test_start "a_virtual_machine_counts_on_its_host_encryption"
fresh
mkdir -p "$SYSFS/class/dmi/id"
printf 'Virtual Machine\n' >"$SYSFS/class/dmi/id/product_name"
score
assert_contains "Virtualized (host encryption) (10/10 pts)" "$OUT" "a VM's DMI product name"
fresh
mkdir -p "$SYSFS/class/dmi/id"
printf 'ThinkPad X1 Carbon\n' >"$SYSFS/class/dmi/id/product_name"
score
assert_contains "Disk encryption (0/10 pts)" "$OUT" "a laptop's: no encryption found"

test_start "unsigned_commits_are_a_recommendation"
fresh
score
assert_contains "Enable commit signing" "$OUT" "commit.gpgsign unset: recommend it"
fresh
printf '[commit]\n\tgpgsign = true\n' >"$GITCONFIG"
score
assert_contains "Commit signing enabled (10/10 pts)" "$OUT" "commit.gpgsign true: 10 points"
lacks "Enable commit signing" "and no recommendation"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
