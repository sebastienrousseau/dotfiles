#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Prove the decisions of the Rust programs with Google's Anneal, from the MIR
# that the Rust compiler makes of the real file. It installs nothing: without
# the one version it knows, it says so and exits 3.
#
#   anneal.sh [UNIT...]            prove (all units, or those named)
#   anneal.sh --fast [UNIT...]     a quick check, which is no proof
#   anneal.sh --wrong [UNIT...]    put faults in, and see each proof fail
#   anneal.sh --check              every function is proved or has a reason not
#                                  to be, without the tool
set -euo pipefail

VERSION="0.2.0-alpha.19"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROOFS="$ROOT/proofs/anneal"
MODE=prove
UNITS=()
WORK=""

_die() {
  printf 'anneal: %s\n' "$1" >&2
  exit "${2:-2}"
}

_require_tool() {
  local found
  command -v cargo-anneal >/dev/null 2>&1 ||
    _die "cargo-anneal $VERSION is not installed; nothing was proved" 3
  found="$(cargo-anneal anneal --version)"
  [[ "$found" == "cargo-anneal $VERSION" ]] ||
    _die "this needs cargo-anneal $VERSION and found '$found'; nothing was proved" 3
}

_program_of() {
  awk -F'\t' -v unit="$1" '$1 == unit { print $2 }' "$PROOFS/units.tsv"
}

_all_units() {
  awk -F'\t' '!/^#/ { print $1 }' "$PROOFS/units.tsv"
}

# Every function of the programs is proved in a unit, with a fault that its
# proof has to notice, or not-proved.tsv says why not.
_check() {
  python3 -I - "$ROOT" <<'PY'
import json
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
folder = root / "proofs/anneal"


def rows(path):
    lines = path.read_text().splitlines()
    return [line.split("\t") for line in lines if line and not line.startswith("#")]


def count(items):
    return len([item for item in items.split(",") if item.strip()])


def other_arguments(unit, program):
    """The functions that take another number of arguments than their claim."""
    takes = dict(re.findall(r"^pub const fn (\w+)\(([^)]*)\)", (root / program).read_text(), re.M))
    claims = re.findall(r'"rust-path-v1::(\w+)"\s+\[([^\]]*)\]', (folder / unit / "Spec.lean").read_text())
    return [f"{unit}: {name} takes {count(takes[name])} arguments, its claim {count(given)}"
            for name, given in claims if name in takes and count(takes[name]) != count(given)]


programs, proved, problems = {}, {}, []
for unit, program in rows(folder / "units.tsv"):
    names = json.loads((folder / unit / "request.json").read_text())["scope"]["roots"]
    faults = {row[1] for row in rows(folder / unit / "wrong.tsv")}
    problems += [f"{unit}: no fault shows that the proof of {name} says something"
                 for name in names if name not in faults]
    problems += other_arguments(unit, program)
    proved.setdefault(program, set()).update(names)
for program, name, reason in rows(folder / "not-proved.tsv"):
    programs.setdefault(program, {})[name] = reason
for program in sorted(proved.keys() | programs.keys()):
    there = set(re.findall(r"^pub const fn (\w+)", (root / program).read_text(), re.M))
    excused = set(programs.get(program, {}))
    done = proved.get(program, set())
    problems += [f"{program}: {name} is neither proved nor in not-proved.tsv"
                 for name in sorted(there - done - excused)]
    problems += [f"{program}: there is no function {name}"
                 for name in sorted((done | excused) - there)]
    problems += [f"{program}: {name} is proved: take it out of not-proved.tsv"
                 for name in sorted(done & excused)]
    print(f"{program}: {len(there & done)} of {len(there)} functions proved")
print("\n".join(problems))
sys.exit(1 if problems else 0)
PY
}

# The names a unit proves.
_functions_of() {
  python3 -I -c '
import json, sys
print(*json.load(open(sys.argv[1]))["scope"]["roots"])' "$PROOFS/$1/request.json"
}

# Everything the tool reads, in a folder of its own.
_assemble() {
  local unit="$1" to="$2" program
  program="$(_program_of "$unit")"
  [[ -n "$program" ]] || _die "no such unit: $unit"
  mkdir -p "$to"
  cp -R "$PROOFS/shared/." "$to/"
  cp -R "$PROOFS/$unit/." "$to/"
  cp "$ROOT/$program" "$to/lib.rs"
}

