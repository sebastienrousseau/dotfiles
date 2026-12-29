# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Description: Script containing aliases to open configuration files in default
# editor
# Website: https://dotfiles.io
# License: Apache-2.0 OR MIT
################################################################################

# Set default text editor
EDITOR="${EDITOR:-vi}"

# Reserve `dot` for the CLI so navigation shortcuts do not shadow it.
if [[ -x "$HOME/.local/bin/dot" ]]; then
  unalias dot 2>/dev/null || true
  # shellcheck disable=SC2139 # the path is meant to be fixed when the shell starts
  alias dot="$HOME/.local/bin/dot"
fi

# Apache aliases
# ------------------------------------------------------------------------------

# Open Apache configuration file in default text editor
[[ -f /etc/apache2/apache2.conf ]] && alias edit_apache_config='${EDITOR} /etc/apache2/apache2.conf'

# Bash aliases
# ------------------------------------------------------------------------------

# Open Bash configuration file in default text editor
alias edit_bashrc='${EDITOR} $HOME/.bashrc'

# Open Bash profile in default text editor
alias edit_bash_profile='${EDITOR} $HOME/.bash_profile'

# Docker aliases
# ------------------------------------------------------------------------------

# Open Docker Compose file in default text editor
alias edit_docker_compose='${EDITOR} docker-compose.yml'

# General aliases
# ------------------------------------------------------------------------------

# Open current directory in default text editor
alias edit_current_directory='${EDITOR} .'
alias eddot='${EDITOR} "${DOTFILES_DIR:-$HOME/.dotfiles}"'

# Git aliases
# ------------------------------------------------------------------------------

# Open Git configuration file in default text editor
alias edit_git_config='${EDITOR} $HOME/.gitconfig'

# Open Git ignore file in default text editor
alias edit_git_ignore='${EDITOR} $HOME/.gitignore'

# System config aliases
# ------------------------------------------------------------------------------

# Open hosts file in default text editor (cross-platform)
[[ -f /etc/hosts ]] && alias edit_hosts='${EDITOR} /etc/hosts'

# Open Nginx configuration file in default text editor
[[ -f /etc/nginx/nginx.conf ]] && alias edit_nginx_config='${EDITOR} /etc/nginx/nginx.conf'

# Open SSH configuration file in default text editor
alias edit_ssh_config='${EDITOR} $HOME/.ssh/config'

# Open Zsh configuration file in default text editor
alias edit_zshrc='${EDITOR} $HOME/.zshrc'

# Open Zsh profile in default text editor
alias edit_zsh_profile='${EDITOR} $HOME/.zsh_profile'
