#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The renders of dot-theme-sync, which sources this file: chezmoi applies the
# theme's configs, the AI CLIs get their provider themes, and Ghostty's macOS
# copy follows. Uses CHEZMOI_SRC, SRC_DIR, PALETTE_FILE and the output
# helpers from dot-theme-sync.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# _theme_chezmoi_waiting ARGS...: chezmoi ARGS, and again each second while
# another chezmoi (an update) holds its lock, for DOT_THEME_CHEZMOI_WAIT
# seconds at most (300). Not in a script that chezmoi itself runs: that one
# holds the lock until the script ends.
_theme_chezmoi_waiting() {
  local err rc left="${DOT_THEME_CHEZMOI_WAIT:-300}"
  [[ -z "${CHEZMOI:-}" ]] || left=0
  while :; do
    rc=0
    # stdout goes where it went; only what chezmoi says on stderr is read.
    { err="$(chezmoi "$@" 2>&1 >&3 3>&-)" || rc=$?; } 3>&1
    [[ "$rc" -ne 0 && "$left" -gt 0 && "$err" == *"persistent state lock"* ]] || break
    left=$((left - 1))
    sleep 1
  done
  [[ -z "$err" ]] || printf '%s\n' "$err" >&2
  return "$rc"
}

# Retain renderer diagnostics in the private transaction directory. Dry-run
# stdout can contain whole configurations, so never print or retain that stream.
_theme_chezmoi_apply() {
  local log="${THEME_TXN_OPERATION_DIR:?}/chezmoi.log" rc=0
  _theme_chezmoi_waiting apply "$@" >/dev/null 2>>"$log" || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    _err "Chezmoi" "apply exited $rc; diagnostics: $log"
    tail -n 8 "$log" >&2
  fi
  return "$rc"
}

# Regenerate only theme-dependent config files via chezmoi.
# Much faster than a full apply — just renders the templates that use $t.
# _theme_chezmoi_target TARGET MANAGED: true when the targeted apply renders
# it: a file chezmoi manages on this host (MANAGED is the newline-separated
# `chezmoi managed` list) that exists (niri has its own step), or the palette
# contract, applied even before it first exists because the AI theme adapter
# reads it next. A file left behind after .chezmoiignore dropped it (waybar on
# macOS) exists but is unmanaged, and chezmoi rejects it. A .zshrc or
# .gitconfig somebody changed stays as it is: those hold more than the theme.
_theme_chezmoi_target() {
  _theme_target_adapter "$1"
  case "$1" in */.zshrc | */.gitconfig) _theme_unedited "$1" || return 1 ;; esac
  [[ "$THEME_TARGET_ADAPTER" == chezmoi && "$1" != "$HOME/.config/niri/config.kdl" &&
    (-f "$1" || "$1" == "$PALETTE_FILE") && $'\n'"$2"$'\n' == *$'\n'"$1"$'\n'* ]]
}

# _theme_unedited FILE: FILE is as chezmoi last wrote it: the first column of
# its status is empty, whatever the new theme changes in it. False when
# chezmoi cannot say: better an old theme than a lost edit.
_theme_unedited() {
  local status
  status="$(_theme_chezmoi_waiting status "$1" 2>/dev/null)" && [[ "$status" != [MAD]* ]]
}

# _theme_valid_targets: THEME_VALID_TARGETS, the transaction's targets the
# targeted apply renders (_theme_chezmoi_target); false, after saying so,
# when chezmoi cannot list the files it manages on this host.
_theme_valid_targets() {
  local target managed
  THEME_VALID_TARGETS=()
  if ! managed="$(chezmoi managed --include files --path-style absolute 2>>"${THEME_TXN_OPERATION_DIR:?}/chezmoi.log")"; then
    _err "Chezmoi" "could not list managed files; diagnostics: $THEME_TXN_OPERATION_DIR/chezmoi.log"
    return 1
  fi
  while IFS= read -r target; do
    _theme_chezmoi_target "$target" "$managed" && THEME_VALID_TARGETS+=("$target")
  done < <(theme_transaction_targets | awk '!seen[$0]++')
  return 0 # a skipped last target is not a failure
}

# _theme_apply_counted N ARGS...: a chezmoi apply of ARGS that must pass its
# dry run first. It adds N to the caller's applied_count, or sets the
# caller's required_failed (bash's dynamic scope: apply_theme_configs'
# locals).
_theme_apply_counted() {
  local n="$1"
  shift
  if _theme_chezmoi_apply --dry-run --force "$@" && _theme_chezmoi_apply --force "$@"; then
    applied_count=$((applied_count + n))
  else
    required_failed=1
  fi
}

_apply_niri_config() {
  local niri_target="$HOME/.config/niri/config.kdl"
  [[ -f "$niri_target" ]] || return 0
  if _theme_niri_managed "$niri_target"; then
    _theme_apply_counted 1 "$niri_target"
  elif _theme_render_niri_template "$niri_target"; then applied_count=$((applied_count + 1)); fi
}

