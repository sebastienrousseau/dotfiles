#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"

histfile="${HISTFILE:-$HOME/.zsh_history}"
# A command line can hold a password, so the copy that is counted stays in
# memory; DOTFILES_HISTORY_DB names a file to keep it in.
db="${DOTFILES_HISTORY_DB:-:memory:}"

# summarise_history <histfile> <database>: load zsh's extended history into
# the database, then print the most used commands and folders.
summarise_history() {
  python3 - "$1" "$2" <<'PY'
import sys
import sqlite3
import re
from pathlib import Path

histfile = Path(sys.argv[1])
conn = sqlite3.connect(sys.argv[2])
cur = conn.cursor()
cur.execute("CREATE TABLE IF NOT EXISTS history (ts INTEGER, cmd TEXT)")
cur.execute("DELETE FROM history")

pattern = re.compile(r"^: (\d+):\d+;(.*)$")

with histfile.open("r", encoding="utf-8", errors="ignore") as f:
    for line in f:
        line = line.rstrip("\n")
        m = pattern.match(line)
        if not m:
            continue
        ts = int(m.group(1))
        cmd = m.group(2).strip()
        if not cmd:
            continue
        cur.execute("INSERT INTO history (ts, cmd) VALUES (?, ?)", (ts, cmd))

conn.commit()

print("\nTop commands:")
for row in cur.execute("""
    SELECT substr(cmd, 1, instr(cmd || ' ', ' ') - 1) AS base, COUNT(*)
    FROM history
    GROUP BY base
    ORDER BY COUNT(*) DESC
    LIMIT 15
"""):
    print(f"{row[1]:>6}  {row[0]}")

print("\nTop directories (cd):")
for row in cur.execute("""
    SELECT trim(substr(cmd, 4)) AS dir, COUNT(*)
    FROM history
    WHERE cmd LIKE 'cd %'
    GROUP BY dir
    ORDER BY COUNT(*) DESC
    LIMIT 10
"""):
    print(f"{row[1]:>6}  {row[0]}")

conn.close()
PY
}

ui_init

if [[ ! -f "$histfile" ]]; then
  ui_info "History" "none yet: your shell writes $histfile"
  exit 0
fi

if ! command -v python3 >/dev/null; then
  ui_warn "python3" "not found; falling back to hstats if available" >&2
  if command -v hstats >/dev/null; then
    hstats
    exit 0
  fi
  exit 1
fi

umask 077
[[ "$db" == :memory: ]] || mkdir -p "$(dirname "$db")"

ui_header "History Analysis"

summarise_history "$histfile" "$db"
