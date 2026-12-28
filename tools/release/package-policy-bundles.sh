#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Package tracked governance artifacts into a release bundle.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"

# Since v0.2.503 the chezmoi-managed tree (dot_config/…) lives under the
# directory named in .chezmoiroot (defaults/), while .well-known/ and docs/
# stay at the repo root. Bundle paths keep the chezmoi-relative layout.
CHEZMOI_ROOT="$REPO_ROOT"
if [[ -f "$REPO_ROOT/.chezmoiroot" ]]; then
  CHEZMOI_ROOT="$REPO_ROOT/$(tr -d '[:space:]' <"$REPO_ROOT/.chezmoiroot")"
fi

command -v jq >/dev/null 2>&1 || {
  echo "jq is required for policy bundle packaging." >&2
  exit 1
}

OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/dist/policy-bundles}"
BUNDLE_VERSION="${BUNDLE_VERSION:-$(jq -r '.schemaVersion' "$CHEZMOI_ROOT/dot_config/dotfiles/policy-bundles.json")}"
JSON_MODE=0

# _bundle_args <args…> — set OUTPUT_DIR, BUNDLE_VERSION and JSON_MODE.
_bundle_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --output-dir | -o)
        OUTPUT_DIR="${2:-}"
        shift 2
        ;;
      --version | -v)
        BUNDLE_VERSION="${2:-}"
        shift 2
        ;;
      --json | -j)
        JSON_MODE=1
        shift
        ;;
      --help | -h)
        printf 'Usage: package-policy-bundles.sh [--output-dir|-o DIR] [--version|-v VERSION] [--json|-j]\n'
        exit 0
        ;;
      *)
        # An unknown argument used to be ignored, so `--help` built a bundle.
        printf 'Unknown option: %s\n' "$1" >&2
        exit 2
        ;;
    esac
  done
}
_bundle_args "$@"

bundle_root="$OUTPUT_DIR/policy-bundles-$BUNDLE_VERSION"
archive_file="$OUTPUT_DIR/policy-bundles-$BUNDLE_VERSION.tar.gz"
checksum_file="$OUTPUT_DIR/policy-bundles-$BUNDLE_VERSION.sha256"

rm -rf "$bundle_root"
mkdir -p "$bundle_root/dot_config/dotfiles" "$bundle_root/.well-known" "$bundle_root/docs/security" "$bundle_root/docs/operations" "$bundle_root/docs/interop"

files=(
  "dot_config/dotfiles/policy-bundles.json"
  "dot_config/dotfiles/model-registry.json"
  "dot_config/dotfiles/prompt-registry.json"
  "dot_config/dotfiles/agent-profiles.json"
  "dot_config/dotfiles/agent-card.json"
  "dot_config/dotfiles/mcp-policy.json"
  "dot_config/dotfiles/mcp-registry.json"
  "dot_config/dotfiles/mcp-lock.json"
  ".well-known/agent.json"
  ".well-known/agent-card.json"
  ".well-known/mcp/server-card.json"
  "docs/security/MCP_POLICY.md"
  "docs/operations/TRUSTED_AGENT_WORKSTATION.md"
  "docs/interop/A2A.md"
)

# copy_artifact <file>: into the bundle, from the repo root or else from the
# chezmoi tree.
copy_artifact() {
  local src="$REPO_ROOT/$1"
  [[ -f "$src" ]] || src="$CHEZMOI_ROOT/$1"
  [[ -f "$src" ]] || {
    echo "Missing required policy bundle artifact: $1" >&2
    exit 1
  }
  mkdir -p "$bundle_root/$(dirname "$1")"
  cp "$src" "$bundle_root/$1"
}
for file in "${files[@]}"; do
  copy_artifact "$file"
done

# Every bundled registry must parse.
for file in "$bundle_root"/dot_config/dotfiles/*.json "$bundle_root/.well-known/agent.json"; do
  jq empty "$file" >/dev/null
done

# Generate CycloneDX SBOM
sbom_file="$bundle_root/sbom.cyclonedx.json"
write_sbom() {
  if command -v syft >/dev/null 2>&1; then
    syft dir:"$bundle_root" -o cyclonedx-json >"$sbom_file" 2>/dev/null
  else
    # Minimal CycloneDX manifest via jq
    jq -n \
      --arg version "$BUNDLE_VERSION" \
      --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      '{
        bomFormat: "CycloneDX",
        specVersion: "1.5",
        version: 1,
        metadata: {
          timestamp: $timestamp,
          component: {
            type: "application",
            name: "dotfiles-policy-bundles",
            version: $version
          }
        },
        components: []
      }' >"$sbom_file"
  fi
}
write_sbom

# write_archive: the tarball of the bundle and its checksum, which names the
# archive without a directory so that it verifies wherever both are.
write_archive() {
  local -a sha256=(sha256sum)
  command -v sha256sum >/dev/null 2>&1 || sha256=(shasum -a 256)
  tar -C "$OUTPUT_DIR" -czf "$archive_file" "policy-bundles-$BUNDLE_VERSION"
  (cd "$OUTPUT_DIR" && "${sha256[@]}" "${archive_file##*/}") >"$checksum_file"
}
write_archive

if [[ "$JSON_MODE" -eq 1 ]]; then
  jq -n \
    --arg version "$BUNDLE_VERSION" \
    --arg output_dir "$OUTPUT_DIR" \
    --arg archive "$archive_file" \
    --arg checksum "$checksum_file" \
    --arg sbom "$sbom_file" \
    '{version: $version, output_dir: $output_dir, archive: $archive, checksum: $checksum, sbom: $sbom}'
else
  printf 'Policy bundle archive: %s\n' "$archive_file"
  printf 'Policy bundle checksum: %s\n' "$checksum_file"
fi
