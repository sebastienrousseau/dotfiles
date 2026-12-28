#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# fake_root.sh: run a repository script against a fixture repository.
#
# Several scripts work out the repository from their own path
# ("$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)") and write there. A copy
# in a fixture keeps the checkout clean, but then the copy runs and not the
# script. Here the script itself runs, with a `dirname` on PATH that answers
# for the fixture when asked about a path in the checkout.

[[ "${_DOT_LIB_FAKE_ROOT_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_FAKE_ROOT_LOADED=1

# fake_root_init CHECKOUT FIXTURE BIN: create FIXTURE with the checkout's
# lib/ linked in, and the `dirname` that leads there in BIN. Put BIN first
# on the script's PATH. Before a run that writes, prove with a read-only one
# that the script does look in FIXTURE.
fake_root_init() {
  local checkout="$1" fixture="$2" bin="$3" real
  real="$(type -P dirname)" || return 1
  mkdir -p "$fixture" "$bin"
  [[ -e "$fixture/lib" ]] || ln -s "$checkout/lib" "$fixture/lib"
  cat >"$bin/dirname" <<EOF
#!/bin/sh
case "\$1" in
  "$checkout"/*) set -- "$fixture\${1#"$checkout"}" ;;
esac
exec "$real" "\$@"
EOF
  chmod +x "$bin/dirname"
}
