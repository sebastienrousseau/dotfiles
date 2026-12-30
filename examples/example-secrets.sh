#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Example: Encrypted secrets (age) management
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# --- dot secret commands (age-encrypted; never committed in plaintext) ---
printf 'Initialise the age keypair:       dot secret init\n'
printf 'Create a new encrypted secret:    dot secret new\n'
printf 'Edit encrypted secrets in $EDITOR: dot secret edit\n'
printf 'Is this disk encrypted?           dot security disk\n'

# --- Load a secrets bucket into the environment (shell-dialect aware) ---
printf 'bash/zsh:  eval "$(dot secret export ai)"\n'
printf 'fish:      dot secret export ai --shell fish | source\n'
printf 'nushell:   load-env (dot secret export ai --shell nu | from nuon)\n'

# --- Underlying secrets scripts (repo source of truth) ---
printf 'Secrets manager:   %s\n' "$repo_root/scripts/security/manage-secrets.sh"
printf 'Secrets provider:  %s\n' "$repo_root/plugins/secret/libexec/secret/secrets_provider.sh"

# Secrets are decrypted on-demand; the provider abstracts keychain / gpg /
# age backends so shells and scripts read secrets without plaintext on disk.
printf 'Backends: macOS Keychain, gpg, age (auto-detected by the provider).\n'

printf 'Secrets example complete.\n'
