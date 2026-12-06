#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Security Score Assessment.
##
## Evaluates system security posture across encryption, SSH, Git, system
## hardening, and secrets management. Returns a letter grade (A+ to F) with
## actionable recommendations.
##
## # Usage
## dot security score show [--verbose|-v] [--json|-j] [--quiet|-q]
##
## # Dependencies
## - age: Encryption tool check
## - sops: Secrets manager check
## - gpg: Key management check
## - git: Commit signing verification
##
## # Platform Notes
## - macOS: Checks socketfilterfw, FileVault, Little Snitch
## - Linux: Checks ufw/firewalld, LUKS encryption
## - WSL: Checks host encryption, virtualization detection
##
## # Security
## Does not modify system state. Read-only checks only.
##
## # Idempotency
## Safe to run repeatedly. No side effects.

set -euo pipefail
set +o xtrace 2>/dev/null || true

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"

# Parse arguments
VERBOSE=true
JSON_OUTPUT=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --verbose | -v)
      VERBOSE=true
      shift
      ;;
    --quiet | -q)
      VERBOSE=false
      shift
      ;;
    --json | -j)
      JSON_OUTPUT=true
      shift
      ;;
    *) shift ;;
  esac
done

ui_init
NC="${NORMAL}"
RED="${RED:-}"
GREEN="${GREEN:-}"
YELLOW="${YELLOW:-}"

# Where the Linux checks read sysfs (dm-0, the DMI product name); tests
# point it at a fixture.
SYSFS="${DOT_SYSFS:-/sys}"

# Scoring
TOTAL_POINTS=0
MAX_POINTS=0
# Parallel indexed arrays instead of `declare -A` (bash 4+; macOS ships
# bash 3.2). CAT_NAMES[i] holds a category name, CAT_SCORES[i] its running
# total. Category names can contain spaces, so an emulation via dynamic
# variable names wouldn't work — a linear scan over the handful of
# categories is fine.
CAT_NAMES=()
CAT_SCORES=()

