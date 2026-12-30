#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Regression for: python_serve let everybody on the network read the current
# folder, and sslserver listened on every address, without a word. Both now
# stay on this computer; the network is asked for, and then they say so. In
# bash and zsh, with stand-ins for python3 and openssl.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/local-servers.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases"
mkdir -p "$WORK/bin" "$WORK/shared"
# python3 -c is the question for this computer's address.
cat >"$WORK/bin/python3" <<'STUB'
#!/bin/sh
if [ "$1" = -c ]; then [ -n "$ADDRESS" ] && echo "$ADDRESS"; exit; fi
echo "python3 $*" >>"$CALLS"
STUB
cat >"$WORK/bin/openssl" <<'STUB'
#!/bin/sh
if [ "$1" = version ]; then echo "$SSL 3.0"; exit; fi
echo "openssl $*" >>"$CALLS"
STUB
chmod +x "${WORK:?}/bin/python3" "${WORK:?}/bin/openssl"

# run FILE CODE [NAME=VALUE...]: RC, OUT (what it said), RAN (what it started).
run() {
  local file="$1" code="$2"
  shift 2
  : >"$WORK/calls"
  RC=0
  OUT="$(cd "$WORK/shared" && env -i HOME="$WORK" PATH="$WORK/bin:/usr/bin:/bin" CALLS="$WORK/calls" SSL=OpenSSL "$@" \
    "$SH" -c '. "$1"; eval "$2"' _ "$ALIASES/$file.aliases.sh" "$code" 2>&1 </dev/null)" || RC=$?
  RAN="$(cat "$WORK/calls")"
}

check_shell() {
  test_start "${NAME}_python_serve_stays_on_this_computer"
  run python/python python_serve
  assert_equals "python3 -m http.server --bind 127.0.0.1 8000" "$RAN" "only this computer can ask"
  assert_equals "" "$OUT" "and there is nothing to warn of"

  test_start "${NAME}_python_serve_names_who_can_read_the_folder"
  for words in "--network" "9000 --network" "--network 9000"; do
    port=8000
    [[ "$words" != *9000* ]] || port=9000
    run python/python "python_serve $words" ADDRESS=192.0.2.7
    assert_equals "python3 -m http.server --bind 0.0.0.0 $port" "$RAN" "$words serves the network"
    assert_contains "http://192.0.2.7:$port: everybody on this network can read the files in $WORK/shared" "$OUT" "with the address and the folder"
  done
  run python/python "python_serve --network"
  assert_contains "http://$(uname -n):8000" "$OUT" "or the computer's name when it has no address"

  test_start "${NAME}_python_serve_refuses_a_word_it_does_not_know"
  for word in --everywhere 80a '""'; do
    run python/python "python_serve $word" ADDRESS=192.0.2.7
    assert_equals "1" "$RC" "$word is refused"
    assert_equals "" "$RAN" "and nothing starts"
  done
  assert_contains "Usage: python_serve [PORT] [--network]" "$OUT" "with the usage"

  test_start "${NAME}_sslserver_stays_on_this_computer"
  run security/openssl-server "sslserver c k 99"
  assert_equals "openssl s_server -cert c -key k -accept 127.0.0.1:99" "$RAN" "only this computer can connect"
  assert_equals "" "$OUT" "and there is nothing to warn of"

  test_start "${NAME}_sslserver_says_when_the_network_can_connect"
  run security/openssl-server "sslserver c k 0.0.0.0:99"
  assert_equals "openssl s_server -cert c -key k -accept 99" "$RAN" "asked for with an address"
  assert_contains "everybody on this network can connect to port 99" "$OUT" "it says so"
  run security/openssl-server "sslserver c k" SSL=LibreSSL
  assert_equals "openssl s_server -cert c -key k -accept 4433" "$RAN" "LibreSSL takes no address"
  assert_contains "everybody on this network can connect to port 4433" "$OUT" "so it says so there too"
}

for SH in "$BASH" "$(command -v zsh || true)"; do
  NAME="${SH##*/}"
  [[ -z "$SH" ]] || check_shell
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
