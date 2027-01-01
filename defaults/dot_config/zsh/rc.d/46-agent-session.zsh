# SPDX-FileCopyrightText: 2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Agent session wrapper (AGENTS.md 10.1 & 10.2): an AI tool that is started by
# hand runs in a tmux session named after it and the repository
# (docs/SESSIONS.md). dot-agent-session runs it here when it must not.

if [[ -o interactive ]]; then
  # roster: for
  for _dot_agent_cmd in claude codex copilot goose crush amp cn kimi perplexity agy ollama opencode aider autohand qwen kiro-cli grok devin cursor-agent cline kilo hermes openclaw gemini llama-cli; do
    functions[$_dot_agent_cmd]="
      if (( \${+commands[dot-agent-session]} )); then
        dot-agent-session ${_dot_agent_cmd} \"\$@\"
      elif [[ -x \"\$HOME/.local/bin/dot-agent-session\" ]]; then
        \"\$HOME/.local/bin/dot-agent-session\" ${_dot_agent_cmd} \"\$@\"
      else
        command ${_dot_agent_cmd} \"\$@\"
      fi
    "
  done
  unset _dot_agent_cmd
fi
