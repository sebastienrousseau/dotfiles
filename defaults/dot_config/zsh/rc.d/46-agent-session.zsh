# SPDX-FileCopyrightText: 2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Portfolio agent session wrapper (AGENTS.md 10.1 & 10.2): interactive
# launches of agy, claude, codex and gemini run inside a tmux session
# named after the repository.

if [[ -o interactive ]]; then
  for _dot_agent_cmd in agy claude codex gemini; do
    functions[$_dot_agent_cmd]="
      if (( \${+commands[dot-agent-session]} )); then
        dot-agent-session ${_dot_agent_cmd} \"\$@\"
      else
        command ${_dot_agent_cmd} \"\$@\"
      fi
    "
  done
  unset _dot_agent_cmd
fi
