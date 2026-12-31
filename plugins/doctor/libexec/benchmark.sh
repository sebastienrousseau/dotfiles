#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Shell Performance Benchmark.
##
## Measures shell startup time with per-component profiling. Uses hyperfine
## for statistical accuracy or falls back to basic timing. Tracks history
## for regression detection.
##
## # Usage
## dot doctor perf measure                    # Basic startup timing
## dot doctor perf measure --detailed         # Per-component breakdown
## dot doctor perf measure --profile          # zprof analysis
## dot doctor perf measure --compare          # Compare with history
## dot doctor perf measure --waterfall        # ASCII waterfall chart of component timings
##
## # Dependencies
## - python3: Millisecond timing (required)
## - hyperfine: Statistical benchmarking (optional, falls back to basic)
## - jq: JSON parsing for results (optional)
## - zsh: Target shell (required)
##
## # Metrics
## | Rating | Threshold | Description |
## |--------|-----------|-------------|
## | Excellent | <100ms | Instant response |
## | Good | <200ms | Responsive |
## | Acceptable | <500ms | Noticeable delay |
## | Slow | >500ms | Optimization needed |
##
## # Platform Notes
## - macOS: Full support
## - Linux: Full support
## - WSL: May show higher times due to filesystem overhead
##
## # Output Files
## Benchmarks saved to ~/.local/share/dotfiles/benchmarks/
##
## # Idempotency
## Safe to run repeatedly. Creates timestamped history files.

set -euo pipefail

_cleanup_files=()
trap 'set +u; rm -f "${_cleanup_files[@]}" 2>/dev/null; set -u' EXIT

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/log.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
export DOT_COMMAND="benchmark"

BENCHMARK_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/benchmarks"

usage() {
  cat <<'EOF'
Usage: dot doctor perf measure [--detailed] [--profile] [--compare] [--waterfall]

Options:
  -d, --detailed    Show per-component timing before the benchmark
  -p, --profile     Run zsh zprof analysis
  -c, --compare     Compare recent benchmark history
  -w, --waterfall   Show an ASCII component waterfall
  -h, --help        Show this help
EOF
}

# Parse arguments
DETAILED=false
PROFILE=false
COMPARE=false
WATERFALL=false
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --detailed | -d)
        DETAILED=true
        shift
        ;;
      --profile | -p)
        PROFILE=true
        shift
        ;;
      --compare | -c)
        COMPARE=true
        shift
        ;;
      --waterfall | -w)
        WATERFALL=true
        shift
        ;;
      --help | -h)
        usage
        exit 0
        ;;
      *)
        printf 'Unknown option: %s\n' "$1" >&2
        usage >&2
        exit 2
        ;;
    esac
  done
}
parse_args "$@"

ui_init
GREEN="${GREEN:-}"
YELLOW="${YELLOW:-}"
RED="${RED:-}"
NC="${NC:-}"

print_header() {
  echo ""
  ui_dot_banner "Diagnostics"
  ui_header "Shell Performance Benchmark"
  echo ""
}

# Basic timing function
time_command() {
  local start end
  start=$(python3 -c 'import time; print(int(time.time() * 1000))')
  eval "$1" >/dev/null 2>&1
  end=$(python3 -c 'import time; print(int(time.time() * 1000))')
  echo $((end - start))
}

# Per-component profiling using zprof
run_zsh_profile() {
  ui_header "Zsh profiler (zprof)"
  echo ""

  zsh -c '
    zmodload zsh/zprof
# shellcheck disable=SC1091
    source ~/.zshenv 2>/dev/null
# shellcheck disable=SC1091
    source ~/.config/zsh/.zshrc 2>/dev/null
    zprof
  ' 2>/dev/null | head -30
}

# time_zsh_source <file>: milliseconds zsh takes to start and source <file>,
# a path under the home folder.
time_zsh_source() {
  time_command "zsh -c 'source ~/$1 2>/dev/null; exit'"
}

# time_tool_init <tool>: milliseconds its shell hook takes to print.
time_tool_init() {
  case "$1" in
    fzf) time_command "true" ;; # FZF sourced from file
    direnv) time_command "direnv hook zsh >/dev/null" ;;
    *) time_command "$1 init zsh >/dev/null" ;;
  esac
}

# The tools whose shell hooks are timed, when installed.
INIT_TOOLS=(starship atuin zoxide fzf direnv)

