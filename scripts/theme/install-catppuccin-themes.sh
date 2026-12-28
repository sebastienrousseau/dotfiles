#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Catppuccin Theme Installer — Install Catppuccin themes for GNOME.
##
## Downloads and installs GTK themes, icon themes, cursor themes,
## GNOME Shell themes, and wallpapers from Catppuccin repositories.
##
## # Requirements
## - git: For cloning theme repositories
## - curl: For downloading assets
## - gnome-tweaks (optional): For applying themes
## - gnome-extensions (optional): For shell themes
##
## # Usage
## install-catppuccin-themes.sh           # Install all components
## install-catppuccin-themes.sh gtk       # GTK themes only
## install-catppuccin-themes.sh icons     # Icon themes only
## install-catppuccin-themes.sh cursors   # Cursor themes only
## install-catppuccin-themes.sh shell     # GNOME Shell themes only
## install-catppuccin-themes.sh wallpapers # Wallpapers only
## install-catppuccin-themes.sh refresh   # Refresh theme cache
##
## # Platform Notes
## - Linux/GNOME: Full support
## - Other DEs: GTK themes may work, shell themes require GNOME

set -euo pipefail

THEME_DIR="$HOME/.themes"
ICON_DIR="$HOME/.icons"
TEMP_DIR="$(umask 077 && mktemp -d)"
WALLPAPER_DIR="" # set by install_wallpapers, shown by show_summary

# Colors for output (respect NO_COLOR: https://no-color.org)
if [[ -z "${NO_COLOR:-}" ]] && [[ -t 1 ]]; then
  RED='\033[0;31m' GREEN='\033[0;32m' YELLOW='\033[1;33m'
  BLUE='\033[0;34m' NC='\033[0m'
else
  RED='' GREEN='' YELLOW='' BLUE='' NC=''
fi

log() {
  printf '%b\n' "${BLUE}[INFO]${NC} $1"
}

warn() {
  printf '%b\n' "${YELLOW}[WARN]${NC} $1"
}

error() {
  printf '%b\n' "${RED}[ERROR]${NC} $1"
}

success() {
  printf '%b\n' "${GREEN}[SUCCESS]${NC} $1"
}

# Create directories
mkdir -p "$THEME_DIR" "$ICON_DIR"
trap 'rm -rf "$TEMP_DIR"' EXIT

# Check if git is available
if ! command -v git &>/dev/null; then
  error "git is required but not installed."
  exit 1
fi

# Function to install GTK themes
install_gtk_themes() {
  log "Installing Catppuccin GTK themes..."

  cd "$TEMP_DIR" || return 1

  if [ ! -d "catppuccin-gtk" ]; then
    git clone https://github.com/catppuccin/gtk.git catppuccin-gtk
  else
    git -C catppuccin-gtk pull
  fi

  cd catppuccin-gtk || return 1

  # Install all variants
  for variant in Latte Frappe Macchiato Mocha; do
    for accent in Blue Lavender; do # Blue as primary, Lavender as alternative
      theme_name="Catppuccin-$variant-Standard-$accent"
      if [ "$variant" = "Latte" ]; then
        theme_name="$theme_name-Light"
      else
        theme_name="$theme_name-Dark"
      fi

      log "Installing $theme_name..."
      if [ -d "themes/$theme_name" ]; then
        cp -R "themes/$theme_name" "$THEME_DIR/"
        success "Installed $theme_name"
      else
        warn "Theme $theme_name not found in repository"
      fi
    done
  done
}

# Function to install Papirus icon theme
install_papirus_icons() {
  log "Installing Papirus icon themes..."

  cd "$TEMP_DIR" || return 1

  if [ ! -d "papirus-icon-theme" ]; then
    git clone https://github.com/PapirusDevelopmentTeam/papirus-icon-theme.git
  else
    git -C papirus-icon-theme pull
  fi

  cd papirus-icon-theme || return 1

  # Install Papirus variants
  for variant in Papirus Papirus-Dark Papirus-Light; do
    if [ -d "$variant" ]; then
      log "Installing $variant icons..."
      cp -R "$variant" "$ICON_DIR/"
      success "Installed $variant"
    fi
  done
}

