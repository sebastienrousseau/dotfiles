#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# publish-release.sh <tag> <notes-file>   fill a draft release with every file
# publish-release.sh --publish <tag>      check that draft, then make it public
#
# A published release cannot be changed when GitHub's immutable releases are
# on, so every file goes on while the release is a draft, which only
# maintainers see. GitHub starts no workflow for a draft: this script starts
# them on the tag, and waits. Any failure leaves the draft as it is; run the
# same command again to refill it.
# =============================================================================
set -euo pipefail

REPO="${DOTFILES_RELEASE_REPO:-sebastienrousseau/dotfiles}"
POLL="${DOTFILES_RELEASE_POLL:-20}"         # seconds between looks at a run
TIMEOUT="${DOTFILES_RELEASE_TIMEOUT:-3600}" # seconds before giving up on one
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  echo "usage: publish-release.sh <tag> <notes-file> | --publish <tag>" >&2
  exit 2
}

die() {
  echo "publish-release: $*" >&2
  exit 1
}

# release_state <tag>: draft, published, or none.
release_state() {
  local draft
  draft="$(gh release view "$1" --repo "$REPO" --json isDraft --jq .isDraft 2>/dev/null)" || draft=none
  case "$draft" in
    none) echo none ;;
    true) echo draft ;;
    *) echo published ;;
  esac
}

# newest_run <workflow>: the id of its latest manual run, 0 if there is none.
newest_run() {
  gh run list --repo "$REPO" --workflow "$1" --event workflow_dispatch --limit 1 \
    --json databaseId --jq '.[0].databaseId // 0'
}

# start <workflow> <tag>: run it on the tag and print the new run's id.
start() {
  local before now waited=0
  before="$(newest_run "$1")"
  gh workflow run "$1" --repo "$REPO" --ref "$2" -f release_tag="$2" -f dry_run=false >/dev/null
  while ((waited <= 120)); do
    now="$(newest_run "$1")" || now="$before"
    if [[ "$now" != "$before" ]]; then
      echo "$now"
      return 0
    fi
    sleep "$POLL"
    waited=$((waited + POLL + 1))
  done
  die "$1 did not start"
}

# finish <workflow> <run-id>: wait for the run, and fail unless it succeeded.
finish() {
  local result deadline=$((SECONDS + TIMEOUT))
  while ((SECONDS < deadline)); do
    # A failed request is not a failed run: look again.
    result="$(gh run view "$2" --repo "$REPO" --json status,conclusion \
      --jq '"\(.status) \(.conclusion)"' 2>/dev/null)" || result=""
    case "$result" in
      "completed success")
        echo "  done: $1"
        return 0
        ;;
      completed*) die "$1 ended with '${result#completed }' (run $2); the draft is not published" ;;
    esac
    sleep "$POLL"
  done
  die "$1 did not finish in $TIMEOUT s (run $2); the draft is not published"
}

# proved: every command that changes something has its proof. The list that
# tools/ci/check-proof-coverage.py keeps of the others is empty, or not there.
proved() {
  local count
  count="$(grep -c '^command: ' "$ROOT/proofs/OPEN.txt" 2>/dev/null)" || count=0
  [[ "$count" == 0 ]] || die "$count commands have no proof of their own yet: proofs/OPEN.txt"
}

# programs_pinned: the release names a file of each program and part that has a
# repository of its own, at its own version (docs/operations/RELEASE_PIPELINE.md).
programs_pinned() {
  python3 "$ROOT/tools/release/pin-programs.py" --release ||
    die "release the programs first, then write their files with tools/release/pin-programs.py --version X.Y.Z"
  python3 "$ROOT/tools/release/pin-parts.py" --release ||
    die "release the parts first, then write their files with tools/release/pin-parts.py --version X.Y.Z"
}

# uncovered <tag>: the release's files that its signed manifest does not list.
uncovered() {
  local dir rc=0
  dir="$(mktemp -d)"
  gh release download "$1" --repo "$REPO" --pattern ALL_SHA256SUMS --dir "$dir" >/dev/null || rc=1
  if [[ $rc -eq 0 ]]; then
    gh release view "$1" --repo "$REPO" --json assets --jq '.assets[].name' |
      awk 'NR == FNR { listed[$2] = 1; next } !/^(ALL_)?SHA256SUMS/ && !($0 in listed)' \
        "$dir/ALL_SHA256SUMS" - || rc=1
  fi
  rm -rf "${dir:?}"
  return "$rc"
}

check_notes() { python3 "$ROOT/tools/ci/check-release-notes.py" "$1" --repo "$REPO" --fix; }

fill() {
  local tag="$1" notes="$2" package manual security
  case "$(release_state "$tag")" in
    published) die "$tag is already published" ;;
    none)
      gh release create "$tag" --repo "$REPO" --draft --verify-tag \
        --title "dotfiles ${tag#v}" --notes-file "$notes" >/dev/null
      ;;
    draft) gh release edit "$tag" --repo "$REPO" --notes-file "$notes" >/dev/null ;;
  esac
  echo "Filling the draft of $tag"
  package="$(start release-package-dot.yml "$tag")"
  manual="$(start manual-publish.yml "$tag")"
  finish release-package-dot.yml "$package"
  finish manual-publish.yml "$manual"
  # The signed manifest lists every file, so it comes last.
  security="$(start security-release.yml "$tag")"
  finish security-release.yml "$security"
  check_notes "$tag"
  echo "The draft is complete. To publish: tools/release/publish-release.sh --publish $tag"
}

publish() {
  local tag="$1" missing
  [[ "$(release_state "$tag")" == draft ]] || die "$tag has no draft release"
  missing="$(uncovered "$tag")" || die "$tag has no signed manifest; fill the draft first"
  [[ -z "$missing" ]] || die "not in the signed manifest: ${missing//$'\n'/, }"
  check_notes "$tag"
  gh release edit "$tag" --repo "$REPO" --draft=false --latest >/dev/null
  echo "Published $tag. Immutable: $(gh release view "$tag" --repo "$REPO" --json isImmutable --jq .isImmutable)"
}

main() {
  local tag_pattern='^v[0-9]+\.[0-9]+\.[0-9]+$'
  [[ $# -eq 2 ]] || usage
  proved
  programs_pinned
  if [[ "$1" == --publish ]]; then
    [[ "$2" =~ $tag_pattern ]] || usage
    publish "$2"
    return
  fi
  [[ "$1" =~ $tag_pattern ]] || usage
  [[ -s "$2" ]] || die "no notes in $2"
  fill "$1" "$2"
}

main "$@"
