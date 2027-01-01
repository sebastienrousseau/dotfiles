#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# rebuild-themes.sh: make a light and a dark theme from each of the user's
# wallpapers (extract-theme.py takes the colours). They go to a file of the
# user's own, which the shipped themes stay beside: plugins/theme/libexec/sync/catalog.sh.
#
# With --shipped it makes the catalogue that a release ships instead
# (defaults/.theme-manifest/themes.toml), for the maintainer.
set -euo pipefail

# This script relies on associative arrays (`declare -A`) and `wait -n`,
# both of which need bash >= 4. macOS ships /bin/bash 3.2, where it would
# otherwise fail with cryptic "invalid option" / "bad array subscript"
# errors mid-run. Re-exec under a newer bash when one is available
# (Homebrew, MacPorts, mise), and fail with a clear, actionable message
# otherwise rather than corrupting a half-built themes.toml.
_rt_require_bash4() {
  local newer
  ((BASH_VERSINFO[0] < 4)) || return 0
  for newer in /opt/homebrew/bin/bash /usr/local/bin/bash "${HOMEBREW_PREFIX:-}/bin/bash" bash; do
    # A path that is not there fails like an old bash does.
    "$newer" -c '((BASH_VERSINFO[0] >= 4))' 2>/dev/null && exec "$newer" "$0" "$@" # mutation: ignore bash < 4 only; CI runs bash 5, so this line never executes there
  done
  printf '%s\n' "Error: 'dot theme rebuild' needs bash >= 4 (macOS ships bash 3.2)." \
    "       Install a newer bash and retry:  brew install bash" \
    "Nothing was changed." >&2
  exit 1
}
_rt_require_bash4 "$@"

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXTRACT_SCRIPT="$SCRIPT_DIR/extract-theme.py"
# shellcheck source=../../../lib/dot/source-tree.sh disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh"
DOTFILES_DIR="$(dot_source_tree "$(cd "$SCRIPT_DIR/../../.." && pwd)")" || DOTFILES_DIR="$HOME/.dotfiles"

# Descend into the chezmoi source subdir when .chezmoiroot is present (post-reorg, chezmoi files under defaults/)
CHEZMOI_SRC="$DOTFILES_DIR"
if [[ -f "$DOTFILES_DIR/.chezmoiroot" ]]; then
  _sub="$(head -1 "$DOTFILES_DIR/.chezmoiroot" | tr -d '[:space:]')"
  [[ -n "$_sub" && -d "$DOTFILES_DIR/$_sub" ]] && CHEZMOI_SRC="$DOTFILES_DIR/$_sub"
fi
# shellcheck source=sync/catalog.sh disable=SC1091
source "$SCRIPT_DIR/sync/catalog.sh"
THEMES_FILE="$(dot_theme_own_file)"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/themes"
CUSTOM_DIR="${DOTFILES_WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"

FORCE=false
LIST_ONLY=false
DRY_RUN=false
SHIPPED=false

_rt_usage() {
  cat <<'USAGE'
Usage: dot theme rebuild [--force] [--list] [--dry-run]

Makes a light and a dark theme from each image in ~/Pictures/Wallpapers.
The themes that come with dot stay as they are.

  --force     Make every theme again, not only those of new images
  --list      List the images found, and change nothing
  --dry-run   Say what would be made, and change nothing

DOTFILES_WALLPAPER_DIR names another folder. DOTFILES_THEME_SYSTEM=1 adds the
images of the operating system.
USAGE
}

# _rt_args <args...>: read the options.
_rt_args() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --force) FORCE=true ;;
      --list) LIST_ONLY=true ;;
      --dry-run | -n) DRY_RUN=true ;;
      --shipped)
        SHIPPED=true
        THEMES_FILE="$CHEZMOI_SRC/.theme-manifest/themes.toml"
        ;;
      --help | -h)
        _rt_usage
        exit 0
        ;;
      *)
        printf 'dot theme rebuild: unknown option: %s\n' "$arg" >&2
        _rt_usage >&2
        exit 64
        ;;
    esac
  done
}
_rt_args "$@"

