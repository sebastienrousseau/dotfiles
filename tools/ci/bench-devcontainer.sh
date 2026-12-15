#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Measure cold devcontainer / quick-test boot time against a budget (P1.45).
set -euo pipefail

BUDGET_SEC=180
CMD="make test-quick"

usage() {
  printf 'Usage: %s [--budget-sec SEC] [--cmd "make test-quick"]\n' "$(basename "$0")"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --budget-sec)
      BUDGET_SEC="${2:-180}"
      shift 2
      ;;
    --cmd)
      CMD="${2:-make test-quick}"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'bench-devcontainer: unknown option: %s\n' "$1" >&2
      exit 2
      ;;
  esac
done

t0="$(date +%s)"
bash -c "$CMD"
t1="$(date +%s)"
elapsed=$((t1 - t0))
printf 'bench-devcontainer: elapsed=%ds budget=%ds\n' "$elapsed" "$BUDGET_SEC"
if ((BUDGET_SEC > 0 && elapsed > BUDGET_SEC)); then
  printf 'bench-devcontainer: FAIL (%ds > %ds)\n' "$elapsed" "$BUDGET_SEC" >&2
  exit 1
fi
