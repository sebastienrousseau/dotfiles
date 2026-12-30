# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# SSH Configuration & Connections

alias sshedit='${EDITOR:-vi} ~/.ssh/config'
alias sshconfig='cat ~/.ssh/config'
alias sshls='grep "^Host " ~/.ssh/config | sed "s/Host //"'
alias sshcheck='ssh -T git@github.com'
alias sshv='ssh -v'
alias sshvv='ssh -vv'
alias sshvvv='ssh -vvv'
! command -v ssh-audit >/dev/null || alias sshkeyaudit='ssh-audit' # 3rd-party tool
! command -v nmap >/dev/null || alias sshscan='nmap -p 22 --script ssh-auth-methods'
