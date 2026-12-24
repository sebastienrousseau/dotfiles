# Personal instructions for every session

Before you change anything, read `~/Code/AGENTS.md` in full, in parts if it
is long. It is my standard for every repository and it binds you. This file
only points to it, because long instruction files are cut short. It names
the other standards to read for pull requests, READMEs, plans, MCP servers
and websites; they are in `~/Code` too.

Then read the repository's own `AGENTS.md`; where it is stricter, it wins.
If you cannot read `~/Code/AGENTS.md`, say so and stop before changing
anything.

My other agents run behind a hook that blocks the commands below. You have
no such hook, so you must hold to this yourself:

- Never read, print or copy credentials: `~/.ssh`, `~/.gnupg`, `~/.netrc`,
  `~/.npmrc`, `~/.config/gh/hosts.yml`, `~/.config/chezmoi`,
  `~/.config/dotfiles/secrets`, or any `.env` file.
- Never delete, move or change permissions in a system directory, or in my
  home directory as a whole.
- In `rm`, `mv`, `chmod` and `chown`, write variables as `"${VAR:?}"`, so
  the shell stops when one is empty.
