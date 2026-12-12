# SPDX-FileCopyrightText: 2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Portfolio agent session wrapper (AGENTS.md 10.1 & 10.2): interactive
# launches of agy, claude, codex and gemini run inside a tmux session
# named after the repository.

if status is-interactive
    for _dot_agent_cmd in agy claude codex gemini
        eval "function $_dot_agent_cmd --wraps=$_dot_agent_cmd
            if command -q dot-agent-session
                dot-agent-session $_dot_agent_cmd \$argv
            else
                command $_dot_agent_cmd \$argv
            end
        end"
    end
    set -e _dot_agent_cmd
end
