#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Provider-agnostic secrets bridge for dotfiles.

set -euo pipefail

DOT_SECRETS_HOME="${DOT_SECRETS_HOME:-$HOME/.config/dotfiles/secrets}"
DOT_SECRETS_STORE_DIR="${DOT_SECRETS_STORE_DIR:-$DOT_SECRETS_HOME/store}"
DOT_SECRETS_INDEX_FILE="${DOT_SECRETS_INDEX_FILE:-$DOT_SECRETS_HOME/index.txt}"
DOT_SECRETS_AGE_KEY="${DOT_SECRETS_AGE_KEY:-$HOME/.config/chezmoi/key.txt}"
DOT_SECRETS_SERVICE_PREFIX="${DOT_SECRETS_SERVICE_PREFIX:-dotfiles.secret}"

# Keys become file names (<store>/<key>.age) and keychain service names:
# no path separators, no leading '-' or '.'.
dot_secrets_valid_key() {
  [[ "${1:-}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]]
}

# Bucket keys are also emitted as `export KEY=...` lines that shells
# source, so they must be shell identifiers.
dot_secrets_valid_env_key() {
  [[ "${1:-}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]
}

dot_secrets_ensure_layout() {
  mkdir -p "$DOT_SECRETS_STORE_DIR"
  touch "$DOT_SECRETS_INDEX_FILE"
  chmod 700 "$DOT_SECRETS_HOME" 2>/dev/null || true
  chmod 700 "$DOT_SECRETS_STORE_DIR" 2>/dev/null || true
  chmod 600 "$DOT_SECRETS_INDEX_FILE" 2>/dev/null || true
}

dot_secrets_provider() {
  local provider="${DOTFILES_SECRETS_PROVIDER:-auto}"
  if [[ "$provider" != "auto" ]]; then
    printf "%s\n" "$provider"
    return 0
  fi

  if [[ "${OSTYPE:-}" == darwin* ]] && command -v security >/dev/null 2>&1; then
    printf "macos-keychain\n"
    return 0
  fi
  if command -v pass >/dev/null 2>&1; then
    printf "pass\n"
    return 0
  fi
  if command -v age >/dev/null 2>&1 && [[ -f "$DOT_SECRETS_AGE_KEY" ]]; then
    printf "plain-enc\n"
    return 0
  fi
  printf "none\n"
}

dot_secrets_index_add() {
  local key="${1:-}"
  [[ -n "$key" ]] || return 1
  dot_secrets_ensure_layout
  if ! grep -qxF "$key" "$DOT_SECRETS_INDEX_FILE" 2>/dev/null; then
    printf "%s\n" "$key" >>"$DOT_SECRETS_INDEX_FILE"
  fi
}

dot_secrets_index_list() {
  [[ -f "$DOT_SECRETS_INDEX_FILE" ]] || return 0
  awk 'NF > 0' "$DOT_SECRETS_INDEX_FILE" | sort -u
}

# security(1) -i reads one command per line and splits it like a shell:
# wrap each word in double quotes and escape the two characters that are
# special inside them.
dot_secrets_keychain_quote() {
  local s="${1//\\/\\\\}"
  s="${s//\"/\\\"}"
  printf '"%s"' "$s"
}

# dot_secrets_one_line STORE KEY VALUE: STORE gives back one line, so a value
# of several is refused and not cut short.
dot_secrets_one_line() {
  case "$3" in
    *$'\n'* | *$'\r'*)
      echo "$1 values cannot contain a newline: $2" >&2
      return 1
      ;;
  esac
}

dot_secrets_store_macos() {
  local key="$1" value="$2" account="${USER:-dotfiles}"
  local service="${DOT_SECRETS_SERVICE_PREFIX}.${key}"
  dot_secrets_one_line keychain "$key" "$value" || return 1
  # The value goes to security on stdin, never in argv where ps shows it.
  # printf is a builtin, so no process carries the value on its command line.
  # -T "" trusts no application, so every later read (security included)
  # needs the user's approval: without it security(1) is on the item's
  # access list and any same-user process can read the value silently.
  printf 'add-generic-password -U -a %s -s %s -w %s -T ""\n' \
    "$(dot_secrets_keychain_quote "$account")" \
    "$(dot_secrets_keychain_quote "$service")" \
    "$(dot_secrets_keychain_quote "$value")" | security -i >/dev/null || return 1
  # security -i does not reliably report a failed command in its exit
  # status, so confirm the item exists before indexing the key.
  security find-generic-password -a "$account" -s "$service" >/dev/null 2>&1 || {
    echo "failed to store secret in the keychain: $key" >&2
    return 1
  }
}

dot_secrets_get_macos() {
  local key="$1"
  local service="${DOT_SECRETS_SERVICE_PREFIX}.${key}"
  security find-generic-password -a "${USER:-dotfiles}" -s "$service" -w 2>/dev/null || return 1
}

dot_secrets_store_pass() {
  local key="$1" value="$2"
  dot_secrets_one_line pass "$key" "$value" || return 1
  printf "%s\n" "$value" | pass insert -m -f "dotfiles/${key}" >/dev/null
}

dot_secrets_get_pass() {
  local key="$1"
  pass show "dotfiles/${key}" 2>/dev/null | head -n1
}

dot_secrets_store_plain_enc() {
  local key="$1" value="$2"
  local tmp_rec file new
  [[ -f "$DOT_SECRETS_AGE_KEY" ]] || {
    echo "age key not found: $DOT_SECRETS_AGE_KEY" >&2
    return 1
  }
  command -v age >/dev/null 2>&1 || {
    echo "age not installed" >&2
    return 1
  }
  command -v age-keygen >/dev/null 2>&1 || {
    echo "age-keygen not installed" >&2
    return 1
  }
  dot_secrets_ensure_layout
  tmp_rec="$(umask 077 && mktemp)"
  file="$DOT_SECRETS_STORE_DIR/${key}.age"

  # No RETURN trap here. A RETURN trap set inside a function also fires when
  # its CALLER returns, and by then `tmp_rec` — local to this function — is
  # out of scope: under `set -u` the trap aborted dot_secrets_set with
  # "tmp_rec: unbound variable" AFTER the encrypted file had been written, so
  # `dot secret set` reported failure on a write that had succeeded. Clean up
  # explicitly on both paths instead.
  if ! age-keygen -y "$DOT_SECRETS_AGE_KEY" >"$tmp_rec"; then
    rm -f "$tmp_rec"
    echo "failed to derive the age recipient from $DOT_SECRETS_AGE_KEY" >&2
    return 1
  fi
  # Written beside the old value and moved over it when whole, so a write that
  # stops half way loses nothing.
  if ! new="$(mktemp "$DOT_SECRETS_STORE_DIR/.new.XXXXXX")" ||
    ! printf "%s" "$value" | age -R "$tmp_rec" -o "$new" ||
    ! chmod 600 "$new" || ! mv -f "$new" "$file"; then
    rm -f "$tmp_rec" ${new:+"$new"}
    echo "could not encrypt the value of $key" >&2
    return 1
  fi
  rm -f "$tmp_rec"
}

dot_secrets_get_plain_enc() {
  local key="$1"
  local file="$DOT_SECRETS_STORE_DIR/${key}.age"
  [[ -f "$DOT_SECRETS_AGE_KEY" ]] || return 1
  [[ -f "$file" ]] || return 1
  age -d -i "$DOT_SECRETS_AGE_KEY" "$file" 2>/dev/null || return 1
}

# dot_secrets_set KEY VALUE: store VALUE, then list KEY. Each step answers for
# itself: a caller's `||` turns `set -e` off in here.
# Modelled in proofs/Dotfiles/Secret.lean.
dot_secrets_set() {
  local key="${1:-}" value="${2:-}" provider
  if ! dot_secrets_valid_key "$key"; then
    printf 'dot_secrets_set: invalid key %q (use [A-Za-z0-9_.-], no leading - or .)\n' "$key" >&2
    return 1
  fi
  provider="$(dot_secrets_provider)"
  case "$provider" in
    macos-keychain) dot_secrets_store_macos "$key" "$value" || return 1 ;;
    pass) dot_secrets_store_pass "$key" "$value" || return 1 ;;
    plain-enc) dot_secrets_store_plain_enc "$key" "$value" || return 1 ;;
    *)
      echo "No supported secrets provider detected." >&2
      return 1
      ;;
  esac
  dot_secrets_index_add "$key"
}