# shellcheck source=rebuild/discover.sh disable=SC1091
source "$SCRIPT_DIR/rebuild/discover.sh"

_rt_sorted_names() { printf '%s\n' "${!WALLPAPERS[@]}" | sort; }

# ---------------------------------------------------------------------------
# List mode
# ---------------------------------------------------------------------------
_rt_list() {
  local name
  printf '%-40s %-8s %s\n' "NAME" "SOURCE" "PATH"
  printf '%-40s %-8s %s\n' "----" "------" "----"
  for name in $(_rt_sorted_names); do
    printf '%-40s %-8s %s\n' "$name" "${WP_SOURCE[$name]}" "${WALLPAPERS[$name]}"
  done
  echo ""
  echo "Total: ${#WALLPAPERS[@]} wallpapers"
}

# ---------------------------------------------------------------------------
# Check dependencies
# ---------------------------------------------------------------------------
_rt_check_deps() {
  if [[ ! -f "$EXTRACT_SCRIPT" ]]; then
    echo "Error: extract-theme.py not found at $EXTRACT_SCRIPT" >&2
    exit 1
  fi
  if ! command -v python3 &>/dev/null; then
    echo "Error: python3 required" >&2
    exit 1
  fi
  if ! command -v magick &>/dev/null; then
    echo "Error: ImageMagick (magick) required: install the imagemagick package (macOS: brew install imagemagick)" >&2
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# Invalidate the cache when the generator itself changes
#
# A cache entry is only valid for the extract-theme.py that produced it, but
# the freshness check below compares the entry against its *wallpaper* alone.
# So a wallpaper that never changes keeps serving whatever the generator
# emitted the first time, indefinitely — while every other theme silently
# moves on.
#
# That is not hypothetical: catalina and sonoma shipped in themes.toml with
# blocks generated in June/July, months after the rest. They carried an
# absolute macOS home-directory wallpaper path (predating the `~/` normalisation)
# and a c15 of #181818 in a *light* theme (predating the structural-ramp fix),
# which failed the WCAG AAA gate in CI. Two real defects, both invisible here
# because those two wallpapers had simply not been touched since.
#
# Keyed on the generator's CONTENT, not its mtime: `git checkout` rewrites
# mtimes without changing behaviour, and mtime alone would force a full
# rebuild of every theme on each checkout.
generator_digest() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    # No digest tool: fall back to always regenerating rather than risk
    # serving stale blocks. Correctness over speed.
    echo "no-digest-tool-$(date +%s)"
  fi
}

# Sets GENERATOR_STAMP / GENERATOR_HASH / GENERATOR_STALE.
_rt_generator_state() {
  GENERATOR_STAMP="$CACHE_DIR/.extract-theme.sha256"
  GENERATOR_HASH="$(generator_digest "$EXTRACT_SCRIPT")"
  # What extract-theme.py imports: Apple's colours in a theme, the final AAA
  # pass, and the colour library. An edit there changes every palette too.
  local module library="${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/colour"
  for module in "$SCRIPT_DIR"/{apple,aaa}.py "$library"/{colours.toml,maths.py,system.py}; do
    if [[ -f "$module" ]]; then
      GENERATOR_HASH="$GENERATOR_HASH:$(generator_digest "$module")"
    fi
  done
  GENERATOR_STALE=false
  if [[ ! -f "$GENERATOR_STAMP" || "$(cat "$GENERATOR_STAMP")" != "$GENERATOR_HASH" ]]; then
    GENERATOR_STALE=true
    echo "Generator changed since the cache was written — rebuilding all themes."
  fi
}

