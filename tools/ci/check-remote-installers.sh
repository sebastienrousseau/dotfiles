#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau

set -euo pipefail

# require_rg: ripgrep does the scanning; without it every check would pass.
require_rg() {
  command -v rg >/dev/null 2>&1 && return 0
  printf 'check-remote-installers: ripgrep (rg) is required\n' >&2
  exit 2
}
require_rg

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
manifest="$repo_root/security/remote-installers.sha256"
# Globs below are relative to the search root, so search from the repo root.
cd "$repo_root"
failed=0

# Files that can run a download: shell, templates, CI YAML and Dockerfiles.
# --hidden reaches .github/ and .devcontainer/. Tests and docs only describe,
# except the Dockerfiles under tests/, which CI builds.
scan_globs=(--hidden --glob '*.sh' --glob '*.tmpl' --glob '*.yml' --glob '*.yaml'
  --glob 'Dockerfile*' --glob '!.git/**' --glob '!tests/**' --glob '!docs/**'
  --glob 'tests/**/Dockerfile*' --glob '!**/tools/ci/check-remote-installers.sh')

# valid_entry <checksum> <url> <extra>: a manifest line is a sha256 and a URL.
valid_entry() {
  [[ "$1" =~ ^[0-9a-f]{64}$ && -n "$2" && -z "$3" ]] && return 0
  printf 'Invalid installer manifest entry: %s %s %s\n' "$1" "$2" "$3" >&2
  return 1
}

# check_uses <url>: every line that names the URL goes through the verifier.
check_uses() {
  local match
  while IFS= read -r match; do
    case "$match" in
      "" | *security/remote-installers.sha256* | *download_verified_script*) ;;
      *)
        printf 'Remote installer bypasses checksum verifier: %s\n' "$match" >&2
        failed=1
        ;;
    esac
  done < <(rg --no-config -n -F "$1" . "${scan_globs[@]}" || true)
}

while read -r checksum url extra; do
  [[ -n "${checksum:-}" && "${checksum:0:1}" != "#" ]] || continue
  if valid_entry "$checksum" "${url:-}" "${extra:-}"; then
    check_uses "$url"
  else
    failed=1
  fi
done <"$manifest"

# check_pins: a literal URL given to the verified downloader must be in the
# manifest, or the downloader refuses it on every machine.
check_pins() {
  local hit
  while IFS= read -r hit; do
    [[ "$hit" != *'$'* ]] || continue
    awk -v url="${hit#*:*:}" '$2 == url { found = 1 } END { exit !found }' "$manifest" && continue
    printf 'Installer URL has no pin in security/remote-installers.sha256: %s\n' "${hit#./}" >&2
    failed=1
  done < <(rg --no-config -n -o --no-heading --with-filename -r '$1' \
    'download_verified_script[[:space:]]+["'"'"']?(https://[^[:space:]"'"'"']+)' . "${scan_globs[@]}" || true)
}
check_pins

# No executable path may hand downloaded bytes to an interpreter: piped
# (`curl | sh`, also after a YAML `run:` or Dockerfile `RUN`), command
# substitution (`sh -c "$(curl`) or process substitution (`bash <(curl`).
lead='^[[:space:]]*((-[[:space:]]*)?run:[[:space:]]*[|>]?[[:space:]]*|RUN[[:space:]]+)?'
pipe="${lead}(curl|wget)[^#|]*\\|[[:space:]]*(sudo[[:space:]]+)?(bash|zsh|sh)([[:space:]]|\$)"
subst='(bash|zsh|sh)[[:space:]]+-c[[:space:]]+["'"'"']?\$\([[:space:]]*(curl|wget)'
procsub='(bash|zsh|sh)[[:space:]]+<\([[:space:]]*(curl|wget)'
if rg --no-config -n -e "$pipe" -e "$subst" -e "$procsub" . "${scan_globs[@]}"; then
  printf 'Direct download-to-shell execution is forbidden.\n' >&2
  failed=1
fi

exit "$failed"