# Function to install Catppuccin cursors
install_catppuccin_cursors() {
  log "Installing Catppuccin cursor themes..."

  cd "$TEMP_DIR" || return 1

  if [ ! -d "catppuccin-cursors" ]; then
    git clone https://github.com/catppuccin/cursors.git catppuccin-cursors
  else
    git -C catppuccin-cursors pull
  fi

  cd catppuccin-cursors || return 1

  # Built themes can be in the root or under cursors/. The default branch
  # holds only their sources (2026-12); built ones are release downloads.
  local theme found=0
  for theme in {,cursors/}Catppuccin-{Latte,Frappe,Macchiato,Mocha}-*; do
    if [ -d "$theme" ]; then
      log "Installing cursor theme ${theme##*/}..."
      cp -R "$theme" "$ICON_DIR/"
      success "Installed cursor theme ${theme##*/}"
      found=1
    fi
  done
  if [ "$found" -eq 0 ]; then
    warn "No built cursor themes in the repository."
    warn "Download one from https://github.com/catppuccin/cursors/releases and extract it to $ICON_DIR"
  fi
}

# Function to install GNOME Shell themes
install_shell_themes() {
  log "Installing GNOME Shell themes..."

  # Check if user-themes extension is available
  if command -v gnome-extensions &>/dev/null; then
    if ! grep -q "user-theme" < <(gnome-extensions list); then
      warn "User Themes extension not found. Install it from GNOME Extensions."
      warn "Run: gnome-extensions install user-theme@gnome-shell-extensions.gcampax.github.com"
    fi
  fi

  cd "$TEMP_DIR" || return 1

  if [ ! -d "catppuccin-gnome-shell" ]; then
    git clone https://github.com/catppuccin/gnome.git catppuccin-gnome-shell
  else
    git -C catppuccin-gnome-shell pull
  fi

  cd catppuccin-gnome-shell || return 1

  # Install shell themes (use explicit names for portability)
  for variant in Latte Frappe Macchiato Mocha; do
    theme_name="Catppuccin-${variant}"
    if [ -d "themes/$theme_name" ]; then
      log "Installing GNOME Shell theme $theme_name..."
      cp -R "themes/$theme_name" "$THEME_DIR/"
      success "Installed GNOME Shell theme $theme_name"
    fi
  done
}

# Function to install wallpapers
_resolve_wallpaper_dir() {
  local sys_dir="/usr/share/backgrounds/catppuccin"
  local user_dir="$HOME/.local/share/backgrounds/catppuccin"
  if { [ -w "/usr/share/backgrounds" ] || sudo -n true 2>/dev/null; } && sudo mkdir -p "$sys_dir" 2>/dev/null; then
    printf '%s\n' "$sys_dir"
    return 0
  fi
  warn "Cannot create system wallpaper directory, using user directory" >&2
  mkdir -p "$user_dir"
  printf '%s\n' "$user_dir"
}

