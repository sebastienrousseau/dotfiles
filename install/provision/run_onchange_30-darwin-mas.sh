#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  exit 0
fi

if ! command -v mas >/dev/null 2>&1; then
  echo "mas not installed; skipping Mac App Store apps."
  exit 0
fi

APPS_FILE="${HOME}/.config/mas/masapps.txt"
if [[ ! -f "${APPS_FILE}" ]]; then
  echo "No MAS app list found at ${APPS_FILE}."
  exit 0
fi

entries=()
while IFS= read -r line; do
  entries+=("$line")
done < <(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "${APPS_FILE}" || true)
if [[ ${#entries[@]} -eq 0 ]]; then
  echo "No MAS apps configured."
  exit 0
fi

_install_mas_entries() {
  local entry app_id
  for entry in "$@"; do
    app_id="$(awk '{print $NF}' <<<"${entry}")"
    if [[ "${app_id}" =~ ^[0-9]+$ ]]; then
      # mas 5 cannot tell whether an account is signed in: a failure may be that.
      mas install "${app_id}" ||
        echo "Not installed: ${entry} (is an Apple Account signed in to the App Store?)"
    else
      echo "Skipping invalid MAS entry: ${entry}"
    fi
  done
}

_install_mas_entries "${entries[@]}"
