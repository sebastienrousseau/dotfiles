#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034 # read by agent-sandbox.sh, which sources this
# Sourced by lib/dot/agent-sandbox.sh.

# Credential stores, from the home directory. A deny list: a secret kept
# anywhere else stays readable, and docs/AI.md says so.
_SBX_STORES=(
  .ssh .gnupg .pki .password-store .1password .config/1Password .config/op .config/Bitwarden
  ".config/Bitwarden CLI" .aws .azure .kube .docker .fly .terraform.d .vault-token .config/gcloud
  .config/doctl .config/heroku .config/rclone .config/containers .config/configstore .config/.wrangler
  .wrangler .config/netlify .config/stripe .config/gh .config/glab-cli .config/hub
  .config/git/credentials .git-credentials .netrc .npmrc .pypirc .gem/credentials
  .local/share/gem/credentials .cargo/credentials.toml .cargo/credentials .config/chezmoi .config/sops
  .config/age .config/dotfiles/secrets .config/dotfiles/ai-local.env
  .config/dotfiles/ai-local.fish .local/state/dot/ai/serve .local/state/dot/agent .local/state/dot/ai/snapshots .local/state/dot-ai/snapshots .local/share/keyrings
  .local/share/kwalletd .Xauthority .mozilla .thunderbird .config/mozilla .config/google-chrome
  .config/chromium .config/BraveSoftware .config/microsoft-edge .config/vivaldi
  .bash_history .zsh_history .local/share/fish/fish_history .local/share/atuin
  .local/share/dotfiles/backups .local/share/dotfiles/key-backups .backups
  .colima .lima .orbstack .rd
  Library/Cookies Library/Mail Library/Messages Library/Safari Library/Containers
  "Library/Group Containers" "Library/Application Support/Google" "Library/Application Support/Firefox"
  "Library/Application Support/BraveSoftware" "Library/Application Support/Microsoft Edge"
  "Library/Application Support/Arc" "Library/Application Support/Bitwarden"
)
# Variables that move a store somewhere else, or name more of them
# (DOT_SANDBOX_HIDE, with a colon between two).
_SBX_STORE_VARS=(GNUPGHOME AWS_SHARED_CREDENTIALS_FILE AWS_CONFIG_FILE KUBECONFIG DOCKER_CONFIG
  CLOUDSDK_CONFIG GH_CONFIG_DIR AZURE_CONFIG_DIR NETRC PASSWORD_STORE_DIR HISTFILE
  DOTFILES_BACKUP_DIR DOT_SANDBOX_HIDE)
