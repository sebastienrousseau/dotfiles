#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Deletes the copy of the shell history that `dot shell history list` kept on
# disk until 0.2.581: every command, also those since deleted from the shell's
# own history. The command has used memory since. Only the file at our old
# default path goes, only when it is a plain file with our one table and
# nothing else in it, and not when DOTFILES_HISTORY_DB names it. In doubt it
# stays. It never stops the apply.
# defaults/run_after_34-remove-history-copy.sh.tmpl runs it after each. It is
# no line in .chezmoiremove: an apply saves what that deletes, which would
# make one more copy.

set -euo pipefail

copy="$HOME/.local/share/dotfiles/history.sqlite"
[[ -f "$copy" && ! -L "$copy" ]] || exit 0
[[ -z "${DOTFILES_HISTORY_DB:-}" || ! "$DOTFILES_HISTORY_DB" -ef "$copy" ]] || exit 0
command -v python3 >/dev/null 2>&1 || exit 0

# is_ours FILE: FILE holds the one table we made, and no other thing. It is
# opened to read only, and no file is made beside it.
is_ours() {
  python3 - "$1" 2>/dev/null <<'PY'
import pathlib
import sqlite3
import sys

uri = pathlib.Path(sys.argv[1]).absolute().as_uri() + "?mode=ro&immutable=1"
made = sqlite3.connect(uri, uri=True).execute("SELECT type, name, sql FROM sqlite_master").fetchall()
sys.exit(made != [("table", "history", "CREATE TABLE history (ts INTEGER, cmd TEXT)")])
PY
}

is_ours "$copy" || exit 0
if rm -f -- "${copy:?}" 2>/dev/null; then
  echo "dot: deleted $copy, a copy of your shell history that older versions kept"
else
  echo "dot: could not delete the copy of your shell history: delete $copy yourself" >&2
fi
exit 0
