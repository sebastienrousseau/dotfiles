#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Usage: coverage_aggregate.py <lcov.info> <trace-dir> <repo-root> <include-dirs> [<lcov.info of another system>]
# Called by tools/ci/run-coverage.sh; the exit status reports truncated
# trace records for measured files (4) and a second lcov.info of other code (6).
"""Aggregate bash xtrace output into lcov.info."""
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

from shell_trace_lines import analyze

out_path, trace_dir, repo_root, include_dirs_spec = sys.argv[1:5]
other_lcov = sys.argv[5] if len(sys.argv) > 5 else ""
include_dirs = [Path(p).resolve() for p in include_dirs_spec.split(":") if p]
trace_dir = Path(trace_dir)
repo_root = Path(repo_root).resolve()

# Bash adds one xtrace prefix for each nested execution context. Count both
# top-level `+@COV@` records and `++@COV@`/`+++@COV@` records emitted from
# functions inside command substitutions and subshells.
# `[^:]*` (not `[^:]+`): a `bash -c` top level has no BASH_SOURCE[0], so
# the field is legitimately empty. Those records name no file and are
# skipped below — but they must still MATCH here, or the truncation audit
# would mistake every one of them for a mangled record.
hit_re = re.compile(r"^\++@COV@:(\d+):([^:]*):@")

# A record that starts like ours but has lost its `:@ ` terminator was
# truncated in flight — bash 3.2 cuts the expanded PS4 at 100 characters.
# Such a record is silently unusable, which is exactly the failure mode
# this runner must never have, so they are counted and reported.
record_head_re = re.compile(r"^\++@COV@:(\d+):(.*)$")
truncated_records = Counter()
truncated_by_trace = Counter()

# raw_hits[abs_path][line] = total trace records seen for that physical line
raw_hits = defaultdict(lambda: defaultdict(int))
source_cache = {}

def in_includes(path: Path) -> bool:
    try:
        rp = path.resolve()
    except (OSError, RuntimeError):
        return False
    for inc in include_dirs:
        try:
            rp.relative_to(inc)
            return True
        except ValueError:
            continue
    return False

# A test that runs a copy of a file, as chezmoi would deploy it, names the
# original here (trace_copy in tests/framework/trace_env.sh): copy TAB file.
copies = {}
for copies_path in sorted(trace_dir.glob("*.copies")):
    for line in copies_path.read_text(errors="replace").splitlines():
        copy, _, original = line.partition("\t")
        copies[copy] = original


def normalized_source(src: str):
    """Resolve and classify each distinct xtrace source path once."""
    if src in source_cache:
        return source_cache[src]
    src_path = Path(copies.get(src, src))
    if not src_path.is_absolute():
        src_path = repo_root / src_path
    try:
        src_path = src_path.resolve()
    except (OSError, RuntimeError):
        pass
    result = str(src_path) if in_includes(src_path) else None
    source_cache[src] = result
    return result

# Parse every trace file. Each trace can be MBs; iterate line by line.
for trace_path in sorted(trace_dir.glob("*.trace")):
    try:
        with open(trace_path, "r", errors="replace") as f:
            for line in f:
                m = hit_re.match(line)
                if not m:
                    head = record_head_re.match(line)
                    if head:
                        truncated_records[head.group(2)[:80]] += 1
                        truncated_by_trace[trace_path.name] += 1
                    continue
                lineno = int(m.group(1))
                src = m.group(2).strip()
                if not src or src == "main":
                    continue
                # Resolve once per distinct source string. Trace files can
                # contain millions of records but only hundreds of sources.
                # Caching avoids repeated filesystem resolution while still
                # collapsing `..` paths into one canonical lcov SF entry.
                source_path = normalized_source(src)
                if source_path is None:
                    continue
                raw_hits[source_path][lineno] += 1
    except OSError as e:
        print(f"warn: read error {trace_path}: {e}", file=sys.stderr)

