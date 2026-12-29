#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# preamble:skip
# timing.sh: the clock the benchmarks share. Sourced, not run.
# bash 3.2 must work (macOS /bin/bash).

# ---------------------------------------------------------------------------
# _time_once <command...> — run once; print "<exit status> <ms>".
#
# Timing comes from the `time` keyword with TIMEFORMAT, not from
# `date +%s%N`. %N is a GNU extension: BSD date, which is what macOS 14 and
# earlier ship, copies the literal "N" through. Every arithmetic below then
# died on "value too great for base", _measure returned nothing, and an empty
# median compares as 0 against any budget — so on those machines this gate
# reported every budget met, including for a CLI that could not parse. It was
# the silently-passing gate this file exists to argue against, and it went
# unnoticed because the runner that exposed it, macos-14, is the only one in
# the matrix old enough to have a date without %N.
#
# The `time` keyword is a shell builtin, present and millisecond-accurate in
# bash 3.2, and needs no external clock at all. LC_ALL is pinned because
# TIMEFORMAT renders the decimal separator per locale. Prints
# "CLOCK_UNUSABLE <raw>" and returns 1 when the reading does not parse.
# The command's own output goes to TIME_ONCE_LOG, or nowhere when that is unset.
# ---------------------------------------------------------------------------
_time_once() {
  local elapsed secs ms rc_file rc
  local TIMEFORMAT='%3R'
  rc_file="$(mktemp)"
  # F2: capture the exit status instead of discarding it. A command that
  # crashes instantly is FAST, and the old `|| true` let it sail through
  # its budget — a broken `dot` reported excellent performance. The status
  # is written to a file because `time` needs the command inside its own
  # group, whose exit status the substitution below does not carry out.
  elapsed="$(
    LC_ALL=C
    { time {
      "$@" >"${TIME_ONCE_LOG:-/dev/null}" 2>&1
      printf '%s' "$?" >"$rc_file"
    }; } 2>&1
  )"
  rc="$(cat "$rc_file")"
  rm -f "$rc_file"
  # "1.234" -> 1234. Split on the decimal point rather than using floating
  # point, which the shell has none of.
  secs="${elapsed%%.*}"
  ms="${elapsed##*.}"
  # bash 5.3 rounds a fraction of .9995 to .9999 up to "1000" without carrying
  # into the seconds, and prints that first digit as ':', one past '9': 2.9997s
  # reads "2.:00". It is the next whole second.
  if [[ "$ms" == ":00" && "$secs" =~ ^[0-9]+$ ]]; then
    secs=$((10#$secs + 1))
    ms=000
  fi
  if [[ ! "$secs" =~ ^[0-9]+$ ]] || [[ ! "$ms" =~ ^[0-9]{3}$ ]]; then
    printf 'CLOCK_UNUSABLE %s' "$elapsed"
    return 1
  fi
  printf '%s %s' "$rc" "$((10#$secs * 1000 + 10#$ms))"
}

# ---------------------------------------------------------------------------
# The runner factor: how many times slower than the reference a process starts
# on this machine, in percent and never below 100. A shared CI runner can be
# three times slower than the one before it, with the same code. Past
# CALIBRATION_CAP_PCT a machine is too slow to judge anything on.
# ---------------------------------------------------------------------------
CALIBRATION_SPAWNS=30
CALIBRATION_CAP_PCT=400

# _too_slow_to_judge <percent>: this runner is past the cap.
_too_slow_to_judge() { [[ "$1" -gt "$CALIBRATION_CAP_PCT" ]]; }

# _write_calibration_workload <file>: starts as many bash as its argument
# says, each running one command substitution. A file, so that it runs in a
# `bash` from PATH as the timed commands do.
_write_calibration_workload() {
  CALIBRATION_WORKLOAD="$1"
  cat >"$CALIBRATION_WORKLOAD" <<'WORKLOAD'
i=0
while [ "$i" -lt "$1" ]; do
  bash --noprofile --norc -c 'x=$(printf ok)' || exit 1
  i=$((i + 1))
done
WORKLOAD
}

# _runner_pct <calibration ms> <reference us per start>
_runner_pct() {
  local pct=$(($1 * 1000 / CALIBRATION_SPAWNS * 100 / $2))
  printf '%s' "$((pct < 100 ? 100 : pct))"
}

# _pct_text 250 -> "2.50x"
_pct_text() { printf '%d.%02dx' "$(($1 / 100))" "$(($1 % 100))"; }

# _median <n...> — read the sorted list line by line rather than
# word-splitting a command substitution: mapfile is bash 4, and macOS ships
# bash 3.2.
_median() {
  local sorted=() _t
  while IFS= read -r _t; do
    sorted+=("$_t")
  done < <(printf '%s\n' "$@" | sort -n)
  printf '%s' "${sorted[$(($# / 2))]}"
}
