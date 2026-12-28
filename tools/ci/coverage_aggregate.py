#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Usage: coverage_aggregate.py <lcov.info> <trace-dir> <repo-root> <include-dirs>
# Called by tools/ci/run-coverage.sh; the exit status reports truncated
# trace records for measured files.
"""Aggregate bash xtrace output into lcov.info."""
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

from shell_trace_lines import analyze

out_path, trace_dir, repo_root, include_dirs_spec = sys.argv[1:5]
include_dirs = [Path(p).resolve() for p in include_dirs_spec.split(":") if p]
trace_dir = Path(trace_dir)
repo_root = Path(repo_root).resolve()

# -----------------------------------------------------------------------------
# Skip-list — paths (relative to repo_root) that the xtrace mechanism
# cannot measure meaningfully in our sandbox. Listed once at the
# aggregator level so individual scripts don't need to be peppered with
# LCOV_EXCL_START/STOP markers. Categories:
#   1. Interactive / animation scripts (matrix, pipes, banner, cmatrix,
#      stopwatch, rainbow, ql) — require a TTY + user input; the
#      function body never returns to xtrace within a test budget.
#   2. Self-reference — run-coverage.sh is the runner itself; the
#      runner traces other scripts but not itself.
#   3. CI-only entry points that mutate real environments (pre-push,
#      release, install, bump, lint, check-deps-dev,
#      reliability-audit, coverage-baseline, lint-reusable-pins).
#   4. Top-level system-mutation scripts that need real OS state
#      (rebuild-themes scans wallpapers; apply-gnome-theme drives
#      gsettings; wallpaper-sync pulls from a remote; build-manual
#      shells out to pandoc; chaos.sh and record.sh produce side
#      effects we can't fake under bash xtrace).
# Files here are entirely removed from the lcov denominator (no SF:
# entry emitted). The covered code in the *rest* of the repo is the
# meaningful denominator.
# -----------------------------------------------------------------------------
SKIP_PATHS = {
    # Interactive / animation — require a TTY + user input.
    "defaults/.chezmoitemplates/functions/interactive/matrix.sh",
    "defaults/.chezmoitemplates/functions/interactive/cmatrix.sh",
    "defaults/.chezmoitemplates/functions/interactive/stopwatch.sh",
    "defaults/.chezmoitemplates/functions/interactive/banner.sh",
    "defaults/.chezmoitemplates/functions/interactive/rainbow.sh",
    "defaults/.chezmoitemplates/functions/interactive/pipes.sh",
    "defaults/.chezmoitemplates/functions/misc/pipes.sh",
    "defaults/.chezmoitemplates/functions/misc/view-source.sh",
    "defaults/.chezmoitemplates/functions/misc/caffeine.sh",   # daemon controller, real /tmp/lock
    "defaults/.chezmoitemplates/functions/nav/ql.sh",
    "scripts/tools/pipes.sh",
    "scripts/tools/cmatrix.sh",
    "scripts/demo/record.sh",
    "defaults/dot_local/bin/executable_tmux-sessionizer",
    "defaults/dot_local/bin/executable_myip",
    "defaults/dot_local/bin/executable_tour",                  # requires TTY + gum
    # Self-reference + CI gates
    "tools/ci/run-coverage.sh",
    "tools/ci/check-deps-dev.sh",
    "tools/ci/lint-reusable-pins.sh",
    "tools/ci/validate-chezmoidata.sh",
    "tools/ci/check-dangerous-chmod.sh",
    "scripts/git-hooks/pre-push",
    "scripts/qa/reliability-audit.sh",
    "scripts/qa/coverage-baseline.sh",
    "plugins/config/libexec/lint.sh",
    # System mutation — drives real OS state we can't fake under xtrace.
    "scripts/theme/rebuild-themes.sh",
    "scripts/theme/apply-gnome-theme.sh",
    "scripts/theme/wallpaper-sync.sh",
    "scripts/theme/install-catppuccin-themes.sh",
    "scripts/ops/chaos.sh",
    "scripts/ops/release.sh",
    "scripts/ops/heal-tools.sh",
    "scripts/ops/chezmoi-apply.sh",
    "tools/docs/build-manual.sh",
    "scripts/security/manage-secrets.sh",
    "scripts/security/enforce-policies.sh",
    "scripts/security/ssh-cert.sh",
    "scripts/security/firewall.sh",
    "plugins/secret/libexec/secret/secrets_provider.sh",                # keychain/gpg/age bindings
    "scripts/ops/setup.sh",                           # post-install bootstrap
    "scripts/theme/wallpaper-rotate.sh",              # cron-driven wallpaper change
    "scripts/git-hooks/pre-commit-audit.sh",          # full hook flow needs real index
    "bin/dot-theme-sync",        # signals live apps
    "bin/dot-bootstrap",
    "defaults/dot_local/bin/executable_ai_core",
    "defaults/dot_local/bin/executable_ai-update",
}

def is_skipped(abs_path: Path) -> bool:
    try:
        rel = abs_path.resolve().relative_to(repo_root).as_posix()
    except ValueError:
        return False
    return rel in SKIP_PATHS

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

def normalized_source(src: str):
    """Resolve and classify each distinct xtrace source path once."""
    if src in source_cache:
        return source_cache[src]
    src_path = Path(src)
    if not src_path.is_absolute():
        src_path = repo_root / src_path
    try:
        src_path = src_path.resolve()
    except (OSError, RuntimeError):
        pass
    result = str(src_path) if in_includes(src_path) and not is_skipped(src_path) else None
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
    for path in inc.rglob("*.sh"):
        if not is_skipped(path):
            candidates.add(str(path.resolve()))
    for path in inc.rglob("*"):
        # also include shebanged shell scripts without an extension
        if not path.is_file() or path.suffix or path.stat().st_size == 0:
            continue
        if is_skipped(path):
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
for ap in candidates:
    exec_lines, alias = analyze(ap)
    counts = dict.fromkeys(exec_lines, 0)
    for lineno, n_hits in raw_hits.get(ap, {}).items():
        target = alias.get(lineno, lineno)
        if target in counts:
            counts[target] += n_hits
    files[ap] = counts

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