# Sweep through include-dirs so the lcov percentage reflects the total
# source surface, not just the files a test happened to touch.
candidates = set(raw_hits)
for inc in include_dirs:
    if not inc.exists():
        continue
    if inc.is_file():
        candidates.add(str(inc.resolve()))
    for path in inc.rglob("*.sh"):
        candidates.add(str(path.resolve()))
    for path in inc.rglob("*"):
        # also include shebanged shell scripts without an extension
        if not path.is_file() or path.suffix or path.stat().st_size == 0:
            continue
        try:
            with open(path, "r", errors="replace") as f:
                first = f.readline()
        except OSError:
            continue
        if first.startswith("#!") and ("bash" in first or "sh" in first):
            candidates.add(str(path.resolve()))

# files[abs_path][line] = hits, restricted to the measurable denominator.
files = {}
for ap in sorted(candidates):
    exec_lines, alias = analyze(ap)
    counts = dict.fromkeys(exec_lines, 0)
    for lineno, n_hits in raw_hits.get(ap, {}).items():
        target = alias.get(lineno, lineno)
        if target in counts:
            counts[target] += n_hits
    files[ap] = counts


def add_other_system(lcov):
    """Add the hits of an lcov.info made of this same code on another system,
    with its paths relative to the repository. Return (the lines only it ran,
    the lines it has and this count does not)."""
    gained, unknown, name, counts = 0, [], "", {}
    for row in Path(lcov).read_text().splitlines():
        kind, _, value = row.partition(":")
        if kind == "SF":
            name, counts = value, files.get(str((repo_root / value).resolve()), {})
        elif kind == "DA":
            number, n_hits = (int(field) for field in value.split(","))
            if number not in counts:
                unknown.append(f"{name}:{number}")
                continue
            gained += n_hits > 0 and counts[number] == 0
            counts[number] += n_hits
    return gained, unknown


other_code = []
if other_lcov:
    only_there, other_code = add_other_system(other_lcov)
    print(f"Merged {other_lcov}: {only_there} lines ran only there", file=sys.stderr)

# Emit lcov.info
with open(out_path, "w") as out:
    for filename in sorted(files):
        out.write(f"SF:{filename}\n")
        for ln in sorted(files[filename]):
            out.write(f"DA:{ln},{files[filename][ln]}\n")
        out.write("end_of_record\n")

# Summary
total_files = len(files)
total_lines = sum(len(lines) for lines in files.values())
covered = sum(1 for lines in files.values() for h in lines.values() if h > 0)
pct = (covered * 100.0 / total_lines) if total_lines else 0.0
print(f"Aggregated: {total_files} files, {covered}/{total_lines} lines = {pct:.2f}%",
      file=sys.stderr)

if other_code:
    print(f"::error::{other_lcov} is of other code: {len(other_code)} of its lines "
          f"are not measured here, the first {other_code[0]}", file=sys.stderr)

# Truncation audit. A mangled record is a lost record, so say so. It is a
# hard error only when the lost record could have been for a measured
# file — i.e. its surviving prefix overlaps the repo root. Records for
# paths outside the repo (a $TMPDIR sandbox script, say) never entered
# the denominator, so they are reported without failing the run.
if truncated_records:
    n = sum(truncated_records.values())
    root = str(repo_root)
    fatal = any(root.startswith(p) or p.startswith(root)
                for p in truncated_records)
    level = "error" if fatal else "warning"
    print(f"::{level}::{n} trace record(s) were truncated and could not be "
          f"parsed — bash 3.2 cuts the expanded PS4 at 100 characters",
          file=sys.stderr)
    for name, count in truncated_by_trace.most_common(10):
        print(f"::{level}::truncated records in {name}: {count}", file=sys.stderr)
    for prefix, count in truncated_records.most_common(5):
        print(f"  {count} record(s) truncated at: {prefix!r}", file=sys.stderr)
    print(f"truncated-trace-records: {n} record(s) in "
          f"{len(truncated_by_trace)} trace file(s)", file=sys.stderr)
    if fatal:
        sys.exit(4)
else:
    print("truncated-trace-records: 0", file=sys.stderr)
if other_code:
    sys.exit(6)