_copy_variant_wallpapers() {
  local wallpaper_dir="$1" variant image
  for variant in latte frappe macchiato mocha; do
    for image in os/*.png misc/*.png; do
      [[ "$image" == *"$variant"* ]] || continue
      log "Installing wallpaper: $(basename "$image")"
      if [ -w "$wallpaper_dir" ]; then
        cp "$image" "$wallpaper_dir/cat_$variant.png"
      else
        sudo cp "$image" "$wallpaper_dir/cat_$variant.png"
      fi
    done
  done
}

install_wallpapers() {
  log "Installing Catppuccin wallpapers..."
  WALLPAPER_DIR="$(_resolve_wallpaper_dir)"

  cd "$TEMP_DIR" || return 1
  if [ ! -d "catppuccin-wallpapers" ]; then
    git clone https://github.com/catppuccin/wallpapers.git catppuccin-wallpapers
  else
    git -C catppuccin-wallpapers pull
  fi

  cd catppuccin-wallpapers || return 1
  _copy_variant_wallpapers "$WALLPAPER_DIR"
  success "Installed Catppuccin wallpapers to $WALLPAPER_DIR"
}

# Function to apply GTK theme refresh
refresh_gtk() {
  log "Refreshing GTK theme cache..."

  # Update GTK icon cache
  if command -v gtk-update-icon-cache &>/dev/null; then
    for theme_dir in "$ICON_DIR"/*; do
      if [ -d "$theme_dir" ] && [ -f "$theme_dir/index.theme" ]; then
        gtk-update-icon-cache -f "$theme_dir" 2>/dev/null || true
      fi
    done
  fi

  # Reload GNOME Shell (if running)
  if [ "${XDG_CURRENT_DESKTOP:-}" = "GNOME" ] && command -v gnome-shell &>/dev/null; then
    log "Reloading GNOME Shell..."
    # Alt+F2, r, Enter - but we'll use dbus for safety
    if command -v busctl &>/dev/null; then
      busctl --user call org.gnome.Shell /org/gnome/Shell org.gnome.Shell Eval s 'Meta.restart("Themes updated")' 2>/dev/null || true
    fi
  fi

  success "GTK theme cache refreshed"
}

# Function to provide installation summary
show_summary() {
  echo ""
  echo "=== Installation Summary ==="
  echo ""
  echo "Installed themes are now available in:"
  echo "  GTK Themes: $THEME_DIR"
  echo "  Icon Themes: $ICON_DIR"
  echo "  Wallpapers: $WALLPAPER_DIR"
  echo ""
  echo "To apply themes:"
  echo "  1. Use GNOME Tweaks or Extensions app"
  echo "  2. Or use the dot theme switcher:"
  echo "     dot theme set catppuccin-mocha"
  echo "     dot theme set catppuccin-latte"
  echo ""
  echo "Available Catppuccin themes:"
  echo "  - catppuccin-latte (light)"
  echo "  - catppuccin-frappe (dark - muted)"
  echo "  - catppuccin-macchiato (dark - balanced)"
  echo "  - catppuccin-mocha (dark - rich)"
  echo ""
}

# Function to check dependencies
check_dependencies() {
  local missing_deps=()

  # Check required commands
  for cmd in git curl; do
    if ! command -v "$cmd" &>/dev/null; then
      missing_deps+=("$cmd")
    fi
  done

  # Check optional commands
  for cmd in gnome-tweaks gnome-extensions; do
    if ! command -v "$cmd" &>/dev/null; then
      warn "Optional dependency missing: $cmd"
    fi
  done

  if [ ${#missing_deps[@]} -gt 0 ]; then
    error "Missing required dependencies: ${missing_deps[*]}"
    echo "Please install them and run this script again."
    exit 1
  fi
}

# Main execution
main() {
  echo "=== Catppuccin GNOME Theme Installer ==="
  echo ""

  check_dependencies

  log "Starting Catppuccin theme installation..."

  install_gtk_themes
  install_papirus_icons
  install_catppuccin_cursors
  install_shell_themes
  install_wallpapers
  refresh_gtk

  show_summary

  success "Catppuccin theme installation completed!"

  # Cleanup
  log "Cleaning up temporary files..."
  rm -rf "$TEMP_DIR"
}

usage() {
  echo "Usage: $0 [install|gtk|icons|cursors|shell|wallpapers|refresh|help]"
  echo ""
  echo "  install     Install all Catppuccin theme components (default)"
  echo "  gtk         Install only GTK themes"
  echo "  icons       Install only icon themes"
  echo "  cursors     Install only cursor themes"
  echo "  shell       Install only GNOME Shell themes"
  echo "  wallpapers  Install only wallpapers"
  echo "  refresh     Refresh theme cache"
  echo "  help        Show this help message"
}

# run_component [name]: what the script was asked to install.
run_component() {
  case "${1:-install}" in
    install | "")
      main
      ;;
    gtk)
      install_gtk_themes
      refresh_gtk
      ;;
    icons)
      install_papirus_icons
      refresh_gtk
      ;;
    cursors)
      install_catppuccin_cursors
      ;;
    shell)
      install_shell_themes
      ;;
    wallpapers)
      install_wallpapers
      ;;
    refresh)
      refresh_gtk
      ;;
    help)
      usage
      ;;
    *)
      error "Unknown option: $1"
      echo "Use '$0 help' for usage information."
      exit 1
      ;;
  esac
}

run_component "$@"
