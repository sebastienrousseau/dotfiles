#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# benches/zsh-bench.sh wraps romkatv/zsh-bench for the perf-baseline gate:
# it reduces `zsh-bench --raw` output to medians, compares them with a
# baseline (percentage AND absolute floor), and runs zsh-bench only from a
# tarball whose SHA-256 matches the pin. No case reaches the network: curl
# is a stub.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BENCH="${ZSH_BENCH_WRAPPER:-$REPO_ROOT/benches/zsh-bench.sh}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

summarize() { printf '%b' "$1" | bash "$BENCH" summarize; }
json_get() { python3 -c 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1]))' "$1"; }

# ── summarize ───────────────────────────────────────────────────────────
test_start "summarize_takes_the_median_of_raw_iterations"
out="$(summarize 'creates_tty=( 0 0 0 )\nfirst_prompt_lag_ms=( 30.5 10.25 20.0 )\nfirst_command_lag_ms=( 5 9 7 6 )\n')"
assert_equals "20.0" "$(json_get first_prompt_lag_ms <<<"$out")" "odd count: the middle value"
assert_equals "6.5" "$(json_get first_command_lag_ms <<<"$out")" "even count: the mean of the two middle values"
assert_equals "3" "$(json_get iters <<<"$out")" "iterations counted"
assert_equals "None" "$(json_get creates_tty <<<"$out")" "non-latency fields are not reported"

test_start "summarize_gives_each_median_its_95_percent_interval"
out="$(summarize 'first_prompt_lag_ms=( 16 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 )\n')"
assert_equals "[4.0, 13.0]" "$(json_get first_prompt_lag_ms_ci95 <<<"$out")" "ranks 4 and 13 of 16"
out="$(summarize 'first_prompt_lag_ms=( 7 5 )\n')"
assert_equals "[5.0, 7.0]" "$(json_get first_prompt_lag_ms_ci95 <<<"$out")" "with few runs, all of them"

# ── compare ─────────────────────────────────────────────────────────────
printf '{"first_prompt_lag_ms": 100, "first_command_lag_ms": 40}\n' >"$WORK/base.json"
compare() {
  printf '%s\n' "$1" >"$WORK/cur.json"
  RC=0
  OUT="$(bash "$BENCH" compare "$WORK/cur.json" "$WORK/base.json" 2>&1)" || RC=$?
}

test_start "compare_passes_within_the_threshold"
compare '{"first_prompt_lag_ms": 124, "first_command_lag_ms": 54}'
assert_equals "0" "$RC" "+24% prompt, +14 ms command: within limits"

test_start "compare_fails_beyond_percentage_and_floor"
compare '{"first_prompt_lag_ms": 126, "first_command_lag_ms": 40}'
assert_equals "1" "$RC" "+26% and +26 ms on first-prompt lag fails"
assert_contains "FAIL first_prompt_lag_ms" "$OUT" "and names the metric"

test_start "compare_floor_absorbs_jitter_on_small_numbers"
compare '{"first_prompt_lag_ms": 100, "first_command_lag_ms": 54}'
assert_equals "0" "$RC" "+35% but only +14 ms is under the 15 ms floor"
compare '{"first_prompt_lag_ms": 100, "first_command_lag_ms": 56}'
assert_equals "1" "$RC" "+16 ms and +40% fails"

test_start "compare_fails_when_a_gated_metric_is_missing"
compare '{"first_prompt_lag_ms": 90}'
assert_equals "1" "$RC" "a missing measurement is not a pass"

# ── limit ───────────────────────────────────────────────────────────────
limit() {
  printf '%s\n' "$1" >"$WORK/cur.json"
  RC=0
  OUT="$(bash "$BENCH" limit "$WORK/cur.json" 2>&1)" || RC=$?
}

test_start "limit_holds_the_absolute_targets"
limit '{"first_prompt_lag_ms": 50, "command_lag_ms": 10}'
assert_equals "0" "$RC" "at the targets"
limit '{"first_prompt_lag_ms": 50.2, "command_lag_ms": 1}'
assert_equals "1" "$RC" "a first prompt above 50 ms fails"
assert_contains "FAIL first_prompt_lag_ms: 50.2 ms (target 50 ms, here 50 at 1x)" "$OUT" "and says by how much"
limit '{"first_prompt_lag_ms": 20, "command_lag_ms": 10.2}'
assert_equals "1" "$RC" "so does a command above 10 ms"
limit '{"first_prompt_lag_ms": 99, "command_lag_ms": 19, "runner": 2}'
assert_equals "0" "$RC" "a runner half as fast gets twice the time"
limit '{"first_prompt_lag_ms": 101, "command_lag_ms": 19, "runner": 2}'
assert_equals "1" "$RC" "and no more"
limit '{"first_prompt_lag_ms": 45, "command_lag_ms": 5, "runner": 0.5}'
assert_equals "0" "$RC" "a faster one keeps the targets"
limit '{"first_prompt_lag_ms": 1, "command_lag_ms": 1, "runner": 4.1}'
assert_equals "1" "$RC" "above four times nothing is judged"
assert_contains "too slow to judge" "$OUT" "and it says so"
limit '{"first_prompt_lag_ms": 20}'
assert_equals "1" "$RC" "a missing measurement is not a pass"
RC=0
bash "$BENCH" limit "$WORK/none.json" 2>/dev/null || RC=$?
assert_equals "2" "$RC" "no file to read is a usage error"

