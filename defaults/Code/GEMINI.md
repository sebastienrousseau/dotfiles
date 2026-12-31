# Global Code Repositories Standard & Conventions

Mandatory across all repositories from `https://github.com/sebastienrousseau`, `https://github.com/beonux`, and all portfolio workspaces under `~/Code` (`Public/`, `Private/`, `Work/`, `Forks/`).

The authoritative sources of truth are:

- [`~/Code/AGENTS.md`](AGENTS.md): Code Repositories Standard
- [`~/Code/DIAGRAM-STANDARD.md`](DIAGRAM-STANDARD.md): Diagram Standard
- [`~/Code/IMPLEMENTATION-PLAN-TEMPLATE.md`](IMPLEMENTATION-PLAN-TEMPLATE.md): Implementation Plan Standard
- [`~/Code/MCP-SERVER-STANDARD.md`](MCP-SERVER-STANDARD.md): MCP Server Standard
- [`~/Code/PR-TEMPLATE.md`](PR-TEMPLATE.md): Pull Request Specification
- [`~/Code/README-TEMPLATE.md`](README-TEMPLATE.md): Canonical README Standard
- [`~/Code/REPO-STANDARD.md`](REPO-STANDARD.md): Repository Gold Standard
- [`~/Code/WEBSITE-STANDARD.md`](WEBSITE-STANDARD.md): Website Standard

Agents MUST read the nearest repository `AGENTS.md` and consult these master files before modifying any code.

---

## Handover Commands & Script Execution Policy

All commands that the user needs to run MUST ALWAYS be provided as a self-contained executable script located at `/tmp/<repo-name>/<script-name>.sh` (for example, for a repo named `pain001`, the script will be created at `/tmp/pain001/<script-name>.sh`). Never output raw or multiline terminal command blocks directly in chat for copy-pasting. Handover commands MUST ALWAYS be presented as a single execution command working from any directory: `zsh /tmp/<repo-name>/<script-name>.sh`.

## Questions to the User

Every question, approval, choice or request for feedback MUST be a form the user can tap on a phone, never prose, a numbered list or a table in chat: one decision per question, ready answers with the recommended one first, and room for the user's own words ([`AGENTS.md`](AGENTS.md) §10.3).

## Parallel Work

Several sessions share one machine. Before a local model, a full test run, a build or a subagent, size the work to the computer and to what is free on it now: no more than the free processor cores, one heavy job for each 8 GB of free memory with a fifth of all memory left over, and one local model at a time, only if it fits. With 8 GB in all, that is one heavy job at a time and no subagents unless the user asks. Pause your own job when the machine is short, and never stop another session's work ([`AGENTS.md`](AGENTS.md) §10.4).

## Dependencies and Code Quality

Add no third-party dependency of any kind (runtime, build, test, CI
action, tool, base image) without the user's explicit approval of that
named dependency; build the capability in the repository instead, and
keep each repository's dependency baseline going down
([`AGENTS.md`](AGENTS.md) §11). Hold every change to the four principles:
data first, simplicity first, surgical changes, show me the code
([`AGENTS.md`](AGENTS.md) §12).

## Quality

People judge a product by using it. Start from what they do and see, test
every state they can be in (fresh, upgraded, again, interrupted, offline,
unattended, refused), look at the result in every supported terminal or
browser, and let nothing fail in silence. For each fault, fix the cause and
add the check that would have caught it. A release with a known fault waits
([`AGENTS.md`](AGENTS.md) §17).

## Design

Begin with what the person wants to get done. The software decides whatever
it can find out; a question remains only for consent, a secret, taste or a
loss that cannot be undone. A screen that needs a manual is redesigned.
Review each one in three answers: what is in the way, what to cut, and the
detail that makes it ([`AGENTS.md`](AGENTS.md) §19).