# apply_theme_configs: render the theme's installed configs through chezmoi.
apply_theme_configs() {
  if ! command -v chezmoi &>/dev/null; then
    _err "Chezmoi" "not installed"
    return 1
  fi

  # Collect existing targets and apply in one chezmoi call.
  # --force skips interactive "file has changed" prompts; &>/dev/null
  # suppresses the prompt text that leaks onto stdout.
  _theme_valid_targets || return 1

  local applied_count=0 required_failed=0
  [[ ${#THEME_VALID_TARGETS[@]} -eq 0 ]] ||
    _theme_apply_counted "${#THEME_VALID_TARGETS[@]}" "${THEME_VALID_TARGETS[@]}"

  # iTerm2's dynamic profile is produced by a run_onchange script rather than
  # a normal target file, so a targeted apply must address its source path
  # explicitly. Otherwise only a full chezmoi apply ever refreshes iTerm2.
  local iterm_source="$CHEZMOI_SRC/run_onchange_22-iterm2-profile.sh.tmpl"
  [[ "$PLATFORM" != "Darwin" || ! -f "$iterm_source" ]] ||
    _theme_apply_counted 1 --source-path "$iterm_source"

  # Niri: a managed config.kdl goes through chezmoi like the others; an
  # unmanaged one (the usual case, see _theme_niri_managed) is rendered
  # from the template, or skipped.
  _apply_niri_config

  if [[ $required_failed -ne 0 ]]; then
    _err "Chezmoi" "required theme configuration failed to render"
    return 1
  fi
  if [[ $applied_count -gt 0 ]]; then
    _ok "Chezmoi" "regenerated $applied_count configs"
  else
    _skip "Chezmoi" "no managed configs found"
  fi
}

# sync_ai_cli_themes: give the AI CLIs their provider themes; never fatal.
sync_ai_cli_themes() {
  local helper="$SRC_DIR/plugins/theme/libexec/sync-ai-cli-themes.py"
  local result summary applied issues disabled

  if ! command -v python3 &>/dev/null || [[ ! -f "$helper" ]]; then
    _skip "AI CLIs" "theme adapter unavailable"
    return 0
  fi
  if result="$(python3 "$helper" --palette "$PALETTE_FILE" \
    --defaults-config "$DATA_FILE" --machine-config "$CHEZMOI_CFG" --json 2>/dev/null)"; then
    summary="$(printf '%s' "$result" | python3 -c '
import json, sys
data = json.load(sys.stdin)
providers = data.get("providers", [])
applied = [p["provider"] for p in providers if p.get("status") in {"updated", "unchanged"}]
issues = ["{}={}".format(p.get("provider", "unknown"), p.get("status", "failed")) for p in providers if p.get("status") in {"invalid_config", "conflict", "write_failed"}]
disabled = [p["provider"] for p in providers if p.get("status") == "disabled"]
print(",".join(applied))
print(",".join(issues))
print(",".join(disabled))
' 2>/dev/null)" || {
      _skip "AI CLIs" "provider result could not be parsed"
      return 0
    }
    applied="$(printf '%s\n' "$summary" | sed -n '1p')"
    issues="$(printf '%s\n' "$summary" | sed -n '2p')"
    disabled="$(printf '%s\n' "$summary" | sed -n '3p')"
    if [[ -n "$applied" ]]; then
      _ok "AI CLIs" "checked ${applied//,/, } (restart active TUIs)"
    elif [[ -n "$disabled" ]]; then
      _skip "AI CLIs" "theme sync disabled for ${disabled//,/, }"
    else
      _skip "AI CLIs" "no provider configs found"
    fi
    if [[ -n "$issues" ]]; then
      _skip "AI CLIs" "optional adapter warnings: ${issues//,/, }"
    fi
  else
    _skip "AI CLIs" "provider configs could not be updated"
  fi
}

# sync_ghostty_macos_config: copy Ghostty's config to where macOS reads it.
sync_ghostty_macos_config() {
  [[ "$PLATFORM" == "Darwin" ]] || return 0

  local xdg_config="$HOME/.config/ghostty/config"
  local macos_config="$HOME/Library/Application Support/com.mitchellh.ghostty/config"
  local macos_dir
  macos_dir="$(dirname "$macos_config")"

  [[ -f "$xdg_config" ]] || return 0
  [[ -d "$macos_dir" ]] || return 0

  if [[ -f "$macos_config" ]] && cmp -s "$xdg_config" "$macos_config"; then
    return 0
  fi

  if cp "$xdg_config" "$macos_config" 2>/dev/null; then
    _ok "Ghostty" "mirrored config to macOS app support"
  else
    _err "Ghostty" "macOS app support config could not be updated"
    return 1
  fi
}