test_start "compare_threshold_is_configurable"
printf '{"first_prompt_lag_ms": 112, "first_command_lag_ms": 40}\n' >"$WORK/cur.json"
RC=0
ZSH_BENCH_REGRESSION_PCT=10 ZSH_BENCH_MIN_DELTA_MS=5 bash "$BENCH" compare "$WORK/cur.json" "$WORK/base.json" >/dev/null 2>&1 || RC=$?
assert_equals "1" "$RC" "+12% fails a 10% / 5 ms gate"

# ── fetch: pinned checksum ──────────────────────────────────────────────
test_start "fetch_refuses_a_tarball_that_does_not_match_the_pin"
mkdir -p "$WORK/stubs" "$WORK/evil/zsh-bench-x"
printf '#!/bin/sh\necho pwned\n' >"$WORK/evil/zsh-bench-x/zsh-bench"
tar -czf "$WORK/evil.tar.gz" -C "$WORK/evil" zsh-bench-x
cat >"$WORK/stubs/curl" <<STUB
#!/bin/sh
while [ \$# -gt 0 ]; do [ "\$1" = -o ] && { cp "$WORK/evil.tar.gz" "\$2"; exit 0; }; shift; done
exit 22
STUB
chmod +x "$WORK/stubs/curl"
RC=0
OUT="$(PATH="$WORK/stubs:$PATH" XDG_CACHE_HOME="$WORK/cache" bash "$BENCH" fetch 2>&1)" || RC=$?
assert_equals "1" "$RC" "fetch fails"
assert_contains "checksum mismatch" "$OUT" "and says why"
# The refusal names the commit the wrapper pins.
assert_equals "" "$(find "$WORK/cache" -name 'zsh-bench-*' -o -name 'download.*' 2>/dev/null)" \
  "nothing unverified is left in the cache"

commit="${OUT##*checksum mismatch for zsh-bench }"
commit="${commit%%;*}"
pin="${OUT##*, not }"
pin="${pin%%)*}"
# fetch PATH: with that PATH and an empty cache; sets RC and OUT.
fetch() {
  rm -rf "${WORK:?}/cache"
  RC=0
  OUT="$(PATH="$1" XDG_CACHE_HOME="$WORK/cache" bash "$BENCH" fetch 2>&1)" || RC=$?
}
test_start "fetch_says_when_the_download_fails"
mkdir -p "$WORK/offline"
printf '#!/bin/sh\nexit 22\n' >"$WORK/offline/curl"
chmod +x "${WORK:?}/offline/curl"
fetch "$WORK/offline:$PATH"
assert_equals "1|zsh-bench: download failed" "$RC|$OUT" "with a failure"
assert_equals "" "$(find "$WORK/cache" -type f)" "and leaves nothing behind"

# shasum, which macOS has in place of sha256sum, says here what the pin says:
# so what is in the archive counts.
test_start "fetch_unpacks_an_archive_that_matches_the_pin"
no_sha256sum="$(path_without "$WORK/ns-bin" sha256sum curl shasum)"
printf '#!/bin/sh\n[ "$1 $2" = "-a 256" ] && echo "%s  $3"\n' "$pin" >"$WORK/stubs/shasum"
chmod +x "${WORK:?}/stubs/shasum"
fetch "$WORK/stubs:$no_sha256sum"
assert_equals "1|zsh-bench: zsh-bench not found in the verified archive" "$RC|$OUT" "one without zsh-bench fails"
mv "$WORK/evil/zsh-bench-x" "$WORK/evil/zsh-bench-$commit"
chmod +x "${WORK:?}/evil/zsh-bench-$commit/zsh-bench"
tar -czf "$WORK/evil.tar.gz" -C "$WORK/evil" "zsh-bench-$commit"
fetch "$WORK/stubs:$no_sha256sum"
assert_equals "0|$WORK/cache/dotfiles/zsh-bench/zsh-bench-$commit" "$RC|$OUT" "one with it is where it says"
assert_equals "" "$(find "$WORK/cache" -name 'download.*')" "without the archive"

# ── run: zsh-bench under a zsh SHELL and a deadline ────────────────────
# A fake zsh-bench stands in at the verified cache path, so fetch returns
# it without the network. FAKE_MODE=hang models the CI failure: the
# benchmarked shell never reads its input and zsh-bench waits forever.
fake_dir="$WORK/runcache/dotfiles/zsh-bench/zsh-bench-$commit"
mkdir -p "$fake_dir"
cat >"$fake_dir/zsh-bench" <<'FAKE'
printf '%s\n' "$SHELL" >"$FAKE_SHELL_LOG"
[ "${FAKE_MODE:-}" = hang ] && sleep 60
[ -z "${FAKE_STATUS:-}" ] || exit "$FAKE_STATUS"
printf 'first_prompt_lag_ms=( 30 10 20 )\nfirst_command_lag_ms=( 5 9 7 )\n'
FAKE
chmod +x "$fake_dir/zsh-bench"
# The timeout diagnostic starts this HOME's zsh -li in a pty.
mkdir -p "$WORK/home"
printf 'PS1="probe> "\nprint -r -- "RC-""LOADED"\n' >"$WORK/home/.zshrc"
# run_bench PATH: one benchmark run with PATH; sets RC and OUT.
run_bench() {
  RC=0
  OUT="$(env -u ZDOTDIR PATH="$1" HOME="$WORK/home" SHELL=/bin/bash XDG_CACHE_HOME="$WORK/runcache" FAKE_SHELL_LOG="$WORK/shell.log" \
    bash "$BENCH" run --iters 3 2>&1)" || RC=$?
}

# Both with and without timeout(1), which macOS before 27 does not ship:
# the deadline holds either way.
NO_TIMEOUT_PATH="$(path_without "$WORK/nt-bin" timeout gtimeout)"
if command -v zsh >/dev/null 2>&1; then
  for case in "with_timeout_binary:$PATH" "without_timeout_binary:$NO_TIMEOUT_PATH"; do
    label="${case%%:*}"
    test_start "run_hands_zsh_bench_a_zsh_SHELL_$label"
    run_bench "${case#*:}"
    assert_equals "0" "$RC" "run succeeds"
    assert_equals "$(PATH="${case#*:}" command -v zsh)" "$(cat "$WORK/shell.log")" \
      "script(1) runs zsh-bench's zsh-syntax -c command through \$SHELL, so it must be zsh"
    assert_equals "20.0" "$(json_get first_prompt_lag_ms <<<"$OUT")" "and the medians come through"

    test_start "run_fails_loudly_when_zsh_bench_hangs_$label"
    started=$SECONDS
    FAKE_MODE=hang ZSH_BENCH_TIMEOUT=2 run_bench "${case#*:}"
    assert_equals "1" "$RC" "a hung zsh-bench is a failure"
    assert_contains "timed out after 2s" "$OUT" "that says why"
    assert_true "[ $((SECONDS - started)) -lt 45 ]" "within the deadline (plus the probe), not the job timeout"
    if command -v script >/dev/null 2>&1; then
      assert_contains "RC-LOADED" "$OUT" "and shows what the pty shell printed"
      assert_contains "ZB-PROBE-ALIVE" "$OUT" "including whether it ran typed input"
    fi
  done
  test_start "run_fails_when_zsh_bench_does"
  FAKE_STATUS=3 run_bench "$PATH"
  assert_equals "1" "$RC" "it did not measure"
  assert_contains "zsh-bench failed (exit 3)" "$OUT" "and says so"

  # script(1) of macOS takes the command as words, and has no -V.
  test_start "the_probe_uses_the_script_of_macos"
  mkdir -p "$WORK/mac"
  printf '#!/bin/sh\n[ "$1" != -V ] || exit 1\nout="$2"; shift 2; echo "typed for: $*" >"$out"\n' >"$WORK/mac/script"
  printf '#!/bin/sh\n' >"$WORK/mac/sleep"
  chmod +x "${WORK:?}/mac/script" "${WORK:?}/mac/sleep"
  FAKE_STATUS=124 run_bench "$WORK/mac:$PATH"
  assert_contains "typed for: $(command -v zsh) -li" "$OUT" "the shell and its option"
fi

test_start "an_unknown_command_shows_the_usage"
RC=0
OUT="$(bash "$BENCH" nonsense 2>&1)" || RC=$?
assert_equals "2" "$RC" "with status 2"
assert_contains "{fetch|run [--iters N]" "$OUT" "every command is in it"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