_dot_secrets_fetch_by_provider() {
  local provider="$1" key="$2"
  case "$provider" in
    macos-keychain) dot_secrets_get_macos "$key" ;;
    pass) dot_secrets_get_pass "$key" ;;
    plain-enc) dot_secrets_get_plain_enc "$key" ;;
    none)
      printf 'dot_secrets_get: no provider configured for key=%s\n' "$key" >&2
      return 2
      ;;
    *)
      printf 'dot_secrets_get: unknown provider %q\n' "$provider" >&2
      return 1
      ;;
  esac
}

dot_secrets_get() {
  local key="${1:-}" provider value rc=0
  dot_secrets_valid_key "$key" || {
    printf 'dot_secrets_get: invalid key %q\n' "$key" >&2
    return 1
  }
  provider="$(dot_secrets_provider)"
  value="$(_dot_secrets_fetch_by_provider "$provider" "$key")" || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    if [[ "$provider" != "none" ]]; then
      printf 'dot_secrets_get: provider %q failed (rc=%d) for key=%s\n' \
        "$provider" "$rc" "$key" >&2
    fi
    return "$rc"
  fi
  if [[ -z "$value" ]]; then
    printf 'dot_secrets_get: provider %q returned empty for key=%s (not found?)\n' \
      "$provider" "$key" >&2
    return 3
  fi
  printf '%s' "$value"
}

dot_secrets_bucket_keys() {
  local data_file="${1:-}" bucket="${2:-}"
  [[ -f "$data_file" ]] || return 1
  [[ -n "$bucket" ]] || return 1
  awk -v b="$bucket" '
    $0 ~ "^[[:space:]]*" b "[[:space:]]*=" {
      line=$0
      gsub(/^.*\[/, "", line)
      gsub(/\].*$/, "", line)
      gsub(/"/, "", line)
      n=split(line, arr, ",")
      for (i=1; i<=n; i++) {
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", arr[i])
        if (arr[i] != "") print arr[i]
      }
      exit
    }
  ' "$data_file" | while IFS= read -r key; do
    if dot_secrets_valid_env_key "$key"; then
      printf '%s\n' "$key"
    else
      printf 'dot secret export: skipping invalid key %q in bucket %s\n' "$key" "$bucket" >&2
    fi
  done
}
