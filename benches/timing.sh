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
