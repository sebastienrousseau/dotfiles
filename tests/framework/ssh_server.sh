#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A real SSH server for a test: this user's, on this computer only, with keys
# of its own. No file of ~/.ssh is read. Needs WORK; a login runs $WORK/login.
SSHD_PID=""

# start_sshd: sets SSH_COMMAND, the words that connect; 1 when none can run.
start_sshd() {
  local sshd port=$((20000 + RANDOM % 20000))
  sshd="$(PATH="$PATH:/usr/sbin:/usr/bin" command -v sshd)" || return 1
  ssh-keygen -q -t ed25519 -N '' -f "$WORK/host" && ssh-keygen -q -t ed25519 -N '' -f "$WORK/key" || return 1
  cp "$WORK/key.pub" "$WORK/allowed"
  cat >"$WORK/sshd.conf" <<CONF
ListenAddress 127.0.0.1:$port
HostKey $WORK/host
AuthorizedKeysFile $WORK/allowed
StrictModes no
UsePAM no
PasswordAuthentication no
KbdInteractiveAuthentication no
PidFile none
ForceCommand exec sh $WORK/login
CONF
  "$sshd" -D -e -f "$WORK/sshd.conf" 2>"$WORK/sshd.log" &
  SSHD_PID=$!
  SSH_COMMAND="ssh -tt -F /dev/null -p $port -i $WORK/key -o IdentitiesOnly=yes -o IdentityAgent=none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR 127.0.0.1"
  sleep 0.5
  kill -0 "$SSHD_PID" 2>/dev/null || return 1
  # A sealed box gives a login no terminal. That is no fault of what is
  # tested, but on GitHub's computers it would be one: there the tests run.
  [[ -z "${CI:-}" ]] || return 0
  echo 'tty' >"$WORK/login"
  [[ "$($SSH_COMMAND </dev/null 2>/dev/null)" == */dev/* ]]
}

stop_sshd() { [[ -z "$SSHD_PID" ]] || kill "$SSHD_PID" 2>/dev/null; }
