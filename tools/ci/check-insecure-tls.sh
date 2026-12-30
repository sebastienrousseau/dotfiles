#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-insecure-tls.sh — block `curl -k` / `curl --insecure` /
# `wget --no-check-certificate` patterns from landing.
#
# Invoked as a pre-commit local hook (no filename args; scans the repo).
# Extracted from `config/pre-commit-config.yaml` under #866 so the line
# is yamllint-clean and the matcher can be tested in isolation.
#
# Matcher uses awk for proper tokenization (the previous inline grep
# regex false-positive'd `-k` inside package names like `-keyring`).
# =============================================================================

set -euo pipefail

ROOT="${1:-.}"

# Awk body intentionally lives in a variable. The $i / $NF / FILENAME /
# NR references inside are awk's own field/record variables — NOT shell
# variables — so the whole body must stay literal (single-quoted). The
# SC2016 suppression is the canonical signal to readers + linters that
# this is intentional.
# shellcheck disable=SC2016
AWK_BODY='
  # Each input line tokenized on whitespace. Flag if the line uses
  # curl/wget and a known insecure flag appears as a standalone token.
  {
    has_curl = 0; has_wget = 0
    bad = ""
    for (i = 1; i <= NF; i++) {
      tok = $i
      if (tok == "curl") has_curl = 1
      if (tok == "wget") has_wget = 1
      # -k alone or inside a short-flag cluster (-sk, -fsSLk).
      if (has_curl && (tok ~ /^-[A-Za-z]*k[A-Za-z]*$/ || tok == "--insecure" || tok ~ /^--insecure=/)) {
        bad = tok
      }
      if (has_wget && (tok == "--no-check-certificate" || tok ~ /^--no-check-certificate=/)) {
        bad = tok
      }
    }
    if (bad != "") printf "%s:%d:%s\n", FILENAME, NR, bad
  }
'

# incomplete <tool>: files were left unread, and that is never a pass.
incomplete() {
  echo "ERROR: $1 failed, so the TLS check is not complete." >&2
  exit 2
}

# No curl or wget anywhere makes grep exit 1: that is a clean tree.
files="$(grep -rl \
  --include='*.sh' --include='*.bash' --include='*.zsh' --include='*.tmpl' \
  --exclude-dir='.git' \
  --exclude-dir='tests' \
  --exclude='check-insecure-tls.sh' \
  -E '\b(curl|wget)\b' \
  "$ROOT")" || [[ $? -eq 1 ]] || incomplete grep
matches="$(while IFS= read -r file; do
  [[ -z "$file" ]] || awk "$AWK_BODY" "$file" || exit 2
done <<<"$files")" || incomplete awk

if [[ -n "$matches" ]]; then
  echo "ERROR: Insecure TLS patterns found." >&2
  echo "$matches" >&2
  echo "Remove the flag or, if absolutely required, pin the cert and document the why." >&2
  exit 1
fi