# Benchmark individual components
benchmark_components() {
  local tool
  ui_header "Per-Component Timing"
  echo ""
  printf "%-35s %8s\n" "Component" "Time (ms)"
  echo "───────────────────────────────────────────────"

  print_component "zshenv (bootloader)" "$(time_zsh_source '.zshenv')"
  print_component "rc.d/30-options.zsh" \
    "$(time_zsh_source '.config/zsh/rc.d/30-options.zsh' 2>/dev/null || echo "N/A")"
  print_component "rc.d/20-zinit.zsh (plugins)" \
    "$(time_zsh_source '.config/zsh/rc.d/20-zinit.zsh' 2>/dev/null || echo "N/A")"
  for tool in "${INIT_TOOLS[@]}"; do
    if command -v "$tool" >/dev/null 2>&1; then
      print_component "$tool init" "$(time_tool_init "$tool")"
    fi
  done

  echo "───────────────────────────────────────────────"
}

# print_component <name> <milliseconds>
print_component() {
  printf "%-35s %8s\n" "$1" "${2}ms"
}

# repeat_glyph <glyph> <count>
repeat_glyph() {
  local out="" i
  for ((i = 0; i < $2; i++)); do out+="$1"; done
  printf '%s' "$out"
}

WATERFALL_WIDTH=30

# print_bar <name> <milliseconds> <total>: one row of the waterfall.
print_bar() {
  local name="$1" ms="$2" total="$3" filled pct done_part rest
  pct=$((ms * 100 / total))
  filled=$((ms * WATERFALL_WIDTH / total))
  done_part="$(repeat_glyph "$_GL_BAR_FILL" "$filled")"
  rest="$(repeat_glyph "$_GL_BAR_EMPTY" "$((WATERFALL_WIDTH - filled))")"
  if [[ "$UI_COLOR" = "1" ]]; then
    done_part="$GREEN$done_part$NORMAL"
    rest="$GRAY$rest$NORMAL"
  fi
  printf "  %-22s %s%s  %4dms (%2d%%)\n" "$name" "$done_part" "$rest" "$ms" "$pct"
}

# Render ASCII waterfall chart from component timings
render_waterfall() {
  local -a names=() times=()
  local tool i total_time=0
  ui_header "Startup Waterfall"
  echo ""

  names+=("zshenv (bootloader)")
  times+=("$(time_zsh_source '.zshenv')")
  names+=("rc.d/30-options.zsh")
  times+=("$(time_zsh_source '.config/zsh/rc.d/30-options.zsh' 2>/dev/null || echo 0)")
  names+=("rc.d/20-zinit (plugins)")
  times+=("$(time_zsh_source '.config/zsh/rc.d/20-zinit.zsh' 2>/dev/null || echo 0)")
  for tool in "${INIT_TOOLS[@]}"; do
    if command -v "$tool" >/dev/null 2>&1; then
      names+=("$tool init")
      times+=("$(time_tool_init "$tool")")
    fi
  done
  for i in "${times[@]}"; do total_time=$((total_time + i)); done

  if [[ "$total_time" -eq 0 ]]; then
    ui_warn "No timing data" "Could not measure components"
    return
  fi

  for i in "${!names[@]}"; do
    print_bar "${names[$i]}" "${times[$i]}" "$total_time"
  done
  echo "  ──────────────────────────────────────────────────────────"
  printf "  %-22s %*s  %4dms\n" "Total" "$WATERFALL_WIDTH" "" "$total_time"
  echo ""
}

# report <ui-function> <label> <text> <plain-line>: the ui row on a terminal,
# the plain line elsewhere.
report() {
  if [[ "$UI_ENABLED" = "1" ]]; then
    "$1" "$2" "$3"
  else
    printf '%b\n' "$4"
  fi
}

# The average of five starts, for hosts without hyperfine.
run_basic_timing() {
  local t sum=0
  report ui_warn "hyperfine" "not installed, using basic timing" \
    "${YELLOW}hyperfine not installed. Using basic timing.${NC}"
  for _ in {1..5}; do
    t="$(time_command "zsh -i -c exit")"
    sum=$((sum + t))
  done
  report ui_ok "Average startup time" "$((sum / 5))ms" \
    "\n${GREEN}Average startup time: $((sum / 5))ms${NC}"
}

# stat_ms <export.json> <mean|min|max>: that statistic in milliseconds.
# hyperfine 2.x moved them under summary.time_wall_clock; 1.x keeps them on
# the result itself.
stat_ms() {
  jq "(.results[0] | .summary.time_wall_clock // .).$2 * 1000 | floor" "$1"
}