_cat_add() {
  local name="$1" pts="$2" i
  for ((i = 0; i < ${#CAT_NAMES[@]}; i++)); do
    if [[ "${CAT_NAMES[$i]}" == "$name" ]]; then
      CAT_SCORES[i]=$((CAT_SCORES[i] + pts))
      return 0
    fi
  done
  CAT_NAMES+=("$name")
  CAT_SCORES+=("$pts")
}

add_points() {
  local category="$1"
  local points="$2"
  local max="$3"
  local description="$4"

  TOTAL_POINTS=$((TOTAL_POINTS + points))
  MAX_POINTS=$((MAX_POINTS + max))
  _cat_add "$category" "$points"

  if ! $JSON_OUTPUT && $VERBOSE; then
    local icon
    local color=""
    if [[ $points -eq $max ]]; then
      icon="✓"
      color="$GREEN"
    elif [[ $points -gt 0 ]]; then
      icon="◐"
      color="$YELLOW"
    else
      icon="✗"
      color="$RED"
    fi

    if [[ "$UI_ENABLED" = "1" ]]; then
      ui_status "$icon" "[OK]" "$description" "$points/$max pts" "$color"
    else
      ui_bullet "$description ($points/$max pts)"
    fi
  fi
}

# _out_has PATTERN CMD...: CMD's output (stderr dropped) has a line
# matching PATTERN. grep reads a process substitution, not a pipe: under
# pipefail, grep -q exiting at the first match can kill CMD with SIGPIPE
# and fail the whole pipeline.
_out_has() {
  local pattern="$1"
  shift
  grep -q -- "$pattern" < <("$@" 2>/dev/null)
}

print_header() {
  if ! $JSON_OUTPUT; then
    echo ""
    ui_dot_banner "Diagnostics"
    ui_header "Security Score Assessment"
    echo ""
  fi
}

section() {
  if ! $JSON_OUTPUT; then
    echo ""
    ui_section "$1"
    if [[ "$UI_ENABLED" != "1" ]]; then
      echo "───────────────────────────────────────────────"
    fi
  fi
}

# === Security Checks ===

check_encryption() {
  section "Encryption (30 pts max)"

  # Age encryption tool
  if command -v age >/dev/null 2>&1; then
    add_points "encryption" 5 5 "Age encryption installed"
  else
    add_points "encryption" 0 5 "Age encryption installed"
  fi

  # Age key exists
  if [[ -f "${HOME}/.config/chezmoi/key.txt" ]]; then
    add_points "encryption" 5 5 "Age encryption key present"

    # Check key permissions
    local perms
    perms=$(stat -c "%a" "${HOME}/.config/chezmoi/key.txt" 2>/dev/null || stat -f "%OLp" "${HOME}/.config/chezmoi/key.txt" 2>/dev/null)
    if [[ "$perms" == "600" ]]; then
      add_points "encryption" 5 5 "Key file permissions (600)"
    else
      add_points "encryption" 2 5 "Key file permissions (600)"
    fi
  else
    add_points "encryption" 0 10 "Age encryption configured"
  fi

  # SOPS available
  if command -v sops >/dev/null 2>&1; then
    add_points "encryption" 5 5 "SOPS secrets manager"
  else
    add_points "encryption" 0 5 "SOPS secrets manager"
  fi

  # Signing key material: this repo uses SSH ED25519 signing by default, with
  # GPG still accepted for users who prefer it.
  local signing_format signing_key
  signing_format="$(git config --global gpg.format 2>/dev/null || true)"
  signing_key="$(git config --global user.signingkey 2>/dev/null || true)"
  signing_key="${signing_key/#\~/$HOME}"
  if command -v gpg >/dev/null 2>&1 && _out_has sec gpg --list-secret-keys; then
    add_points "encryption" 10 10 "Signing key configured (GPG)"
  elif [[ "$signing_format" == "ssh" && -n "$signing_key" && -f "$signing_key" ]]; then
    add_points "encryption" 10 10 "Signing key configured (SSH)"
  elif command -v gpg >/dev/null 2>&1; then
    add_points "encryption" 3 10 "Signing key configured"
  else
    add_points "encryption" 0 10 "Signing key configured"
  fi
}

check_ssh() {
  section "SSH Security (25 pts max)"

  # SSH directory permissions
  if [[ -d "${HOME}/.ssh" ]]; then
    local ssh_perms
    ssh_perms=$(stat -c "%a" "${HOME}/.ssh" 2>/dev/null || stat -f "%OLp" "${HOME}/.ssh" 2>/dev/null)
    if [[ "$ssh_perms" == "700" ]]; then
      add_points "ssh" 5 5 "SSH directory permissions (700)"
    else
      add_points "ssh" 2 5 "SSH directory permissions (700)"
    fi
  else
    add_points "ssh" 0 5 "SSH directory exists"
  fi

  # ED25519 key (preferred over RSA)
  if [[ -f "${HOME}/.ssh/id_ed25519" ]]; then
    add_points "ssh" 10 10 "ED25519 SSH key (modern)"
  elif [[ -f "${HOME}/.ssh/id_rsa" ]]; then
    add_points "ssh" 5 10 "SSH key present (RSA)"
  else
    add_points "ssh" 0 10 "SSH key present"
  fi

  # SSH agent
  if [[ -n "${SSH_AUTH_SOCK:-}" ]] || pgrep -x ssh-agent >/dev/null 2>&1; then
    add_points "ssh" 5 5 "SSH agent running"
  else
    add_points "ssh" 0 5 "SSH agent running"
  fi

  # SSH config exists
  if [[ -f "${HOME}/.ssh/config" ]]; then
    add_points "ssh" 5 5 "SSH config present"
  else
    add_points "ssh" 2 5 "SSH config present"
  fi
}

check_git() {
  section "Git Security (20 pts max)"

  # Git installed
  if ! command -v git >/dev/null 2>&1; then
    add_points "git" 0 20 "Git installed"
    return
  fi

  # Commit signing
  if _out_has true git config --global commit.gpgsign; then
    add_points "git" 10 10 "Commit signing enabled"
  else
    add_points "git" 0 10 "Commit signing enabled"
  fi

  # User identity configured
  if git config --global user.email >/dev/null 2>&1 && git config --global user.name >/dev/null 2>&1; then
    add_points "git" 5 5 "Git identity configured"
  else
    add_points "git" 0 5 "Git identity configured"
  fi

  # Credential helper
  if git config --global credential.helper >/dev/null 2>&1; then
    add_points "git" 5 5 "Credential helper configured"
  else
    add_points "git" 0 5 "Credential helper configured"
  fi
}

check_system() {
  section "System Security (15 pts max)"

  # Firewall (macOS or Linux)
  if [[ "$(uname)" == "Darwin" ]]; then
    if _out_has enabled /usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate; then
      add_points "system" 5 5 "Firewall enabled"
    elif pgrep -x "Little Snitch" >/dev/null 2>&1 || [[ -d "/Applications/Little Snitch.app" ]]; then
      add_points "system" 5 5 "Firewall enabled (Little Snitch)"
    else
      add_points "system" 0 5 "Firewall enabled"
    fi
  else
    # Check ufw via systemctl (doesn't need sudo) or sudo ufw status
    local fw_enabled=false
    if systemctl is-active --quiet ufw 2>/dev/null; then
      fw_enabled=true
    elif command -v ufw >/dev/null 2>&1 && _out_has "Status: active" sudo -n ufw status; then
      fw_enabled=true
    # firewall-cmd --state prints "running" or "not running".
    elif command -v firewall-cmd >/dev/null 2>&1 && _out_has '^running$' firewall-cmd --state; then
      fw_enabled=true
    fi

    if $fw_enabled; then
      add_points "system" 5 5 "Firewall enabled"
    else
      add_points "system" 0 5 "Firewall enabled"
    fi
  fi

  # Disk encryption (LUKS, FileVault, or ecryptfs)
  if [[ "$(uname)" == "Darwin" ]]; then
    if _out_has "FileVault is On" fdesetup status; then
      add_points "system" 10 10 "Disk encryption (FileVault)"
    elif _out_has "FileVault:[[:space:]]*Yes" diskutil apfs list; then
      add_points "system" 10 10 "Disk encryption (APFS FileVault)"
    else
      add_points "system" 0 10 "Disk encryption (FileVault)"
    fi
  else
    local encryption_found=false
    # Check LUKS
    if _out_has crypt lsblk || [[ -d "$SYSFS/block/dm-0" ]]; then
      encryption_found=true
      add_points "system" 10 10 "Disk encryption (LUKS)"
    # Check Apple T2 chip (hardware SSD encryption)
    elif grep -qi "T2.*Secure Enclave" < <(lspci 2>/dev/null); then
      encryption_found=true
      add_points "system" 10 10 "Hardware encryption (Apple T2)"
    # Check ecryptfs (encrypted home)
    elif _out_has ecryptfs mount || [[ -d "$HOME/.ecryptfs" ]]; then
      encryption_found=true
      add_points "system" 10 10 "Home encryption (ecryptfs)"
    # Check if running in encrypted VM/container
    elif [[ -f "$SYSFS/class/dmi/id/product_name" ]] && grep -qiE "virtual|vmware|kvm|qemu" "$SYSFS/class/dmi/id/product_name" 2>/dev/null; then
      encryption_found=true
      add_points "system" 10 10 "Virtualized (host encryption)"
    fi

    if ! $encryption_found; then
      add_points "system" 0 10 "Disk encryption"
    fi
  fi
}

check_secrets() {
  section "Secrets Management (10 pts max)"

  # No secrets in dotfiles repo
  if [[ -d "${DOTFILES_DIR:-$HOME/.dotfiles}" ]]; then
    local secrets_found=false
    local match=""
    # Check for common secret patterns, ignore templates/placeholders and variable expansions.
    match=$(grep -rE "^[[:space:]]*(export[[:space:]]+)?[A-Za-z_]*(api_key|api_secret|password|token)[A-Za-z_]*[[:space:]]*=[[:space:]]*['\"][^'\"]+['\"]" \
      "${DOTFILES_DIR:-$HOME/.dotfiles}" --include="*.sh" --include="*.zsh" --include="*.toml" 2>/dev/null |
      grep -v "example\\|template\\|placeholder" | grep -F -v "\${" | head -1 || true)
    if [[ -n "$match" ]]; then
      secrets_found=true
    fi

    if $secrets_found; then
      add_points "secrets" 0 5 "No hardcoded secrets"
    else
      add_points "secrets" 5 5 "No hardcoded secrets"
    fi
  else
    add_points "secrets" 5 5 "No hardcoded secrets"
  fi

  # Environment variables for secrets
  if [[ -f "${HOME}/.config/secrets/api-keys.env" ]] || [[ -d "${HOME}/.config/secrets" ]]; then
    add_points "secrets" 5 5 "Secrets in dedicated location"
  else
    add_points "secrets" 2 5 "Secrets management setup"
  fi
}

print_summary() {
  local score=$((TOTAL_POINTS * 100 / MAX_POINTS))

  if $JSON_OUTPUT; then
    echo "{"
    echo "  \"score\": $score,"
    echo "  \"points\": $TOTAL_POINTS,"
    echo "  \"max_points\": $MAX_POINTS,"
    echo "  \"grade\": \"$(get_grade $score)\","
    echo "  \"categories\": {"
    local first=true
    local _ci
    for ((_ci = 0; _ci < ${#CAT_NAMES[@]}; _ci++)); do
      $first || echo ","
      first=false
      printf "    \"%s\": %d" "${CAT_NAMES[$_ci]}" "${CAT_SCORES[$_ci]}"
    done
    echo ""
    echo "  }"
    echo "}"
    return
  fi

  echo ""
  ui_header "Security Score"
  echo ""

  local bar_width=28
  local filled=$((score * bar_width / 100))
  local empty=$((bar_width - filled))
  local block="#"
  local pad="-"

  local grade
  grade=$(get_grade $score)

  printf "  Score: "
  if [[ $score -ge 80 ]]; then
    printf '%s' "${GREEN}"
  elif [[ $score -ge 60 ]]; then
    printf '%s' "${YELLOW}"
  else
    printf '%s' "${RED}"
  fi
  printf "%${filled}s" | tr ' ' "$block"
  printf '%s' "${NC}"
  printf "%${empty}s" | tr ' ' "$pad"
  printf " %s%%  Grade: %s\n" "${score}" "${grade}"

  printf '%b\n' "\n  Points: ${TOTAL_POINTS}/${MAX_POINTS}"
  echo ""

  # Recommendations
  if [[ $score -lt 100 ]]; then
    ui_header "Recommendations"
    if ! command -v age >/dev/null 2>&1; then
      ui_bullet "Install age for encryption: brew install age"
    fi
    if ! command -v sops >/dev/null 2>&1; then
      ui_bullet "Install SOPS for secrets: brew install sops"
    fi
    if ! _out_has true git config --global commit.gpgsign; then
      ui_bullet "Enable commit signing: git config --global commit.gpgsign true"
    fi
    if [[ ! -f "${HOME}/.ssh/id_ed25519" ]]; then
      ui_bullet "Generate ED25519 SSH key: ssh-keygen -t ed25519"
    fi
    echo ""
  fi
}

get_grade() {
  local score=$1
  if [[ $score -ge 95 ]]; then
    echo "A+"
  elif [[ $score -ge 90 ]]; then
    echo "A"
  elif [[ $score -ge 85 ]]; then
    echo "A-"
  elif [[ $score -ge 80 ]]; then
    echo "B+"
  elif [[ $score -ge 75 ]]; then
    echo "B"
  elif [[ $score -ge 70 ]]; then
    echo "B-"
  elif [[ $score -ge 65 ]]; then
    echo "C+"
  elif [[ $score -ge 60 ]]; then
    echo "C"
  elif [[ $score -ge 55 ]]; then
    echo "C-"
  elif [[ $score -ge 50 ]]; then
    echo "D"
  else
    echo "F"
  fi
}

# Main
export LANG="${LANG:-en_US.UTF-8}"
export LC_ALL="${LC_ALL:-en_US.UTF-8}"

print_header
check_encryption
check_ssh
check_git
check_system
check_secrets
print_summary
