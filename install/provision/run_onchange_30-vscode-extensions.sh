#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

if ! command -v code >/dev/null 2>&1; then
  echo "VS Code not found in PATH; skipping extensions."
  exit 0
fi

EXT_FILE="${HOME}/.config/vscode/extensions.txt"
if [[ ! -f "${EXT_FILE}" ]]; then
  echo "No VS Code extensions list found at ${EXT_FILE}."
  exit 0
fi

extensions=()
while IFS= read -r line; do
  extensions+=("$line")
done < <(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "${EXT_FILE}" || true)
if [[ ${#extensions[@]} -eq 0 ]]; then
  echo "No VS Code extensions configured."
  exit 0
fi

# start_missing EXT...: install those code does not list, each in the
# background; sets pids and missing.
start_missing() {
  local ext installed
  installed="$(code --list-extensions || true)"
  pids=() missing=()
  for ext in "$@"; do
    if ! grep -Fqx -- "${ext}" <<<"${installed}"; then
      echo "Installing extension: ${ext}"
      code --install-extension "${ext}" --force &
      pids+=("$!")
      missing+=("${ext}")
    fi
  done
}

# wait_missing: name each one that failed; false when one did.
wait_missing() {
  local i failed=0
  for ((i = 0; i < ${#pids[@]}; i++)); do
    wait "${pids[i]}" || {
      echo "Not installed: ${missing[i]}" >&2
      failed=1
    }
  done
  return "$failed"
}

start_missing "${extensions[@]}"
# A failure fails the run, so chezmoi runs this again on the next apply.
wait_missing || exit 1
echo "VS Code extensions installation complete."
