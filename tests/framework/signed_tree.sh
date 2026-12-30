#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# signed_tree.sh: a copy of the parts that check signatures, which trusts keys
# made by the test instead of the maintainer's.

# shellcheck source=trace_env.sh
source "${BASH_SOURCE[0]%/*}/trace_env.sh"

# make_ssh_key FILE: make an SSH key there.
make_ssh_key() { ssh-keygen -q -t ed25519 -N '' -C "${1##*/}" -f "$1" >/dev/null; }

# allowed_signers_line FILE: the allowed-signers line of that key, for t@example.invalid.
allowed_signers_line() { printf 't@example.invalid namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$1.pub")"; }

# signed_tree DIR KEY: install.sh, lib/dot and scripts/uninstall.sh in DIR, with
# KEY as the only key of the maintainer.
signed_tree() {
  mkdir -p "$1/lib" "$1/scripts"
  trace_copy "${REPO_ROOT:?}/lib/dot" "$1/lib/dot"
  trace_copy "$REPO_ROOT/scripts/uninstall.sh" "$1/scripts/uninstall.sh"
  SIGNERS="$(allowed_signers_line "$2")" awk '
    /^DOTFILES_ALLOWED_SIGNERS=/ { print "DOTFILES_ALLOWED_SIGNERS='\''" ENVIRON["SIGNERS"] "'\''"; skip = 1 }
    !skip { print }
    skip && /'\''$/ { skip = 0 }' "$REPO_ROOT/install.sh" >"$1/install.sh"
}

# sign_with KEY: the git options that sign a commit or tag with it, in SIGN_WITH.
sign_with() { SIGN_WITH=(-c gpg.format=ssh -c user.signingkey="$1"); }