# rate_startup <mean-ms>
rate_startup() {
  if [[ $1 -lt 100 ]]; then
    report ui_ok "Performance" "Excellent (<100ms)" "\n${GREEN}⚡ Excellent (<100ms)${NC}"
  elif [[ $1 -lt 200 ]]; then
    report ui_ok "Performance" "Good (<200ms)" "\n${GREEN}✓ Good (<200ms)${NC}"
  elif [[ $1 -lt 500 ]]; then
    report ui_warn "Performance" "Acceptable (<500ms)" "\n${YELLOW}⚠ Acceptable (<500ms)${NC}"
  else
    report ui_err "Performance" "Slow (>500ms)" "\n${RED}✗ Slow (>500ms) - optimization needed${NC}"
  fi
}

# record_results <export.json>: print, rate, and keep a timestamped copy.
record_results() {
  local mean_ms min_ms max_ms
  mean_ms=$(stat_ms "$1" mean)
  min_ms=$(stat_ms "$1" min)
  max_ms=$(stat_ms "$1" max)

  echo ""
  ui_header "Results"
  report ui_kv "Mean:" "${mean_ms}ms" "  Mean: ${mean_ms}ms"
  report ui_kv "Min:" "${min_ms}ms" "  Min:  ${min_ms}ms"
  report ui_kv "Max:" "${max_ms}ms" "  Max:  ${max_ms}ms"
  rate_startup "$mean_ms"

  cp "$1" "$BENCHMARK_DIR/$(date +%Y%m%d_%H%M%S).json"
  dot_log info "benchmark_complete" "mean_ms=$mean_ms" "min_ms=$min_ms" "max_ms=$max_ms"
  dot_metric "shell_startup_mean" "$mean_ms" "ms"
}

# A zsh that stops at once is quick: refuse to time one that fails.
require_zsh_starts() {
  local rc=0
  zsh -i -c 'exit 0' </dev/null >/dev/null 2>&1 || rc=$?
  [[ "$rc" == 0 ]] && return 0
  ui_err "zsh startup" "zsh -i exits with $rc, so there is nothing to time"
  return 1
}

# Run hyperfine benchmark
run_hyperfine() {
  require_zsh_starts
  local latest="$BENCHMARK_DIR/latest.json"
  if ! command -v hyperfine >/dev/null 2>&1; then
    run_basic_timing
    return
  fi

  echo ""
  ui_header "Running hyperfine benchmark"
  echo ""
  mkdir -p "$BENCHMARK_DIR"
  local -a style=()
  ui_motion_ok || style=(--style basic)
  hyperfine --warmup 3 --runs 10 --shell=none ${style[@]+"${style[@]}"} \
    --export-json "$latest" \
    "zsh -i -c 'exit 0'"

  if [[ -f "$latest" ]]; then
    record_results "$latest"
  fi
}

# Compare with previous benchmarks
compare_benchmarks() {
  ui_header "Benchmark History"
  echo ""

  local files
  files=$(find "$BENCHMARK_DIR" -name "*.json" -type f 2>/dev/null | sort -r | head -10) || files=""

  if [[ -z "$files" ]]; then
    echo "No benchmark history found."
    return
  fi

  printf "%-20s %10s %10s %10s\n" "Date" "Mean" "Min" "Max"
  echo "────────────────────────────────────────────────"

  for f in $files; do
    local basename
    basename=$(basename "$f" .json)
    if [[ "$basename" == "latest" ]]; then continue; fi

    local mean min max
    mean=$(stat_ms "$f" mean 2>/dev/null || echo "N/A")
    min=$(stat_ms "$f" min 2>/dev/null || echo "N/A")
    max=$(stat_ms "$f" max 2>/dev/null || echo "N/A")

    printf "%-20s %10sms %10sms %10sms\n" "$basename" "$mean" "$min" "$max"
  done
}

# Main execution
print_header

if $PROFILE; then
  run_zsh_profile
elif $COMPARE; then
  compare_benchmarks
elif $WATERFALL; then
  render_waterfall
elif $DETAILED; then
  benchmark_components
  echo ""
  run_hyperfine
else
  run_hyperfine
fi

print_tips() {
  if [[ "$UI_ENABLED" = "1" ]]; then
    echo ""
    ui_info "Tip" "dot doctor perf measure --detailed"
    ui_info "Tip" "dot doctor perf measure --profile"
    ui_info "Tip" "dot doctor perf measure --waterfall"
  else
    printf '%b\n' "\nTip: Run 'dot doctor perf measure --detailed' for per-component timing"
    printf '%b\n' "     Run 'dot doctor perf measure --profile' for zprof analysis"
    printf '%b\n' "     Run 'dot doctor perf measure --waterfall' for ASCII waterfall chart"
  fi
  printf '%b\n' "     Run 'dot doctor perf measure --compare' for history\n"
}
print_tips