# Clean orphaned cache files (wallpapers that no longer exist)
_rt_clean_orphans() {
  local cache_file
  for cache_file in "$CACHE_DIR"/*.toml; do
    [[ -f "$cache_file" ]] || continue
    if [[ -z "${WALLPAPERS[$(basename "$cache_file" .toml)]+x}" ]]; then
      rm -f "$cache_file"
    fi
  done
}

# ---------------------------------------------------------------------------
# Generate themes
# ---------------------------------------------------------------------------

# Report distinct WALLPAPERS (families), not theme sections. Every
# wallpaper — a dynamic HEIC (light+dark frames) or a static image —
# yields a `-light` and a `-dark` theme, so a raw section count is ~2x
# the file count and reads as wrong ("74 files → 148 custom"). Collapse
# -dark/-light back to the family so the numbers match what's on disk
# and what `dot theme list` shows, and report the theme total separately.
# Explicit empty init: a `declare -A x` that never gets a key still trips
# `set -u` on ${#x[@]} (even in bash 5) — happens now that system wallpapers
# are opt-in and sys_fam can stay empty.
_rt_report_discovery() {
  local name family sys_count cust_count
  local -A sys_fam=() cust_fam=()
  for name in "${!WP_SOURCE[@]}"; do
    family="${name%-dark}"
    family="${family%-light}"
    case "${WP_SOURCE[$name]}" in
      system) sys_fam["$family"]=1 ;;
      custom) cust_fam["$family"]=1 ;;
    esac
  done
  sys_count=${#sys_fam[@]}
  cust_count=${#cust_fam[@]}
  echo "Discovering wallpapers..."
  echo "  Found: $sys_count system, $cust_count custom wallpapers" \
    "($((sys_count + cust_count)) total → ${#WALLPAPERS[@]} light/dark themes)"
  echo ""
}

# Build the work list (skipping entries whose cache is fresh); sets WORK
# and CACHED.
_rt_build_work() {
  local name wp_path cache_file
  WORK=()
  CACHED=0
  for name in $(_rt_sorted_names); do
    [[ -n "${WALLPAPERS[$name]+x}" ]] || continue
    wp_path="${WALLPAPERS[$name]}"
    cache_file="$CACHE_DIR/${name}.toml"
    # A cache file that is not there is not newer either.
    if [[ "$FORCE$GENERATOR_STALE" != *true* && "$cache_file" -nt "$wp_path" ]]; then
      CACHED=$((CACHED + 1))
      continue
    fi
    WORK+=("$name")
  done
}

# _rt_extract <name>: generate one cache entry (run in the background).
_rt_extract() {
  local name="$1" wp_path="${WALLPAPERS[$1]}" source_type="${WP_SOURCE[$1]}"
  local cache_file="$CACHE_DIR/${name}.toml"
  if python3 "$EXTRACT_SCRIPT" "$wp_path" --name "$name" --source "$source_type" >"$cache_file" 2>/dev/null; then
    printf "  %-40s [%s] ✓\n" "$name" "$source_type"
  else
    rm -f "$cache_file"
    printf "  %-40s [%s] ✗\n" "$name" "$source_type"
  fi
}

# Process in parallel (up to 4 jobs)
_rt_run_work() {
  local name jobs=4
  [[ ${#WORK[@]} -gt 0 ]] || return 0
  echo "  Processing ${#WORK[@]} wallpapers ($jobs parallel jobs)..."
  for name in "${WORK[@]}"; do
    _rt_extract "$name" &
    # Limit parallel jobs (bash >= 4 guaranteed by the guard at the top).
    while [[ $(jobs -r | wc -l) -ge $jobs ]]; do
      wait -n 2>/dev/null || true
    done
  done
  wait
}

# Count results — how many of THIS run's work items produced a cache file;
# sets FAILED.
# (The old `find -newer "$0"` counted every cache file newer than the script,
# so when everything was cached FAILED went negative.)
_rt_count_results() {
  local name generated=0
  FAILED=0
  for name in "${WORK[@]}"; do
    if [[ -f "$CACHE_DIR/${name}.toml" ]]; then
      generated=$((generated + 1))
    else
      FAILED=$((FAILED + 1))
    fi
  done
  echo ""
  echo "Results: $generated generated, $CACHED cached, $FAILED failed"
}

# ---------------------------------------------------------------------------
# Assemble themes.toml
# ---------------------------------------------------------------------------

# Synthetic fallback themes — always emitted, never wallpaper-derived.
# Every theme template degrades to `fallback-dark` when `.theme` is unset or
# names a theme absent from this file. Because these are re-emitted on every
# rebuild, a regeneration that drops any wallpaper theme can never break the
# fallback (unlike hardcoding a wallpaper theme like the old big-sur-dark).
# switch.sh hides the `fallback` family from user-facing theme lists.
# The blocks live in fallback-themes.toml, next to this script.
_rt_fallback_themes() {
  cat "$SCRIPT_DIR/fallback-themes.toml"
}

# _rt_header: the comment at the top of the file.
_rt_header() {
  if [[ "$SHIPPED" == true ]]; then
    cat <<'HEADER'
# ============================================================================
# Theme Manifest — Auto-generated from wallpaper dominant colors
# ============================================================================
# Generated by: plugins/theme/libexec/rebuild-themes.sh --shipped
# Algorithm: K-Means clustering in CIELAB color space
# Do not edit manually.

HEADER
  else
    cat <<'HEADER'
# Your own themes, made from your wallpapers by `dot theme rebuild`, which
# writes this file again each time. To go back to the themes that come with
# dot, delete it.
HEADER
  fi
}

# _rt_assemble: write the themes of the wallpapers found by this run, not of
# every file left in the cache, so that a theme goes when its image does. In
# one move, or a run that is stopped would leave half a catalogue.
_rt_assemble() {
  local name cache_file
  mkdir -p "${THEMES_FILE%/*}"
  {
    _rt_header
    for name in $(_rt_sorted_names); do
      cache_file="$CACHE_DIR/${name}.toml"
      [[ -f "$cache_file" ]] || continue
      echo ""
      cat "$cache_file"
    done
    [[ "$SHIPPED" != true ]] || _rt_fallback_themes
  } >"$THEMES_FILE.$$"
  mv -f "$THEMES_FILE.$$" "$THEMES_FILE"
}

# _rt_nothing <what happened>: end without touching any theme.
_rt_nothing() {
  printf '%s\nNothing was changed: your themes are as they were (dot theme list).\n' "$1" >&2
  exit 1
}

_rt_main() {
  _rt_discover
  if [[ "$LIST_ONLY" == "true" ]]; then
    _rt_list
    exit 0
  fi
  [[ ${#WALLPAPERS[@]} -gt 0 ]] ||
    _rt_nothing "No images in $CUSTOM_DIR. Add some (jpg, png, heic, webp or tiff) and run this again."
  _rt_check_deps
  mkdir -p "$CACHE_DIR"
  _rt_generator_state
  _rt_report_discovery
  _rt_build_work
  if [[ "$DRY_RUN" == true ]]; then
    echo "Would make ${#WORK[@]} themes, take $CACHED from the cache, and write $THEMES_FILE"
    exit 0
  fi
  _rt_clean_orphans
  echo "Generating themes..."
  _rt_run_work
  _rt_count_results
  [[ "$FAILED" -lt "${#WALLPAPERS[@]}" ]] || _rt_nothing "No theme could be made from these images."

  _rt_assemble
  # Count top-level [themes.NAME] blocks only — not the .term/.ui/.app
  # subsections (which inflated the tally ~4x).
  local theme_count
  theme_count=$(grep -cE '^\[themes\.[a-z0-9-]+\]$' "$THEMES_FILE")
  echo "  Written: $THEMES_FILE ($theme_count themes)"

  # Record which generator produced this cache. Written only now, after the
  # file has been assembled: stamping earlier would mark the cache current
  # even if the run died partway, so the next run would trust
  # half-regenerated blocks.
  printf '%s\n' "$GENERATOR_HASH" >"$GENERATOR_STAMP"
  echo ""
  echo "Done. Run 'dot theme list' to see available themes."
}

_rt_main