# Puts the faults of one round into the copy of the program.
_break() {
  python3 -I - "$1" "$2" "$3" <<'PY'
import sys

table, number, program = sys.argv[1:]
text = open(program).read()
for line in open(table):
    if line.startswith("#"):
        continue
    group, name, right, wrong = line.rstrip("\n").split("\t")
    if group != number:
        continue
    start = text.index(f"pub const fn {name}(")
    end = text.index("\n}\n", start)
    body = text[start:end]
    if body.count(right) != 1:
        sys.exit(f"anneal: {name} does not hold this once: {right}")
    text = text[:start] + body.replace(right, wrong) + text[end:]
    print(name)
open(program, "w").write(text)
PY
}

_prove() {
  local unit="$1" folder="$WORK/$1" out status=0 said="proved: "
  local how=()
  [[ "$MODE" == prove ]] || how=(--fast-check)
  _assemble "$unit" "$folder"
  out="$(cargo-anneal anneal verify --request "$folder/request.json" \
    ${how[@]+"${how[@]}"} 2>&1)" || status=$?
  # The quick check ends with 3 when it found nothing, as it is no proof.
  [[ "$MODE" != prove && "$status" -eq 3 ]] && status=0
  if [[ "$status" -ne 0 ]]; then
    printf '%s\n' "$out"
    printf 'FAIL %s\n' "$unit"
    return 1
  fi
  [[ "$MODE" == prove ]] || said="quick check, no proof: "
  printf 'ok   %s: %s%s\n' "$unit" "$said" "$(_functions_of "$unit")"
}

# Whether the tool found an error inside the theorem of this name.
_names_theorem() {
  awk -v name="$2" '
    FNR == NR { if ($1 == "theorem") { starts[++count] = FNR; names[count] = $2 } next }
    match($0, /Proof\.lean:[0-9]+:[0-9]+: error/) {
      split(substr($0, RSTART), at, ":")
      here = ""
      for (i = 1; i <= count; i++) if (starts[i] <= at[2] + 0) here = names[i]
      if (here == name) found = 1
    }
    END { exit !found }
  ' "$1/Proof.lean" "$1/out"
}

# Judges one round of faults. The tool ends with 1 when a proof failed; with
# any other status it says nothing about the proofs, so its words are shown.
_judge_round() {
  local unit="$1" number="$2" folder="$3" name status=0 missed=0
  cargo-anneal anneal verify --request "$folder/request.json" \
    --fast-check --verbose >"$folder/out" 2>&1 || status=$?
  case "$status" in
    0 | 3) _die "$unit: round $number has faults and passed" 1 ;;
    1) ;;
    *)
      cat "$folder/out"
      printf 'FAIL %s: round %s was not judged, the tool ended with %s\n' "$unit" "$number" "$status"
      return 1
      ;;
  esac
  while read -r name; do
    if _names_theorem "$folder" "$name"; then
      printf 'ok   %s: a fault in %s is noticed (round %s)\n' "$unit" "$name" "$number"
    else
      printf 'FAIL %s: a fault in %s is not noticed (round %s)\n' "$unit" "$name" "$number"
      missed=1
    fi
  done <"$folder/names"
  [[ "$missed" -eq 0 ]] || cat "$folder/out"
  return "$missed"
}

# With a fault in a function, the proof of that function must fail. That says
# something only while the proof holds without the fault, so this comes first.
_prove_wrong() {
  local unit="$1" table="$PROOFS/$1/wrong.tsv" number folder missed=0
  _prove "$unit" || return 1
  while read -r number; do
    folder="$WORK/$unit-$number"
    _assemble "$unit" "$folder"
    _break "$table" "$number" "$folder/lib.rs" >"$folder/names" || return 1
    _judge_round "$unit" "$number" "$folder" || missed=1
  done < <(awk -F'\t' '!/^#/ { print $1 }' "$table" | sort -un)
  return "$missed"
}

_usage() {
  sed -n '4,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# Sets MODE and UNITS from the words of the command.
_read_words() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --fast | --wrong | --check | --help) MODE="${1#--}" ;;
      -h) MODE=help ;;
      -*) _die "unknown option: $1" ;;
      *) UNITS+=("$1") ;;
    esac
    shift
  done
  [[ "${#UNITS[@]}" -eq 0 ]] || return 0
  local unit
  while read -r unit; do UNITS+=("$unit"); done < <(_all_units)
}

_prove_units() {
  local unit failed=0 prove=_prove
  [[ "$MODE" == wrong ]] && prove=_prove_wrong
  _require_tool
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  for unit in "${UNITS[@]}"; do
    "$prove" "$unit" || failed=1
  done
  return "$failed"
}

main() {
  _read_words "$@"
  case "$MODE" in
    help) _usage ;;
    check) _check ;;
    *) _prove_units ;;
  esac
}

main "$@"
