# Changelog

This file documents all notable changes to this project. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.584] - 2027-01-01

### Added

- `dot cli install <part> --yes` installs a part of `dot` that is not on your computer. The dotfiles name the one file they accept, by its SHA-256, and the part is there whole or not at all.
- `dot cli install` and `dot cli list --available` work when the site of the registry does not answer: they take the same file from the repository on GitHub, and check the same signature.
- The nightly drift scan installs the dotfiles before it looks. It compared an empty home before, and reported every file.
- The options of the commands that only read have a contract: 205 forms say what each option, word and variable makes of the answer, and a test gives every one to the real command. Every option of every command is accounted for now. 273 lines that people type are replayed as well, each with its exit status, its words and its changes.
- Every command that offers `--dry-run` is run with it and without, in a home in which the real run has something to do: the preview changes no file, tells no other program to change anything, and pauses no agent.
- A proof says what each feature flag brings on Linux and on macOS, and a test holds the real files to it. A new flag needs such a proof.

### Changed

- The variables of `dot fleet`, `dot secret` and `dot security` begin with the name of their part: `DOT_FLEET_HOSTS`, `DOT_SECRET_PROVIDER`, `DOT_SECURITY_MODE` and so on. The old names, such as `DOTFILES_FLEET_HOSTS`, work until 0.2.585, and `dot` tells the new one on a terminal. The manual lists them.
- `dot-launch-or-focus` is `dot-session-focus`. The old name works until 0.2.585.
- `dot-ai-tui`, `DOTFILES_AI_STATUS_TTL` and `DOTFILES_AI_PROBE_JOBS` are gone, as 0.2.583 said. The next `dot apply` removes the program of that name.

### Fixed

- A table cell of `dot-ui` stays as wide as its column when its text ends with a mark that joins the space after it, such as U+070F.
- `dot secret init` without `age` leaves no empty folder behind.
- `dot config save` outside a git repository says so. It asked an AI provider for a message about nothing and then stopped without a reason; it also says now that nothing was committed when nobody answers its question.
- Messages no longer name commands that are gone (`dot verify`, `dot remove`, `dot mcp doctor`), and a test looks for such names; `dot help --manual` no longer puts `file://` before a web address when it finds no program to open it.
- `dot system clean --yes --logs` rotates the logs. Only `--logs` as the first word was taken, and the command refused the order that its own usage line gives.
- `dot agent mode run plan -- make` runs `make`. The `--` was taken for the command.
- The head of `dot` has the right version on a system image that has only the folders of `dot`. It said "unknown".
- `dot config update --dry-run` makes no folder for a log that it does not write.
- `dot ai` opens when a program named `dot` that is not ours does not answer: it has five seconds to say what it is.
- `dot doctor status` counts a missing zsh as a hint in an account without dotfiles, where nothing needs it. It was a failure, so the command ended with 1 on a fresh Linux and with 0 on a Mac.
- `dot ai` does not take the `dot` of Graphviz for its own. It showed the help of Graphviz as the agent's answer where ours was missing or came later on `PATH`; now it says what is missing.
- A click on "+ New" in `dot ai` goes to the box to write in, also from the search field.
- `dot doctor check --ai` works where `dot` is not in `~/.local/bin`, as from a package or mise, and sends the problems that it has just found. It ran a second check first, and ended with a shell error there.
- `--output -` prints to the terminal or the next program in `dot tool export`, `dot fleet posture export` and `dot ai gateway export`, as it did in `dot shell alias export`. They made a file named `-`.
- An option without its value is refused before the command starts, for every command of `dot`. `dot ui select --prompt` never ended, and `dot fleet apply --host`, `dot secret cert new --ttl` and seven others stopped with `unbound variable`. Such a command now exits with 64; `dot attest` and `dot doctor perf` exited with 2.
- A file on `PATH` that cannot be run no longer hides the AI tool of that name behind it. The word ended with `Permission denied`.
- mise's tools, such as `node` and `codex`, are found in a shell without a prompt too: a script, an editor, `zsh -c`.
- When a cleaner such as CleanMyMac has removed the program of Claude Code, `claude`, `dot ai` and `dot doctor` say so. Typing `claude` offers to install it again and then goes on with what you typed, `--resume` included. They said `command not found` or `not installed`.
- `dot doctor` warns when `dot` and the source of your files have different versions.
- `dot ai status`, the bar of tmux and the notification know of an agent in `dot ai` that waits for you.
- `dot ai` asks before it sends a command that starts an AI tool, such as `cd x && claude --resume`, to an agent as a paid prompt.
- `claude`, `codex` and the other AI tools start from every shell where `dot ai` can start them. A shell without mise's tools on its `PATH` said `command not found`.
- `dot ai` follows a terminal that turns from light to dark while it is open, also one that does not say so. The chosen thread had white text on a light block. Inside a tmux that is not ours it asks again a moment later, because that tmux may still tell the old colour.
- In tmux 3.6, as on Ubuntu 26.04, `dot ai` and tmux no longer ask each other for the background without end when the terminal turns from light to dark. It took a lot of work of the computer, and the colours did not follow.
- `dot ai` shows the tmux bar of the dotfiles at the bottom: session, folder and time.
- tmux asks the terminal for its background when you come back to its window. Programs in it, `dot ai` too, kept the colours of before a change that the terminal did not report.
- In an account where no dotfiles are set up, `dot doctor` and `dot doctor status` no longer call it a fault that their files are missing. `dot theme`, `dot config status`, `diff` and `export`, and the AI gateway name `dot config init` as the next step, and a missing program names the page that says how to get it.
- `dot-policy` and the `dot-ai` of a package are found in `/usr/local/bin` and `/usr/bin`. With an AI policy, every tool call of an agent was refused there.
- `dot fleet status` shows the version when `dot` came as a package, and `dot agent card check` and `dot mcp check` find their cards there.
- `dot doctor check --benchmark` and `dot doctor rollback state-layout` work where `dot` came as a package. Both looked for a script that no package has.
- The policy hook names `dot ai policy check`, which says what to do, when `dot-policy` is missing.

## [0.2.583] - 2027-01-01

### Added

- A part of `dot` that is not installed is named as such, not as an unknown command.
- Manual pages for the programs: `man dot-policy`, `dot-mcp`, `dot-ui` and `dot-ai`.
- `dot-ui`, `dot-mcp` and `dot-policy` answer `--help` with their commands and options.
- `dot cli remove ai --yes` switches a part of `dot` off, and `dot cli install ai --yes` switches it on again. Its commands, help and completions go; its settings and data stay. Every part but `cli`, `config` and `ui` can be off. With `ai` off, the next `dot apply` also removes the screen of `dot ai`.
- `dot ai --version`, `dot top --version` and the same for each part print its name and version in one line.
- `tmux-sessionizer` lists the sessions of your other computers with `Ctrl-R`, and opens one in a new window. Name the computers in `TMUX_SESSIONIZER_HOSTS`.
- `dot top` opens the live view of the `dot-top` program on a terminal of Linux or macOS, when it is installed in a version that has one. Everywhere else it prints the status card, as before. Its first line tells what needs you: an agent that waits, a spent budget, full memory or heat. `dot top record start` records, `dot top record show` goes through the recording on the same screen, and `dot top report show` tells what each agent, project or model did and took.
- `make install COMMAND=dot-cli` installs the command, its man page and its completions under a name that Graphviz does not have. The recipes for Debian, Fedora, CachyOS, Alpine and Nixpkgs use it, and the last three are new.
- `dot ai start --role review claude` starts a second session of a tool in the repository, with the role in its name; with `--bg` too. A background agent's session is marked with its role and its sandbox.
- The bar and `tmux-sessionizer` show what each session's agent does (`running`, `blocked`, `idle` or `error`), and the picker shows its screen. `tmux-sessionizer --clean` ends the sessions of agents that are over, after it named them. In a tmux over SSH the bar shows the computer's name first.
- `tools/release/parts.py` lists the parts of a release (repository, commit, version, licence, path, digest) and puts a tree together from folders with that list alone, without a network. It copies nothing until every part is what the list says.
- `dot ai` marks where a crash or a power cut ended an answer: "Cut off here" stands in the thread, and the agent that goes on with it is told.

### Changed

- `dot <command> --help` no longer takes longer for the commands at the end of the list: `dot ui --help` now takes about half as long, and so does `dot version --help`.
- The program of `dot ai` is `dot-ai`, no longer `dot-ai-tui`. The next `dot apply` renames yours and keeps the old name beside it until 0.2.584. The old script `dot-ai`, which sent its words to Claude, is never started again, not even after a rollback brings it back. `DOT_AI_BIN` takes the place of `DOT_AI_TUI_BIN`.
- `dot ai list` only lists. It no longer asks to install what is missing, or which tool to start: `dot ai install` and `dot ai` do that.
- `dot ai` keeps its threads, undo copies and socket in `~/.local/state/dot/ai`. The next `dot ai` moves what is in `~/.local/state/dot-ai` and leaves a link there. End the agents that run in the sandbox before you update: those started earlier do not have the new folder hidden from them.
- `DOT_AI_STATUS_TTL` and `DOT_AI_PROBE_JOBS` take the place of `DOTFILES_AI_STATUS_TTL` and `DOTFILES_AI_PROBE_JOBS`, which work until 0.2.584. `dot ai ask` no longer needs a program of its own in `~/.local/bin`.
- doc.dotfiles.io has the Opensource theme of ssg in the colours of a Beonux, light and dark. The menu opens at the part you read, and each page links to its source.
- Each page of doc.dotfiles.io names its author and the day it last changed, and links to how the pages are written and checked. Its title and description say what is on it.
- `dot-ui` and `dot ai` have the same colours now, also where no theme of yours is applied: Apple's system colours, or on a Beonux those of its own design system. Text is at 7:1 or more in light and in dark, and no two colours with different meanings look alike. The manual's grey text, buttons and code are at 7:1 as well.
- No part of `dot` opens a file of another part or of the host any more: a part asks by command, and any of them can be left out. `dot shell alias list --tsv` and `dot cli hook status --unwired` give the answers that they need.
- A session of an AI tool is named after the tool and the repository, such as `CLA-dotfiles`, in at most 24 characters. `dot-agent-session --role review` starts a second one, and your own begins with `MASTER`. A session with an old name is joined while its agent runs. See `docs/SESSIONS.md`.
- bash, Nushell and PowerShell start AI tools in a session too, and so does every tool that `dot ai` knows, not only Claude Code, Codex, Antigravity and Gemini CLI.
- `ssh` tells the other computer that the terminal is `xterm-256color`: tmux did not open where `xterm-ghostty` or `xterm-kitty` is unknown.
- The scripts behind `dot agent`, `attest`, `doctor`, `fleet`, `mcp`, `secret`, `security`, `shell`, `system`, `theme` and `tool` are now in `plugins/<part>/libexec/`, no longer in `scripts/`. The commands are the same. This lets each part move to a repository of its own.
- A program that has a repository of its own can be installed from there. The
  dotfiles name the one file they accept, so neither mise nor cosign is needed.

### Fixed

- `dot doctor rollback` no longer asks Claude why the rollback was needed, which cost money and sent your recent commits and changed files without asking. It says how to ask.
- `dot ai install` says why a tool cannot be installed when it has no fixed version, not only that it failed.
- On a narrow terminal, `dot ai` without an AI gives each command to copy a line of its own, and the summary over a command goes on under itself by whole words.
- The manual pages of the domains end in `.1dot`, so a package of a program such as `dot-top` can bring its own, and removing `dot` leaves that one alone.
- `dot fleet posture` no longer waits for ever for a check that does not answer. After five minutes (`DOT_FLEET_CHECK_TIMEOUT`) the check is unknown.
- `dot ai start --bg ollama` opens a chat with your model, as it does in front. It opened Ollama's own menu, and the task was typed into that. The task is typed as soon as Ollama shows its prompt, not after 30 seconds.
- `dot doctor` on a computer whose files came with its system, such as Beonux, lists what that system leaves out as a note and no longer as an error or a warning. What it calls optional is no warning anywhere. Without the benchmark it says that the startup was not measured, and no longer blames hyperfine.
- The tmux bar shows the folder whole or not at all: a narrow window showed a piece of it, such as `nal`. In an account without `tmux-status` a new session opens without an error in its pane.
- A yank in Neovim over SSH reaches the clipboard of the computer you sit at, outside tmux as well.
- The session picker opens and ends the session you chose. Before, choosing one that had ended meanwhile could end another whose name began the same.
- `tmks` ends your other tmux sessions and leaves those of AI agents running.
- zsh draws the starship prompt that a system such as Beonux has set up. It showed the text of starship's command instead.
- On Ubuntu and Debian, zsh no longer asks about insecure folders in every new terminal. It took the first key you typed for the answer.
- In a home that cannot be written, zsh and bash start without their errors, and with the prompt and the tools they have elsewhere.
- In an account without a dotfiles source, as on a ready-made image, `dot apply`, `dot status` and `dot diff` say so and what sets one up, and `dot doctor` advises neither `install.sh` nor a link that only the dotfiles make.
- `dot doctor` on a Mac with a minimal setup no longer reports a failure for
  an Ollama that was never installed. It says how to install it.
- The nightly run that uses each area for real waits for tmux, reads `dot ai list` as it is now, brings mise before it needs it, and shows what runs when a step hangs; it then ends the programs that step started.
- `tmux-sessionizer --name <folder>` and `--help` answer without fzf and tmux, and `--list` and `--clean` without fzf.
- Shift+Tab goes back through the completions in zsh and bash. In zsh with vi's keys it ended the typing instead.
- `dot ai` no longer tells an agent that another assistant began a conversation when it was the same one.
- `dot-theme-sync`, `dot fleet apply`, the installer check and the Rust setup ask their questions without a pipe that could turn a yes into a no. A test refuses new ones.
- `dot ai` measures the Beonux colours on the page that Beonux Terminal really has.
- Zathura's search hits keep the text under them readable, at 7:1 or more.

## [0.2.582] - 2026-12-31

### Security

- `dot ai` no longer lets an agent run a program outside its sandbox. An agent could make a repository inside the project whose settings named one, and the snapshot of the next turn ran it. Snapshots now use a git folder of their own, `~/.local/state/dot-ai/snapshots`, and never read the project's git settings.
- `dot update` can no longer take this project's own repository for someone else's, whose signatures it does not check. Two processes raced to say which it is, and very rarely an unsigned commit was let through. Whatever cannot be told is refused now.
- SSH uses post-quantum key exchange only. The classical `curve25519` was still a fallback, and what is recorded over it can be read once a quantum computer exists. GitHub, GitLab, Codeberg and Bitbucket have it. A server that does not is refused; `~/.ssh/config.d/*.conf` can name it as an exception with `KexAlgorithms +curve25519-sha256`.

### Added

- `dot ai login claude`, and that of Codex, Copilot, Goose, Crush, Amp, Kimi, Antigravity and OpenCode, starts the tool's own login. It only printed the tool's version, although `dot ai` sends people there. Copilot and Antigravity sign in inside the sandbox: outside it they keep the sign-in in the desktop's keyring, and their agent then said "Authentication required".
- A tool that waits without an answer, such as Amp for a sign-in in the browser, now shows in `dot ai` after 6 seconds what it says, with the address to open. Before, only the clock ran.
- In `dot ai`, a `y`, `a` or `n` typed before a question could be read stays in the box, and Enter now confirms it; the box says what Enter does. Before, Enter sent the letter to the agent as a message.
- `dot ai` has the colours of the desktop on a Beonux, dark and light, until you choose a theme.
- `dot ai` in a tmux shows all its colours. It used the nearest of 256 when no window was attached as it started.
- `dot ai` follows a change between light and dark when you come back to its window, and the box to write in has no band of another colour any more.
- tmux on Beonux looks like its terminal and `dot ai`: one quiet line in the terminal's own colours, with a terminal sign and the session at the left, the windows in the middle and the time at the right. Windows are named after their program, and Ctrl+L clears the screen again. States are words, and no program or plugin is started that Beonux does not have.
- Antigravity, Goose, OpenCode and Qwen ask before they change a file in a supervised thread of `dot ai`. They wrote it without a question before, unless their own settings said otherwise.
- Undo in `dot ai` no longer removes what you put in the place of a file that the agent had deleted, nor the files of a repository inside the project. CRLF line ends come back as they were.
- Undo in `dot ai` no longer deletes files such as `.env` after an agent changed `.gitignore`, and a file that only you could read stays so.
- Undo covers files that git ignores, up to 1 MB each.
- **`dot ai` takes a yes only once you saw the end**: the page of a question folds long lines, so nothing is hidden behind the right edge, and a yes counts from its last line on (`G`). Only Esc, Enter, `q` and `v` close it.
- `dot ai` changes its colours at once when the desktop turns light or dark, in a terminal that reports it (mode 2031).
- Codex in `dot ai` no longer asks for each part of a file under `~/` that it reads. It read the same file unasked when it was spelled `/home/...`.
- "Auto-accept edits" means the same for every agent: Claude and Codex ran commands unasked with it, and now ask first.
- `dot ai` shows a change it asks about as `-` and `+` lines, the same for every agent; Codex named only the file.
- Codex asks before it changes a file instead of giving up, and always asks you, never a model of its own.
- `Esc` stops an agent within two seconds in `dot ai`, also one that is slow to confirm it.
- The sign-in of `dot ai login agy` is no longer lost when Antigravity runs outside the sandbox.
- All text of every program has a contrast of at least 7:1 (WCAG 2.2 AAA) in all 296 themes, light and dark. fzf, bat, delta, lazygit, yazi, starship and `ls` take the 16 colours of the terminal; btop, k9s, Zellij, Zathura, Mako, swaylock and old X11 terminals now follow the theme instead of a fixed dark one.
- The status lines of `dot` and `dot ai` reach 7:1 too. In light themes a green "ready" was at about 2:1. A colour of the theme that cannot be read is moved until it can.
- Fuzzel's chosen line in light themes can be read: it was black on black. Waybar draws text on solid ground, and tmux's bars reach 7:1 at any font size. `ls` has no blue on green any more.
- No window is see-through: niri drew those without the focus at 90%, Ghostty its other splits at 95%. The ring shows the focus. Without DankMaterialShell niri reads its settings now, too.
- On Beonux `cat` shows the text in the terminal's own colours, readable on dark and light, without a frame or numbers.
- On Beonux `dot ai` talks to the AI of the computer itself, by its private socket and without a network. It says how to turn that AI on, and never starts or loads it.
- `/review` in `dot ai`, with every AI. A command of Claude Code that `dot ai` does not have says what to do instead, and is never sent to an AI as a message. A thread whose turn a crash cut off says so.
- `/rewind` in `dot ai`, or `Esc` twice: go back to an earlier message, with the files, the conversation or both. The files are as they were to the byte, also those that a command changed. What you changed since is left alone, and you can go forth again.
- `/limit $5`, `/limit 30m` or `/limit 50 steps` in `dot ai`: the agent of a thread is stopped at work once it has used that much, whether or not you look. An agent whose cost is not known gets no limit of money, and `dot ai` says so.

### Changed

- Agents in `dot ai` go on when its window closes or an SSH connection breaks off. `dot ai` in any window shows the same screen in that window's size, `dot ai -c` the latest thread of the folder and `dot ai -r` the list. It needs tmux; `DOT_AI_TMUX=0` opens the screen without it.
- `features.dot_ai = false` takes the screen of `dot ai` away and keeps your threads. The other `dot ai` commands work without it.
- `dot ai` lists the agents that need you first, with the reason and since when, then those at work and what each one does. `Space` looks at one: answer or write, and you are back in the list. `Ctrl+X` stops it and `Ctrl+T` pins it there; the window's title begins with how many need you.
- `dot ai` has Claude Code's commands and keys, and they do the same whichever AI is loaded: `/clear`, `/model`, `/compact`, `/btw`, `/usage` and more, with the AI's own commands below them. Where an AI has another way, `dot ai` translates. `Ctrl+N`, `Ctrl+P`, `Ctrl+K`, `Ctrl+G`, `Ctrl+B` and `Ctrl+D` no longer mean what they did: `?` shows the keys.
- `grep` runs ripgrep on a terminal where it prints the same: for plain words and the options that both know. For every other pattern or option, in a pipe and in a script it is `grep`, and `command grep` always is.
- The profile `beonux` holds the general part of the dotfiles for the Beonux image: a list of what is let in, no script, no download. The names that Beonux gives to its own tools keep their meaning, and none of mise, atuin, starship and zoxide starts twice.
- The `~/Code` standards follow release 0.0.36: section 6.2, the minimum Rust version is that of Debian Stable, section 6.3, no Rust crate has unsafe code, section 19 of `AGENTS.md`, "Products People Love", and section 10.4, no more work at once than the machine can bear.
- The Rust programs build with Rust 1.85, which Debian Stable has; they needed 1.86. CI builds and tests them with exactly that version, and the benchmarks lock nine packages fewer.
- The maintainer's rules for AI agents say how much work to run at once, by the cores, memory and graphics chip of the computer they run on.

### Fixed

- `caffeine shutdown` prints no error when it stops the daemon while that reads its state.
- fish finds programs in `/usr/local/bin` before those in `/usr/bin`, as bash and zsh do. Where graphviz is installed, `dot` in fish started graphviz.
- `dot doctor` on a Mac with a minimal setup no longer reports a failure for
  an Ollama that was never installed. It says how to install it.
- zsh no longer writes "zcompile: can't open file" into a new window where a profile leaves out the extra functions, as Beonux's does.
- lazygit starts again: its settings named a key that it no longer knows, and it stopped there. Yazi uses its settings, keys and theme again, which had the names of an older version.
- An agent starts about a second sooner: to find the sockets that the sandbox hides, `dot` cut up the system's whole list in bash, twice for each start.
- Continue (`cn`) starts in the sandbox. It found an empty settings file, or wanted to write your `ANTHROPIC_API_KEY` into it in plain text; it no longer gets that key, so name a model in `~/.continue/config.yaml`.
- `dot ai` shows only the answer of Ollama and of Aider, not what the model thinks or which version it is, and says how to set Goose up.
- `Home`, `End` and `Delete` work in zsh. In vi mode `Home` left the insert mode, and the letters typed after it were commands. A key that you or the system bound keeps what it does.
- The bash prompt shows that a command failed also where another tool adds its own hook. Our start code then ran at every prompt, and hid the exit status.
- The colours follow light and dark also when an update runs at that moment: the job waits for it, where it gave up.
- `uuid` no longer fails on a system without `uuidgen` whose `od` writes line by line, as on Ubuntu 26.04.
- A login shell of bash keeps the language that is set; it put American English over it. The kernel version in `OS_VERSION` and fish's `HOSTNAME` are those of now, not of the last update of the dotfiles.
- `fd` puts no colour codes into a pipe.
- `ls`, `ll`, `cat` and `du` work in Nushell. They stood for functions that only bash has, and ended in an error.
- `wget` works in zsh where only a part of the dotfiles is installed, as on Beonux: `WGETRC` named a file that was not there, and wget then stops. Your `~/.wgetrc` is read there.
- `dot update` and `dot theme list` say that the dotfiles are not installed in the account, where `dot` comes from a package. They said "exited 127" and "not found".
- zsh starts without an error where the system has an alias such as `ll` (Fedora has one).
- `dot ai cost` knows the price of OpenAI's models of today, `gpt-6.1-terra` and eight more, and takes `gpt-5.6-sol` at its new price. Prompts to Codex over 272,000 tokens, and what it writes to the cache, count at their own price.
- After an update of a mise install, the checks no longer warn that `dot` is found in mise's folder: that is where it belongs.
- `dot ai update` updates the tools also where mise installed the dotfiles: the newest release becomes your own pin, until the dotfiles pin that one or a newer. It says "up to date" only of the newest release, names what it moved from and to, and shows what mise says only when an install fails.
- `dot ai list` and `dot ai check` no longer hang on an agent that gives no answer to `--version`, or that leaves an updater running: each has 8 seconds, on macOS too.

### Removed

- `~/.config/ripgrep/ripgreprc`: no program read it. Your copy stays, for the case that a `RIPGREP_CONFIG_PATH` of yours names it.
- The old words of `dot ai` that 0.2.581 announced: `chat`, `serve`, `watch`, `dashboard`, `dash`, `proxy` and `local`, and `dot agent a2a-card`. Each names its new command and exits with 127.

## [0.2.581] - 2026-12-30

### Security

- The gateway of `dot ai` answers a request of the wrong shape instead of dropping the connection, refuses two `Host` headers, and logs neither a query nor control characters. Its two routing files are private again, also when they were not.
- On Linux, an agent in the sandbox can no longer make a settings file that was not there, such as `~/.claude/settings.local.json`, whose programs the next start outside would run.
- An agent in the sandbox can no longer read the key of `dot`'s gateway, and spend with it, nor the log of what agents were started with.
- `dot ai status` prints no control characters from the files that agents write.
- `dot agent mode run` and `dot agent checkpoint` no longer keep a password or a key from the command line. A checkpoint that had one says so, and is not replayed.
- `dot ai`: a letter or a click allows only a question that was wholly in sight, and hidden characters in it are shown by number. An edit through a link that leaves the project is asked about.
- An agent in the sandbox can no longer say where a repository is. By writing `.git/commondir`, or the file `.git` of a linked worktree, it could choose a program that your next `git status` ran, outside the sandbox.
- In `dot ai`, a letter allows a request only when the question has been on the screen for 0.7 s and the letter is no part of a word. An agent cannot take the keys meant for the screen, and a project cannot make the screen run a program or read files outside of it.
- The deny list for AI agents finds a denied command behind `sudo`, `env`, `xargs`, `bash -c`, `then`, `do`, in a subshell and in `<( )`. It missed 42 of the 52 ways to write one that are now tested.
- `dot config export` makes no bundle when it cannot look for your age key in every file. A search that broke off let the key into the archive.
- The scan for secrets fails when it cannot read the whole list of files. It passed on the part it got.
- An update that git cannot answer for is refused: a second URL on the remote, a shortened address, or a list of signers that cannot be read counted as "not our repository", and no signature was checked.
- On a Mac, an agent in the sandbox can no longer create settings or a hook in a folder that is a link. The sandbox also hides the copies that `dot` makes of your files, and what `DOT_SANDBOX_HIDE` names with `~` or without a leading slash.
- `dot doctor rollback git-reset` and `dot doctor restore --git` act only on the source that chezmoi applies from. They could reset another checkout, with your work in it.
- `dot config uninstall` keeps a checkout that holds anything that is only there: changed, new, ignored or hidden files, commits and tags of yours, stashes, worktrees, in a submodule or another repository inside it too. It removes a command only when it is as `dot` wrote it.
- Enter means No where No is the default. With `gum` installed, Enter at "Prune these caches?" deleted them.
- Commands that ask before a change share one question, and no answer is never a yes: not an ended input, a piped "y" or a `gum` that failed. `dot config uninstall` and `dot doctor fix` then stop and name the option that does not ask.
- `dot agent delegate run` refuses a profile that does not exist. The command ran without any limit. `dot agent checkpoint replay` asks whether your role may use the profile, and never runs half a saved command.
- On a Mac, the question before a downloaded app opens for the first time is on again. Our setup had turned it off.
- `ansible.cfg` has Ansible check which machine answers. It accepted any.
- `python_serve`, `sslserver` and `fossology-start` can be reached from this computer only. `python_serve --network` opens the folder to your network and says so.
- `dot ai start --cwd --sandbox claude` is refused. It took `--sandbox` for the folder and lost the option.
- `dot ai send ""` sends nothing. In tmux it typed into the session you were in.
- `dot security score show` no longer counts LVM as disk encryption.
- `gpgclean` deletes expired keys only. It kept them all, and could delete valid ones.
- `dot secret set` says "Stored" only when the secret is stored, and `dot secret cert remove` fails when the certificate authority refuses.
- On a Mac, `dot secret set` notices when the keychain keeps the old value, and refuses a value too long for it. It said "Stored", and stored only the start of a long one.
- `dot doctor restore --git` restores nothing when that would replace a file that is only on this computer, and names the file. On a Mac's usual disk, `README` and `readme` count as one name.
- `dot fleet policy set` says "set" only when the policy is whole. On a full disk it left an empty file, which is read as the weaker policy.
- `dot security` settings are read back after an apply, and it fails when one does not hold. `lock`, `usb` and `telemetry` ended well also when every command had failed.
- `dot shell history list` no longer keeps a second copy of your shell history, and the next apply deletes the old one. CI checks that the commands that only read change nothing, apart from a short list with a reason for each file.
- The sandbox hides a key store that is locked (`chmod 000`) too. It left such a folder out, and an agent could have unlocked it.
- Text from an agent or a transcript cannot send control codes to your terminal, and the index of costs holds no unfinished line of a transcript.
- `bun` in the tools of this repository is 1.4.5. Before 1.4.4 its decoder could write out of bounds (GHSA-663w-cv8g-jj2p).

### Added

- Package files that Debian and Fedora can build from themselves: `build-deb.sh --debian-dir` and `render-route.sh rpm`. CI builds and lints both.
- Every command has a time limit in CI on Linux and macOS, or a stated reason for having none. Every command that only reads is run with each thing it needs taken away, and must then fail and change nothing.
- CI checks that the names of functions and tests say what they mean.
- `dot ai` is one screen for every AI agent: your threads at the left, the conversation in the middle, the changes at the right, one box to write in. Several agents work at the same time. A new thread asks before it runs a command or changes a file. Claude Code, Codex and the agents of the Agent Client Protocol (Goose, Kimi, Antigravity, OpenCode, Copilot, Qwen) show their questions there; any other agent answers as text. Each runs through `dot ai start`, in the sandbox and under your policy.
- The screen fits any window from 24 columns by 10 rows, so a quarter of a display is enough.
- `--quiet`, `--plain`, `--no-color` and `--no-motion` work in every command.
- `dot system update` upgrades the AUR too. It prunes last, and not while a tool that you asked for is missing.
- `dot doctor` names each background job that does not run and each pinned tool that is not installed, with the command that repairs it.
- `dot theme list` says where each theme comes from. Themes you make are kept in a file of their own, so an update does not take them away.
- CI refuses a command that changes something without a Lean theorem about what it decides, with the shipped code checked against the model.
- The decisions of the two Rust programs, 42 functions, are proved with Google's Anneal from the code that ships. It is alpha software, so its check reports and does not block.
- CI measures which lines of our shell, Go and Python the tests run, refuses a lower figure, and lists every test that is skipped, with its reason.
- Before a release, CI updates a real home from the last public release, on Linux and macOS, and rolls it back.
- CI holds every shell to a start-up time.
- `DOTFILES_EXTERNALS=0` applies everything except what has to be downloaded, for a machine without a network. An apply that stops on a download names the file.
- New pages list every setting, variable and installed file, generated from the code.
- `dot ai status` is in the help and in completion. `dot ai status --watch` follows the agents.
- CI refuses a line of our shell, Go or Python that no test runs, unless it is listed with a reason.

### Changed

- **Breaking:** `dot ai` opens a new screen (see Added). Gone with the old one: its saved chat, its table of processes and the key that stopped one, code coloured by language, and the settings `DOT_AI_SNAPSHOT`, `DOT_AI_SPLASH` and `DOT_AI_TOOL`. `DOT_UI_PANEL`, which nothing drew with, is gone too.
- **Breaking:** The archives of compiled programs for Windows hold `dot-mcp.exe` and `dot-policy.exe` only. The other two draw on macOS and Linux terminals, and nothing on Windows started them.
- **Breaking:** `dot shell alias export` prints the aliases. It wrote a file into the folder you were in; name one to get it.
- **Breaking:** The maintainer's own rules for AI agents (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` and the like) and the nightly copy of the maintainer's repositories are no longer installed for anybody else. An update names the files that are left and deletes none, since you may have written in them. Only the maintainer's computers need `maintainer = true` under `[data.features]`, before the update.
- **Breaking:** These aliases are gone, because they changed what a standard command does: `ps`, `top`, `rsync`, `scp`, `wget`, `ping`, `chmod`, `chown`, `chgrp`, `ld`, `pr`, `tree`, `halt`, `reboot` and `poweroff`. The table that `alias` prints is now drawn only with the `alias_wrapper` feature on.
- **Breaking:** Five flags are gone, because nothing read them: `waybar`, `mako`, `touch`, `t2` and `surface`. A settings file that still sets one works as before.
- **Breaking:** The aliases `tfaa` and `tfda` are gone. They applied and destroyed with Terraform without a question. `tfa` and `tfd` ask.
- **Breaking:** Ansible no longer runs every task as root. A play that needs root says `become: true`; for one command, add `-b`.
- **Breaking:** A command without its argument exits 64 and shows its own usage. Twelve of them exited 1 or 2.
- `dot-ui` and `dot-ai-tui`, the programs behind lists, tables and `dot ai`, are written in Rust with petitcarnets, in place of Go with Bubble Tea. A table is drawn in under 1 ms, where it took about 20. The first `dot ai cost show` over 262 MB of transcripts takes 48 ms instead of 1.2 s, and a twelfth of the memory.
- `dot` starts about a third of the processes it did. `dot agent mode run` and `dot agent policy show` are several times faster.
- The standards that `dot` installs in `~/Code` are at 0.0.31.
- `install.sh` backs up only the files that it will change.
- An update removes a file that an earlier release installed and this one does not, when you did not change it. One of them, `~/.local/bin/ip`, hid the system's `ip`.
- Tables, `dot doctor` and `dot fleet posture` are faster: they no longer start a process for each cell, score or check.
- PowerShell starts faster: the profile no longer searches for programs that are not installed, and loads the completion of `dot` at the first Tab.
- Tables fit the width of the terminal.
- `dot ai watch`, `dashboard`, `dash`, `proxy` and `local` say which command replaces them. They stop working in 0.2.582.
- Colours can be read on a light terminal: 4.5:1 or better for all text.
- `dot help` and `dot <command> --help` take about a third less work, and `dot --version` a sixth less. `dot help --help` shows the overview.
- In zsh on a Mac, Homebrew sends no analytics and neither updates nor cleans up by itself. Our settings said so before, but a login shell did not read them.
- Every shell file is on a nightly schedule of planted faults; 462 files were on none.

### Fixed

- `ai-update --help` and `rec-start --help` say what they do; before, any word started a full update or set your shell history aside.
- `dot tool new python` works when Python left compiled files in the template, and `dot doctor` no longer creates `~/.gnupg`.
- The way back in the guide for a bare git repository works when you had imported files.
- `dot secret set` leaves nothing behind when it is stopped.
- The signed programs of a release are used whatever your language is. In most, `dot` compiled them itself or, without a compiler, left them out.
- `dot` finds its files when `CDPATH` is set, and when its folder is reached through a link.
- An apply on a computer that is not the maintainer's leaves the two files of an earlier release alone where you changed them.
- `dot config uninstall` names the helper programs that stay.
- `dot ai ask which key lists files` sends the whole question. It sent "which".
- `dot theme font install` tries every font you name, says which failed, and then fails. On a Mac it hid every failure.
- `dot doctor fix` counts a repair only when it holds, and fails when one does not. A folder it could not make had a green tick.
- An apply no longer puts the tests of `dot ai` into your home.
- AI agents run in the macOS sandbox. In 0.2.580, Claude Code could run no command there, Codex could not connect, and the system's `curl` refused every address.
- `dot config update` works when mise installed `dot`, and a failed update no longer removes the release that is in use.
- `dot system update` keeps the old versions of your tools when mise cannot say which are still needed. It took no answer for "none" and removed them.
- PowerShell sessions keep their own `PATH` when mise is installed. Each got the `PATH` of the session that wrote the cache. A PowerShell older than 7.5 starts without errors.
- In zsh, mise's own folder (`/usr/bin`, or Homebrew's) no longer comes before `~/.local/bin`.
- On a Mac, the Python aliases no longer put Homebrew before mise and `~/.local/bin` again.
- On a Mac, `dot` runs in a UTF-8 locale that is there when `LC_ALL` names one that is not. bash warned about it up to ten times a command.
- On a Mac, the gateway of `dot ai` no longer waits for DNS before it listens, which can take 30 seconds.
- `dot doctor check` shows the memory in use on Apple silicon. It showed a quarter of it.
- `dot ai tools` no longer stops in the middle of its list on a Mac, whose bash 3.2 took a row that was interrupted for an error.
- `dot doctor check` says when a `~/.bash_profile` that an installer made hides `~/.profile`, so that a new bash does not find `dot`, and which line to add.
- `dot doctor check` goes on when Homebrew gives no answer. On a Mac the report ended after its first heading.
- On a Mac, `dot ai gateway serve` fails when it cannot write its two files. It said that routing was on.
- `dot config profile set` reads a `[data]` line with a comment after it. It wrote a second `[data]`, and chezmoi could not read its settings any more. It also refuses two names given as one.
- `dot doctor restore --git` names a command that always brings your saved changes back. For about one restore in 280, git misread it and did nothing; the changes were still in the stash.
- `dot ai codx` asks "did you mean 'codex'?" and sends nothing. The mistyped name went to Claude as a prompt.
- The apply no longer offers to install a Nerd Font on a computer that has one. With many fonts installed, it did not see it.
- `dot config profile set` refuses a mistyped name and lists the choices. The machine ran without its profile's settings.
- The themes of the release that is installed are used, and `dot theme rebuild` without a wallpaper changes nothing. It left 2 of 296 themes.
- A bash started from another one, in tmux or in a terminal after a graphical login, has its prompt, aliases, options and history.
- Standard commands do what they do elsewhere: `ls -ltr`, `ps aux`, `history -3`, `hexdump -C` and `du -s * | sort -n` failed or were wrong with our aliases.
- An old tmux or editor session follows an update: its new shells read files that were gone.
- `NO_COLOR`, a pipe and a plain terminal get no colour codes, `DOTFILES_ACCESSIBILITY=1` no symbols, and rows line up.
- `dot doctor rollback` undoes the whole apply. With `status.pathStyle` set in chezmoi's configuration it reported success and undid nothing, and a backup that could be read only in part was restored in part.
- A rollback after an update leaves a `dot` that runs.
- In zsh, the questions of aliases take an answer, `uuid` no longer calls itself without end, and `sshtunnel` keeps its host.
- `extract`, `backup` and `compress_large` fail when their tool fails, and `extract -d` finds an archive named from the current folder.
- An alias exists only when its program does.
- `cd` finds a bookmark by its whole name.
- Ctrl-C during a picture that moves stops the script behind it and gives the cursor back.
- A `DOTFILES_AI` that you set is kept, by every shell and by the installer.
- `dot config edit FILE` opens that file.
- `dot doctor` answers at once without a network. It waited three seconds twice for every tool it did not find.
- `dot doctor drift show` compares contents, not file times, and says "unknown" when chezmoi cannot compare. `dot doctor score show` still shows the other scores then.
- An apply goes on when one of the helpers does not compile.
- `dot cli install` and `dot cli update` fail, and put the old version back, when a step fails halfway.
- `dot ai update TOOL` changes that tool only.
- `dot fleet apply` refuses a hosts file that names two hosts alike. The failure of one of them was lost.
- `dot system settings apply` tries every setting, names those that failed, and then fails.
- `dot ai run codex fix the bug` sends the whole prompt. It sent only "bug".
- `dot session stop` keeps a saved session when tmux or herdr-core does not answer, and a full disk no longer saves half a command.
- `dot ai login` counts only the tools that are ready, and Enter in `dot ai list` skips.
- `dot tool remove NAME` is refused. It left the name unread and removed every old version of every tool.
- `dot config check` names the files that need formatting, and the command that formats them.
- `dot security policy show` shows the policy. It ran a scan.
- `dot agent suspend` always ends. Two processes that named each other as parent kept it looking for ever.
- The AI screen keeps the last chat when it cannot save the new one.
- A change to `~/.config/dircolors` is used by the next shell.
- Banners and hints name commands that exist.
- `dot ai run cluade` and other near misses are refused, with the right name. The word went to Claude as a prompt.
- `dot ai eco` prints the health of your tools. It printed a picture with an invented conversation.
- `dot config init --force` moves the old source aside and keeps it. A file, a link or a second one in the same second is kept as well.
- `dot doctor snapshot` and the home backup write a file whole or not at all. One that was cut short looked finished.
- `dot secret key new` gives each key a file of its own. A second key was taken for one already encrypted.
- An AI tool whose installer failed is reported as failed, and a pin that could not be moved is put back.
- `dot cli install` saves the files that a module replaces, and refuses when something of yours is in the way.
- `dot doctor` lists only aliases that really clash, and stops at Ctrl-C while mise is asked.
- zsh keeps the ssh-agent it started, where a second one took its place.
- Ctrl-C stops the steps on the screen, with no green "Done" after it.
- `dot ai <question>` no longer fails with "Argument list too long" in a large project. It sends at most 40,000 bytes of context.
- Ctrl-C ends `dot doctor` while it times your shells, and a shell that never starts is given up after 120 seconds.
- `dot secret edit` opens the file that `dot secret new` made. It named another one, in a way that chezmoi refused.
- `dot help <command>` names the words that a command takes.
- With `DOTFILES_ACCESSIBILITY=1`, menus ask in plain words, which a screen reader can follow.
- `ghe`, `ghs` and the AI helper use the current GitHub Copilot command, `gh copilot -p`. The old subcommands are gone from it.
- `dot theme` ends a wrong call with status 64, like every other command, and a picture that cannot be read ends with a reason.
- `dot attest verify` ends with status 2 when the program that verifies is not installed. That is no failed check.
- `dot doctor` counts mise as the manager of Node.
- The text of a theme made from a picture can be read on every background: 7:1, or the better of black and white where neither gets there.
- The guides say where the source is after an installation.
- The installers of AI agents no longer change your shell's start files. The line one of them added counted as drift.
- A step of the first setup that fails is reported as failed. A login shell that cannot be added to `/etc/shells` is not chosen, for that can lock you out.
- A shell no longer asks for a language setting (locale) that the computer does not have. Every bash and perl then printed a warning.
- `dot config update` works in a folder whose `mise.toml` you have not trusted.
- On Windows, answers of jq no longer end in a carriage return, which broke `dot mcp check` and `dot attest`. `dot fleet status` ends with 1 there too when the drift is not known.
- `dot doctor` no longer reports as an error what the setup is still installing.
- `dot config add` without a file says so. Without chezmoi, it spoke of that instead.
- An archive that was interrupted no longer locks its folder, zsh completions are compiled once, and `dot doctor perf --ready --pty` waits for the shell's answer.
- Bash finds `dot` also where there is a `~/.bash_profile`, as Fedora gives every new user. Bash does not read `~/.profile` then, which was the only file that put `~/.local/bin` on `PATH`.
- In `dot ai`, the last answer to a question is no longer cut short where the three just fit.
- The gateway of `dot ai` answers an unreadable request line with a status, on Python before 3.15 too.
- `dot doctor perf` also shows a shell that starts in under a millisecond.

## [0.2.580] - 2026-12-29

### Added

- A pull request that breaks the first setup of a new machine, or makes it slower than 300 s, cannot merge.
- One workflow tests every Go module, where there were five, so that OpenSSF Scorecard sees all the checks of a pull request.
- New tests for faults that no test noticed, found by changing the code on purpose: among them, a module cannot name a folder outside its own, and does not run without its signature.

### Changed

- AI agents that `dot` starts (`dot ai run`, `dot ai start`, `dot agent run`) run in a sandbox by default. They can change only the folder you start them in, and cannot read your SSH keys, tokens or browser data. `git push` over SSH and signed commits fail inside: do those yourself, or add `--no-sandbox` for one run. `dot agent mode set MODE --no-sandbox` turns it off. Without a sandbox that works, an agent does not start and `dot ai check` says what to do. An agent you start by its own name, such as `claude`, is not affected.
- `SHA256SUMS` in a release lists every file of the release, not only the manual's. The manual's own list is now `dotfiles-manual.SHA256SUMS`.
- The standards that `dot` installs in `~/Code` are at 0.0.28.

### Fixed

- `dot doctor` goes on when a package manager fails. An error of `dpkg`, `rpm` or `pacman` ended it before it had checked the rest.
- `dot doctor status` warns when chezmoi itself fails. It said that everything was in sync.

## [0.2.579] - 2026-12-29

### Fixed

- atuin in bash saves each command once, from the first of a session on. After `ls`, `cd`, `pwd` or `exit`, which `HISTIGNORE` leaves out of bash's history, it saved the command before a second time, and it missed the first command. `HISTIGNORE` is no longer set where atuin runs, so those commands are in both histories.

## [0.2.578] - 2026-12-29

### Added

- A release pull request runs the whole test suite on macOS before it can merge. The nightly Flake Detector gives each of its five runs a job of its own, and a run that was cut off counts as a failure.

### Fixed

- The nightly `corralctl-sync.sh` fetches GitHub's SSH remotes over HTTPS, as the account `gh` is signed in to. An SSH key that asks before it signs, as Secretive's do, got no answer at night, and 28 repositories failed in one run. The settings last for that run only: no repository and no git configuration is changed. Without a signed-in `gh` it uses SSH as before, and the log says so.
- The first bash prompt no longer shows an error (`✘ 1`) when nothing has failed.
- Six test files that 0.2.577 broke on macOS pass there again. They relied on `timeout`, on `/bin/bash` or on dark mode; `dot` itself was not at fault.
- The dev container downloads the package lists once instead of three times, and no longer installs what its base image already has. It gives up on a package mirror that does not answer after 10 seconds instead of 30, and starts from a base image of November instead of September.
- The zsh prompt test waits for the prompt instead of guessing how long a busy machine takes.

## [0.2.577] - 2026-12-28

### Added

- `dot ui select`, `dot ui run` and `dot ui table` give your own scripts the picker, the progress line and the tables that `dot` draws with.
- `dot cli update` and `dot cli remove` update and remove installed modules. Both only preview without `--yes`, a failed update puts the old version back, and files you changed are kept.
- `dot security status`, and `show` for the firewall, telemetry, DNS, the screen lock and USB, say what is set now, and "unknown" when it cannot be read.
- `dot secret status` and `dot secret key list` show the provider and your SSH keys, never a secret.
- `dot session restore` starts again the sessions that a crash or a reboot ended.
- `dot doctor snapshot list`, `dot doctor report show`, `dot shell status`, `dot system show`, `dot system settings show` and `dot theme font list`.
- `dot agent suspend` pauses running agents and everything they started, and `dot agent resume` lets exactly those go on. It keeps a private record of each, without prompts or arguments.
- `dot agent export` prints an inventory of your agents, models, MCP servers and skills (CycloneDX 1.6).
- `dot agent budget show` prints the limits of the AI policy and what is spent of them.
- `dot agent skill install` puts one skill where Claude Code, Codex, Copilot and OpenCode read it. `skill list` and `skill check` say who reads which, and which copies differ.
- `docs/AI.md` compares the controls with the OWASP Top 10 for agentic applications, and names the two risks that are not covered.
- The errors that commands share end with a stable id such as `[dot.cli.E0004]`, and `docs/reference/ERRORS.md` says what each one means. An id is never given to another error.
- The flake offers a home-manager module: `programs.dot.enable`.
- Every night CI lives a day with the dotfiles on Ubuntu and macOS: it installs, adds a file, syncs, changes the theme, stores a secret, previews an update and rolls back.
- `docs/ECOSYSTEM.md` shows which repository of the family has which file, from the security policy to the issue forms. A pull request and a weekly job compare the table with the repositories.
- Anyone can add a command to `dot` without changing dot. A module that installs `dot-<word>` answers as `dot <word>`. Its signature, archive and files are checked before every run, and it does not run if anything changed.
- The comparison between systems now includes Windows Subsystem for Linux.
- `dot doctor rollback` undoes any full apply, whichever command ran it: the files it changed, their modes and symlinks come back, the ones it created go, and each is checked. Packages and `run_` scripts are not undone. An apply stops when it cannot save what it is about to change.
- `--sandbox` on `dot ai run`, `dot ai start` and `dot agent run` keeps an agent to its workspace, away from your credentials (bubblewrap on Linux, sandbox-exec on macOS); `--no-network` cuts the network. It is off unless you choose it.
- `dot fleet posture` reports six controls of a machine as pass, fail or unknown, signed with your git SSH key, and verifies such a report.
- `dot ai cost show --runs` says how the runs in the run log went, per agent: failures, timeouts, files changed and time, with the latest that failed. It replaces the /vibe skill's Python script.
- `dot ai gateway export` turns the gateway's usage log into OpenTelemetry spans, without prompts or answers.
- `dot ai install native` installs only the agents that have an installer of their own.
- `docs/AI.md` lists the hosts that `dot ai` contacts, and a test holds the code to the list.
- Each release carries a `.deb` and an `.rpm`, signed and attested like the other files.
- The `dot` helpers are built for Windows too, on Intel and ARM.
- The dev container builds on ARM as well, and installs the same versions of mise, starship and zoxide as `install.sh`. `DOTFILES_CONTAINER=0` tells `install.sh` that a container is a machine of yours, so it installs your full profile there.
- `dot cli new` adds a plugin in Bash, Go or Rust to a checkout, ready to run. It was listed, but answered "not available yet".
- `proofs/` holds Lean 4 proofs of what `dot` decides, starting with which program each command runs. A check rebuilds them and compares their answers with the real code before a merge.
- `dot cli verify` checks installed plugins against what was published.
- The migration guides are tested: CI runs their commands. All nine needed corrections.
- The API reference describes every public shell function.
- `dot mcp check --tools` tells you when an MCP server changes what it tells the model, or hides text in it.
- `tools/release/verify-release.sh` downloads a published release and checks every file of it: the signed manifest, who signed it, and that it can no longer be changed. CI runs it when a release is published and every week.
- The release archive has `make installcheck`.
- `make test-quick` runs the tests of what you changed. It used to run the whole unit suite.

### Changed

- Every night CI plants faults in each plugin and in the next part of the core scripts, and counts what the tests notice. It took the same 120 lines of the core every night, and no plugin had a score of its own.
- `dot security` and `dot secret` alone show their status. They listed their commands.
- The table of what works on Windows is made from what CI runs there.
- `dot system update` and `dot config update` check who signed the dotfiles before applying anything, and refuse what no known signer signed. A fork still updates, with a note. `DOTFILES_INSECURE=1` skips the check.
- A setup installs `dot`'s own programs from the signed release instead of compiling them, also on machines without Go. When it has to compile or leave one out, it says why.
- Node.js, Starship and Wasmtime move to versions without known security advisories. CI now asks osv.dev about every pinned version.
- A release can no longer be merged until its own files have been built twice with the same result, and installed on every supported route.
- The archives of `dot`'s Go programs include the licence texts.
- The Nix package brings the tools `dot` needs.
- The dev container no longer installs Nix, which took 90 of the 200 seconds it needed to start.
- The zsh prompt appears at once, and starship, mise and atuin work behind it. After each command they took 185 ms on a current Linux machine and about 100 ms on GitHub's Macs. A command typed before mise has answered waits for it, so it never runs with another directory's tools. `DOTFILES_PROMPT_ASYNC=0` brings the old behaviour back.
- `dot` does up to 16% less work before it answers.
- A first setup with `--provision` gives you a working shell within five minutes. After 150 seconds (`DOTFILES_READY_SECONDS`) it stops waiting, and the rest is installed in the background: closing the terminal does not end it, and `dot doctor` lists what is left and what failed. The prompt, the history and the file tools come first, and Ollama, 1.7 GB, comes last. It used to take a quarter of an hour. A check on fresh Ubuntu and macOS machines fails above 300 seconds, or when anything is still missing at the end.
- A first setup installs fewer tools. Java, Ruby, Zig, Deno, Bun, PowerShell and pandoc are behind `features.extra_runtimes`, the Go development tools behind `go_dev_tools`, and containers, infrastructure and their scanners behind `infra_tools`. A machine that already has them keeps them. imagemagick and ffmpeg are installed only when you want to make themes from your own wallpapers.
- `install.sh` always uses the chezmoi whose checksum it verifies. It no longer installs gum or adds Charm's apt source.
- autohand's own install script no longer runs, so it does not add a tracer, another agent or a screen driver. `docs/AI.md` says how to add the driver.
- The documentation site is built with every warning denied, and its build checks each script and stylesheet against its integrity hash.
- `dot doctor` answers sooner. It reads the version of an agent that mise installed instead of starting the agent, and measures the shell's start five times instead of ten.
- `dot` on PowerShell no longer ignores options it does not know, uses the same `--json` field names as on other systems, and exits 2 when a command needs bash and there is none.
- The release check finds removed flags, aliases, JSON fields and Go functions, not only removed commands.
- An agent installer whose server does not answer gives up after 10 seconds, instead of waiting without a limit.
- A VS Code extension that cannot be installed is reported as a failure.
- The `cd` aliases have one definition. Every shell used to read a second copy of all of them.
- A pull request can no longer be merged when test coverage, startup speed, the command contracts or the comparison between Linux, macOS and Windows fail: these checks ran but did not count.
- The dev container must start and pass its quick tests within five minutes on Intel and ARM.

### Fixed

- The credential scan of `enforce-policies.sh` reads 500 files with one `grep`, in half a second instead of 21 on this repository. On macOS it twice reported a file that held nothing. A file it cannot read now fails the check; it passed as clean.
- `dot cli update` no longer ends with an error, or leaves the old copy where `dot cli remove` would bring it back, when only its clean-up fails, and no longer goes from a release back to its own release candidate.
- On Alpine Linux, old log entries are pruned after their promised time, and `dot doctor report show` works. Its `date` did not understand how `dot` asked for "7 days ago", so nothing was ever removed.
- `dot security dns apply` encrypts DNS on Linux. It called a `resolvectl` command that does not exist. It now sets DNS over TLS in `systemd-resolved`, which stays after a restart.
- `dot system settings apply` keeps all it sets for the next boot. It left out the swappiness and the TCP buffers, and kept the wrong cache pressure for servers.
- The security score no longer counts `ufw` as on when it is only installed.
- `dot security disk show` looks at the disk below the system and your home. Any encrypted disk was enough before. It exits 2 when it cannot tell.
- `scripts/ops/setup.sh` offered secret providers that do not exist.
- `dot theme set` also switches `.zshrc` and `.gitconfig`, unless you changed them. They kept the old theme, and `dot doctor` reported a failure until the next sync.
- `dot status`, `dot diff`, `dot config apply` and `dot sync` work on Windows without `uname`.
- The installer names the settings for your git identity that a sync keeps. It named `git config --global`, whose result the next apply removed.
- A mistyped command is called "not a command". It was called "not available yet".
- `llms.txt` no longer names removed commands or dead links.
- The bookmark shortcuts `bml`, `bmu`, `bmr` and `bmg` list, update, remove and go to a bookmark. Each used to add one named `list`, `update`, `remove` or `goto`, because `bm` is itself an alias for `bm add`.
- The shell lint reads every tracked file. It skipped the 149 alias and function files in `defaults/.chezmoitemplates`, whose folder starts with a dot.
- Every command refuses an option it does not have, before it does anything, and says so with exit code 64. 69 commands used to ignore one: a mistyped `--dry-run` then did what it was meant to preview. `dot config update` and `dot tool remove` now do the dry run.
- The README said that releases have SLSA Level 3 provenance. That is true of the list of components only; the files themselves have Level 2. Every standard the project names now has its evidence listed in `docs/security/claims.toml`, and CI refuses a claim without it.
- `dot sync`, `dot config apply`, `dot doctor fix` and `dot config export` exit with code 75 when another run is active. They did nothing and reported success.
- `dot doctor` only looks: it no longer starts the pueue daemon. `dot doctor fix` still does.
- `dot fleet push user@host --dry-run` sent your files: with a host named, no option was read. It now refuses and sends nothing.
- A release cannot be made with a malformed list of its components (SBOM); the weekly check of the published release reads both lists too.
- Two commands can no longer hold the same lock when a third takes over a dead holder's.
- `dot secret export` prints values that zsh and sh read back exactly, a leading `=` included.
- The AI policy denies a path with a line break below a denied folder.
- `..` is refused as a name and as a theme operation id.
- `aliases.buckets.svn` and `system` set to false now turn those aliases off.
- `dot doctor status --json` stays valid when a message holds a backslash.
- Theme text lighter than a light surface is made readable instead of white.
- `dot top` shows only what it reads from your machine. It printed fixed lines such as "Hardened" and "Vault Synced", whatever the machine's state.
- In the dev container, a git name with a quote in it no longer breaks the setup.
- The commands in the packaging guide work as written, and CI runs them.
- The `.deb` and `.rpm` declare what they really need, no longer pull in Node.js, and carry a licence and a changelog. The AUR package declares Python.
- `dot-ai-tui --version` answers.
- `dot sync` no longer stops with "Already running" because of a program that an earlier run left behind.
- Uninstalling removes compiled zsh files, so zsh uses the `.zshrc` you restore.
- `dot shell alias check` works again.
- If the file that says whether agents run in the sandbox cannot be read, `dot ai run` and `dot agent run` stop. They started the agent without the sandbox.
- Without a themes manifest, a light theme is no longer reported to browsers as dark.
- `dot doctor perf measure` says when zsh fails to start. It called that "0 ms, Excellent".
- Registry modules with `..` paths, pipes or device files are refused, and names and versions take plain ASCII only, in every locale.
- Themes no longer pick unreadable text on some mid-dark colours.
- `dot doctor` no longer reports drift when `dot` is started without mise's tools on `PATH`, for example from a background job.
- `dot fleet status` and `dot fleet drift` no longer call a machine clean when chezmoi is missing or fails.
- A retired mise tool that could not be unregistered is tried again on the next apply.
- `dot config apply -- <target>` works again.
- macOS's bash 3.2 no longer prints a syntax error at every start.
- The first prompt of a new bash is starship's, and direnv has loaded the directory's settings by then. Both used to start at the second prompt.
- A setup no longer removes Homebrew's rustup while Homebrew is working, which could make every remaining formula fail, or before the new rustup is in place.
- Antigravity installs again: its installer changed, and the new one is reviewed and pinned.
- On macOS, `dot config apply`, `dot doctor fix` and the cache warm-up work again after a run that was killed. Its lock stayed, and every later run said "Already running" and changed nothing.
- A setup no longer waits minutes for one stalled download: mise's first install is stopped after 150 seconds and run again, keeping what it has.
- The PDF manual shows its diagrams, ticks and warning signs again: its font did not have them, and the build hid the error.
- The mise command in the install guide follows each release.
- The prompt shows the number of queued pueue tasks again. It asked a command that pueue 4 no longer answers, which took 200 ms each time.
- The security checks no longer pass by mistake. `dot secrets` finds private keys, values in single quotes and values that start with dashes, and a find makes it fail. The scan of archives reads the files inside, and every form of an SSH certificate's validity is read.
- `dot theme` finishes a full Catppuccin install, matches the lock screen to light or dark, finds cursor themes in either folder, and works outside a desktop.
- In tmux, prefix f opens the project picker in a popup. It could not draw before. The picker lists every project folder, opens names with a blank, and shows the sessions again after Ctrl-X.
- `kill-port` stops only the program that listens on the port. It could also stop one connected to it, such as your browser, or take port 8080 for port 80, and found nothing on Ubuntu without `lsof`.
- `git ai-commit` keeps the blank line after the subject. Without it, git took the whole message for the subject.
- The built-in `matrix` animation draws whole letters on macOS.
- `apihealth --help` and `apihealth --version` exit 0; they exited 1.
- `......` goes up five folders; it opened a new shell instead. `up 4` and `up 5` no longer go one too far, and `RESTORE_LAST_DIR=true` works.
- `matrix` ends on q and Ctrl-C without closing the shell or leaving the cursor hidden, and on macOS it uses the terminal's own background.
- `dirhistory` works in zsh, `myip` answers without a network and with a VPN, and `regex` lists the options it has.
- `dot setup` asks again for a choice that is not on its list.
- On a new Mac, a setup installs Homebrew: its download address had no pinned checksum, so our own check refused it. App Store apps install with mas 5.
- `dot` answers when its source tree is missing.
- The first install no longer stops when GitHub lists many releases, and a failed download leaves nothing behind.
- Logs are kept no longer than `PRIVACY.md` says. The AI gateway's usage log and the drift history grew without a limit, and most machines never cleaned up at all, since only the maintenance job did. `dot config apply` and `dot sync` now do it once a day: 30 days for `dot`'s own logs, 90 (`DOT_AUDIT_RETENTION_DAYS`) for the gateway's usage, the security logs, the drift history and the checkpoints of agent runs. Older ones are deleted.
- `dot fleet drift history` and `predict` read the checks that found a change. They were written over several lines, which neither could read.
- A Mac in light mode starts with the light theme. It got the dark one, and a background job then switched everything while you were already using it, so `dot theme set` could wait two minutes and give up. That job is no longer slowed down by macOS either.
- A copy installed at a release can be updated with `dot system update`.
- The installer refuses an old release offered under a new version number.
- Two setups started at the same moment no longer run each script twice; the second follows the first.
- `dot ui` no longer starts the `dot-ui` helper, which is not that command.
- Shell completion no longer offers commands that are planned but not built.
- `dot secret export --shell fish` quotes a value with `'` correctly on macOS.
- `gbd` skips branches that are checked out in another worktree and works on a detached HEAD. It spares only the current branch and the main one, and no longer every branch whose name contains theirs, so it can delete more than before.
- The git shortcuts that go to the main branch use `master` in a repository that has no `main`.
- `jsonv` no longer runs the document as Python code when jq is missing. It accepts escapes such as `\n` and documents that are `null` or `false`, and refuses to format an empty one.
- `hashsum`, `hex` and `jwt` read input that has no final newline. `hashsum`, `hex` and `regex` take `-n` as text, and `hex` and `jsonv` report a missing file.
- `jwt` prints a payload that is not JSON and ignores times that are not numbers.
- `apiload` and `apilatency` refuse 0 requests.
- `dot secrets` reports a `.env.local` that does not parse. On macOS the check stopped without a word.

### Removed

- `dot top measure` and `dot top report show`, which were announced and never built: `dot top` prints a sample, and `dot ai cost show` the usage.
- 23 tests that could not fail. The tests written in their place found the faults in `jsonv`, `gbd` and the text tools above, and a check now refuses a test that only looks whether files exist.
- The unused migration framework and the old backup code, which `dot doctor rollback` replaces. Older backups can still be restored.
- `install-catppuccin-themes.sh` and `apply-gnome-theme.sh`, which `dot theme` replaces, seven install libraries that nothing ran, and an empty alias file.

## [0.2.576] - 2026-12-28

### Added

- The nightly corralctl sync also covers the organisations named in `CORRAL_SYNC_ORGS`, each in its own folder of the workspace. One owner failing no longer stops the rest (#1570).
- `dot doctor` fails when an agent hook calls a `dot` that is gone, because the AI policy check has then stopped, and each update repairs such a hook by changing only its path. Codex asks you to trust a changed hook again in `/hooks`.

### Changed

- A new zsh no longer waits for the daily standards check, which took 271 ms of every start on an M1 Mac whose standards had drifted. The check runs in the background, and the next shell shows what it found.
- `~/Code` is seeded from standards 0.0.27.
- Every file of a release is attached and signed before the release is published, not in the minutes after.
- The oss-fuzz builder image, `charmbracelet/x/ansi` and eight Neovim plugins move to their current versions (#1563, #1564, #1567, #1568).

### Fixed

- The prompt keeps working after `mise prune`: zsh, bash, fish and nushell no longer call starship and other tools by the versioned path that it deletes (#1566).
- The weekly benchmark leaves the first shell start, which builds every cache, out of its average, and a slow result no longer stops the benchmarks after it (#1565).

### Security

- tmux sessions and downloads treat names that come from outside, such as a directory's or a server's, as plain text.

### Removed

- `tools/ci/check-theme-contrast.py` and `tools/ci/bench-zsh-slo.sh`: `audit-palettes.py` and `perf-ab-shells.sh` check the same things on every change.

## [0.2.575] - 2026-12-28

### Fixed

- `install.sh` run from a dotfiles release that mise installed applies that release. Without an exported `SOURCE_DIR` it applied `~/.dotfiles` whenever that checkout existed, and the documented commands did not export it (#1560).
- `install.sh` checks the version of the chezmoi it is about to run and replaces one older than 2.75.0 with the checksum-verified release. An old copy in `~/.local/bin` hid a current one and stopped the apply on a template error (#1560).

## [0.2.574] - 2026-12-27

### Added

- `dot ai` installs, runs, updates and signs in to the Perplexity CLI, and `~/.codex/AGENTS.md` and `~/.perplexity/AGENTS.md` point both tools at the standards in `~/Code`, now at 0.0.26 (#1554).
- `dot-policy` refuses shell commands that would delete, move or change permissions in a system directory, and reads an unset variable as empty when it checks (#1551).
- The `Perf Baseline` workflow takes a `base` commit on a manual run, for bisecting a slower shell startup (#1556).

### Changed

- The themes, the GNOME script and the bar use `Adwaita-Tray`, an icon theme the dotfiles ship, instead of Papirus, which they never installed (#1552).
- corralctl moves to 0.0.68, which sees uncommitted changes in linked worktrees before it prunes (GHSA-32mg-jg66-g5f7) (#1556).
- draft moves from 0.0.59 to 0.0.62. A forced engine that is not installed now exits 2 instead of falling back to Ollama, `--offline` prints a quoting digest unless `--skeleton article` is given, and `draft check --fail-on any` can fail on references it passed before (#1557, #1559).
- The GitHub Actions, fuzz base images and Neovim plugins move to their current versions (#1549).

### Fixed

- The shell startup gate compares two versions. The runner's `XDG_CONFIG_HOME` made chezmoi apply the PR's tree to both sides, so it could not fail, and the weekly run reported slow runners as regressions (#1555, #1556).
- The bar's widgets have a solid background, so its icons and text stay readable in light and dark mode (#1553).
- `branch-cleanup.sh` works when its root is a symbolic link (#1559).
- `corralctl-gitea-mirror.sh` copies each repository's description, website, topics and flags as well as its branches, and lifts and restores the archived flag around a push. The daily run also mirrors the organisations named in `CORRAL_GITEA_ORGS` (#1558).

### Security

- hono moves to 4.13.26 in the pinned MCP servers (GHSA-fchq-xxfc-3c5m) (#1550).

## [0.2.573] - 2026-12-20

### Changed

- corralctl moves to 0.0.67 in the mise pin, the chezmoi data and the MCP registry (#1542).

### Fixed

- `dot cli hook install` wires the agent hooks to `~/.local/bin/dot`, the launcher chezmoi repoints on each apply, instead of mise's versioned install, so the hooks survive a dotfiles upgrade and `dot doctor` no longer reports correctly wired hooks as not wired (#1543).

## [0.2.572] - 2026-12-19

### Changed

- `~/Code` is seeded from standards 0.0.24 (#1538), and the `standards-sync` pin moves to 0.0.25.
- The cold-start bench gates on the fastest of 11 runs after 2 untimed warm-ups, not the median, so runner noise no longer fails it while a run that is slow throughout still does (#1540).

### Fixed

- `dot ai update` repairs dangling native AI tool symlinks (#1538).
- Declining the Nerd Font prompt exits 0 (#1538).
- `~/.gitconfig` is reconciled through a chezmoi modify-template, so edits by `gh auth setup-git` no longer halt `dot system update` (#1538).
- The Goose installer hash is re-pinned, and the plist lint and bundle render tests are host-hermetic (#1538).
- The rpm install route lints the built package with `rpmlint --strict` and fails on any finding, in place of ignoring them (F91, #1539).
- A race in the `ai update` keepalive test that failed about one run in four (#1539).

## [0.2.571] - 2026-12-18

### Added

- Reproducible release archives: `tools/ci/check-reproducible-archive.py` builds the archive twice with `SOURCE_DATE_EPOCH` and requires identical bytes (#1529).
- Property and metamorphic tests, a generated API reference (`docs/reference/API.md`, `tools/docs/gen_api_reference.py`) and migration guides from home-manager, oh-my-zsh/prezto, omarchy and mackup (#1529).
- State log retention in `dot system clean --logs`: 14 days for recordings, 90 days for cost and audit logs (#1531).
- Pre-built, signed Go helpers (`dot-ui`, `dot-ai-tui`, `dot-mcp`, `dot-policy`) with fail-closed Sigstore verification, plus Rust supply-chain, OSV lockfile and zsh startup SLO gates (#1532).
- `dot cli new`, MCP drift and WCAG 2.2 theme-contrast checks, and transactional apply generations (#1532).
- OpenTelemetry GenAI span export and a network-egress isolation harness (#1533).
- Family release preflight (`tools/release/family-release.sh`), run-once migrations (`lib/dot/migrations.sh`) and a signed Fleet posture generator (#1535).

### Changed

- `~/Code` holds plain copies of the released standards, never links into the standards clone: chezmoi seeds a missing or linked file and leaves an existing one to `standards-sync --push` (#1536).
- standards-sync 0.0.23, chezmoi 2.75.0 (installers, CI, containers), golangci-lint 2.16.0, wasmtime 51.0.1, minisign 2.0.1, crush 1.0.0, codex 0.175.0, copilot 1.0.124, qwen-code 0.29.9, uv 0.13.14, PowerShell 7.7.1 and the rest of the exact pins at their newest releases past the 7-day age (#1535, #1536, #1537).
- Complexity baselines: shell 170 to 121 units, Go 101 to 98 functions; the source-grep test baseline is empty (#1529, #1531, #1533, #1534, #1535, #1537).

### Removed

- `cline` leaves the AI roster and the default pins: its npm tree now pulls `@vercel/oidc` 6.x, published without the provenance earlier releases carried, which mise's trust policy refuses (#1537).

### Fixed

- `dot doctor` accepts `dot` from the mise-installed release and the copilot pin warning is gone (#1525).
- The perf baseline is recorded and regression issues are opened only by scheduled and manual runs, never by pull requests (#1530).
- The `standards_repo` default no longer points at `~/Code`, which made `standards-sync` read its own targets (#1535).

## [0.2.570] - 2026-12-14

### Added

- DankMaterialShell (DMS) & Niri desktop integration: synced DMS configs, matugen templates, solar/time daylight mode (`lib/dot/theme-dms.sh`), desktop doctor checks (`lib/dot/doctor-desktop.sh`), and unit tests, gated on both `linux_desktop` and `dms` feature flags.
- Draft house style rendering from `draft_style_*` data (#1509, folded into #1518).
- Single-release-PR funnel enforcement (`tools/ci/check-release-funnel.py`), release-to-release CLI/schema/Go breakage gate (`tools/ci/check-breakage.py`), offline single-flag chezmoi dry-run matrix (`tools/ci/feature-matrix.py`), same-runner interleaved A/B performance gate with bootstrap 95% CI (`tools/ci/perf-ab.py`), and benchmark validity checker (`tools/ci/check-bench-validity.py`).
- Cross-OS CLI differential test (`tools/ci/diff-cli-transcripts.py`), `dot doctor --json` schema (`schemas/cli/doctor.v1.schema.json`), `dot` PATH shadow check (`_doctor_path_shadow`), and `ADR-019` family repository split record.
- Native Debian (`.deb` via `pkg/deb/build-deb.sh`) and Fedora/RHEL (`.rpm` via `pkg/rpm/dot.spec`) packaging recipes, strict `brew audit --strict`, `nix flake check`, Arch `namcap`, and live `.deb`/`.rpm` install/verify/uninstall legs in `install-routes.yml`.
- 12-lockfile dependency baseline ratchet (`supply-chain/dependency-baseline.tsv`, `tools/ci/check-dependency-baseline.py`), `supply-chain/go-policy.md`, and root `PRIVACY.md`.

### Changed

- Adopted Keep a Changelog 1.1.0 headings (`## [X.Y.Z] - YYYY-MM-DD`) and comparison links across `CHANGELOG.md`, enforced by `tools/ci/check-changelog.py` in `doc-drift.yml`.
- Raised PR mutation gate from 80% to 90% and behavioural coverage floor from 96% to 97%, expanded `coverage.yml` and `shfmt` targets to cover `plugins/`, `lib/`, `bin/`, and `tools/ci/`.
- Added zero-fork fast path for `dot --version` / `-V` in `bin/dot`, inline `RESULTS` invariant checking in `tests/framework/test_runner.sh` (`147s -> 0.53s`), and per-script elapsed timing in `install/lib/provision.sh`.
- Trimmed `README.md` to under 450 lines with CI ceiling enforcement, updated `docs/IMPLEMENTATION-PLAN.md` to the 14-section standard, updated `macos-15` toolchain pin, and added `dry_run` + draft-first `release: [created]` prep across release workflows.
- Unified dual-license metadata (`Apache-2.0 OR MIT`) across Homebrew, Scoop, AUR, Debian, and RPM packaging recipes.

### Fixed

- `dot ai` refuses unknown near-miss verbs (e.g. `dot ai upgrade`, `dot ai instal`, `dot ai ls`) with exit 2 and a suggestion instead of invoking a model call.
- Fixed silent-zero RSS paths in `benches/benchmark_runner.sh` and removed crash-hiding `-i` flags from `benches/bench.sh` and `benches/dot_command_bench.sh`.
- Enforced `dotfiles <version>` release titles on `release: [published]` with `--fix-title` support in `tools/ci/check-release-notes.py`, and raised release-asset smoke polling to 15 minutes.
- Removed duplicate `.github/CODE-OF-CONDUCT.md` and `.github/CONTRIBUTING.md`.

### Security

- Synced `bin/dot-bootstrap` pinned release signers with `KEYS.asc` and added fail-closed Sigstore verification (`download_verified_sigstore_asset` in `lib/dot/verified-download.sh`).
- Digest-pinned the remaining Dockerfile (`fuzz/oss-fuzz/Dockerfile`, 9/9 pinned), added `go mod verify` to `govulncheck.yml`, raised disclosure key expiry threshold to 60 days (fail-closed in CI), made `verify-gpg-wkd.yml` fail closed on WKD outage, and completed `SECURITY.md` disclosure policy clauses.

## [0.2.569] - 2026-12-12

### Fixed

- A mise-installed release applies again. The v0.2.568 archive left out five files outside `defaults/` that the man page and completion run scripts hash and run (`schemas/cli/flags.json`, `schemas/cli/domains.json`, `tools/docs/gen_manpages.py`, `tools/docs/gen_completions.py`, `tools/docs/man/dot.1.in`), so an apply from it stopped at `36-dot-manpages.sh` with "error calling include: open …/schemas/cli/flags.json: no such file or directory". The archive now carries them, and the release tests render every template from the staged archive with a dry-run apply.

## [0.2.568] - 2026-12-12

### Added

- mise can install and upgrade the dotfiles. The release archive `dot-<version>.tar.gz` now carries the whole chezmoi source (`defaults/`, `install/`, `install.sh`), so `mise use -g --pin 'github:sebastienrousseau/dotfiles[asset_pattern=dot-*.tar.gz,minimum_release_age=0s]@0.2.568'` installs an attestation-checked release, and that release's own `install.sh`, run with `SOURCE_DIR="$(mise where github:sebastienrousseau/dotfiles)"`, applies it in place. On such a machine `dot system update` moves the mise pin to the newest release and applies it, with no git involved; `~/.dotfiles` stays a development checkout (`dot config apply --source ~/.dotfiles` applies work from it). See the manual's install methods.
- `dot ai update [tool] [--yes]` updates every installed roster tool, agents and suite tools alike, by the route that installs it. A mise tool's pin moves to its newest release past mise's age gate in `[ai_tools]` and mise's conf.d together, in the dotfiles checkout (commit it); conf.d is deployed and `mise install` installs the pin. A native tool reruns its verified installer (#1510).
- Fish gets the agent session wrapper zsh has (`conf.d/46-agent-session.fish`): interactive `agy`, `claude`, `codex` and `gemini` run through `dot-agent-session`, in a tmux session named after the repository (#1515).
- `assert_not_contains` in `tests/framework/assertions.sh`. Suites that called it without defining it got "command not found" and counted nothing.

### Changed

- Go moves to 1.26.12 (every `go.mod` toolchain, `mise.toml` and `mise.lock`) for GO-2026-7049, GO-2026-7051 and GO-2026-7052 in `net/http` (#1512).
- Every mise-installed AI tool is pinned in mise's conf.d: Crush and herdr join it. A stale `mise use -g` pin in the global config, which outranks conf.d, is removed on update.
- ShellGPT (`sgpt`) and Mistral Vibe (`vibe`) leave the AI roster: neither had an installer. `dot sgpt`, `dot vibe` and `dot ai run sgpt|vibe` are gone.

### Fixed

- `dot ai install codex` and `dot ai update` installed a second Codex: the roster said `npm:@openai/codex` while conf.d pins `codex`, so they ran `mise use -g npm:@openai/codex@…` and froze it in `~/.config/mise/config.toml`. The roster, `[ai_tools]` and conf.d all say `codex` (#1510).
- The pre-push hook checks only the commits a push sends for signatures. A new branch was checked against all of history, so the 323 unsigned commits main kept from before signing was required blocked every new branch; it now checks what no remote-tracking ref holds, and a known remote tip still checks `<remote>..<local>` (#1513).
- `test_nvim_palette.sh` skips Neovim 0.13's built-in `Ignore` group, and `test_reinit_prompt_keeps_identity.sh` runs `script -c` under bash when the login shell is Fish (#1515).
- A release installed through mise is upgraded by `dot system update` without git, so it no longer stops at "Dotfiles branch … has no upstream" when `~/.dotfiles` sits on a local branch. A git checkout still follows its branch's upstream.

## [0.2.567] - 2026-12-09

### Added

- A README demo (`AGENTS.md` section 7.1.1): `.github/demo.tape` and `make demo` render `.github/demo.gif` with VHS, running the real `dot help`, `dot theme show`, `dot theme list` and `dot agent mode` from this checkout in a scratch home under `build/demo`, with no network service. The README shows it from cloudcdn.pro.
- `docs/COMPARISON.md` (the full comparison matrix and its evidence), `docs/BENCHMARKS.md` (the benchmark methodology and results, moved from the README), `docs/POLICIES.md` (versioning, minimum toolchain and deprecation policy) and `docs/ASSURANCE.md` (the quality evidence and the security controls by surface, moved from the README), each in the site's table of contents.
- `tests/unit/nushell/test_nushell_parses.sh` parses every `.nu` file with templates rendered and starts nu as a login shell from the repository's files in a scratch home; `Lint / Nushell` runs it instead of printing a line.
- `tests/regression/test_reinit_prompt_keeps_identity.sh` renders `.chezmoi.toml.tmpl` under a pseudo-terminal with every prompt answered by Enter.

### Changed

- The README follows `README-TEMPLATE.md` throughout: the template's badge row (build, registry, docs, Scorecard, license, minimum toolchain), the demo, the grouped contents block, the template's table layouts for the ecosystem, capabilities, comparison and benchmarks, and the closing `SECURITY.md` pointer. Subsections the template does not have moved out whole: installing the pieces and the per-host links to `docs/ECOSYSTEM.md`, fuzzing, the hardening gates and the workflow table to `DEVELOPMENT.md`, the evidence and security controls to `docs/ASSURANCE.md`. The Version, Downloads, Codespaces and Best Practices badges are gone from the row (Best Practices is cited under Security), so `scripts/verify-release-versions` no longer checks a badge; the pinned install snippet still ties the README to the release.
- `corralctl-gitea-mirror.sh` converges the NAS Gitea mirror with `corralctl sync --exact --verify` instead of its own Gitea API calls and forced pushes, and no longer swallows corralctl's exit code (#1503). Each mirror clone records GitHub's visibility in `.git/corral-state.json` and GitHub's default branch as `HEAD` and `origin/HEAD`.
- Pinned corralctl `0.0.58` to `0.0.66` in `.chezmoidata.toml`, `mcp-registry.json` and the mise config: `sync` no longer skips a clone whose `HEAD` names a branch renamed upstream, and `sync --dry-run` reads each destination.
- Pinned draft `0.0.50` to `0.0.58` and set `DRAFT_MODEL = "qwen3.5:4b"`: the default `gemma3:4b` is not pulled on this workstation, so `--second-gate` failed on every call (#1506).

### Fixed

- Nushell starts under the pinned nu 0.117.0 again: `cached_eval.nu` used the removed `get -i`, `env.nu` read the dropped `sys host` `arch`, and the bash alias bridge was quoted so its own single quotes broke it. Aliases named after a Nushell built-in get `^`, `$NAME` becomes `$env.NAME`, and aliases to `source` are skipped; 852 aliases bridge.
- `ci.yml`'s `config` path filter matched `dot_*/**`, which no longer exists since the source moved under `defaults/`, so Lint / Nushell, Lint / Fish, Lint / Chezmoidata Schema, Test / Linux and Quality / Nix ran only on the schedule. It matches `defaults/dot_*/**` and the Nushell tests.
- An interactive `chezmoi init` re-run keeps the stored identity: each prompt offers the stored value as its default instead of a placeholder, so pressing Enter no longer writes "Your Name" into `~/.gitconfig`.
- `validate-examples.sh` runs the examples with mise's installed tools rather than its shims, which under the examples' throwaway `HOME` downloaded python on every call (#1505).
- The mirror script refuses a directory at the visibility record's path (on btrfs, `mv -f` moved the record into it and reported success) and stays portable to BSD `mv` and `wc` on macOS.
- CI survives the runner images of 2026-12-07. On windows-2025, Git Bash has no `unzip`, so `install-chezmoi-verified.sh` stopped before installing chezmoi and PowerShell Contract failed: the checksummed zip is now extracted with Windows' own `tar.exe` when `unzip` is missing. On ubuntu-26.04, apt could not locate `minisign`, which failed Security / Dependency Audit: it now installs through `tools/ci/install-tools.sh`, which falls back to minisign 0.12's release, pinned by SHA-256 and taking the x86_64 binary by its path in the archive.

## [0.2.566] - 2026-12-07

### Added

- `defaults/dot_claude/CLAUDE.md` gains Images and Websites rules: every image and photo is served only from cloudcdn.pro, which stays reachable by crates.io, docs.rs and GitHub's image proxy (no bot challenges), and every website is hosted on Cloudflare Workers static assets as `WEBSITE-STANDARD.md` section 1 says, not GitHub Pages (from #1501).
- `tools/ci/check-release-notes.py` and the nightly `release-notes-audit.yml` (WP-L4.6): each of the latest five releases is checked for its `dotfiles <version>` title, the Highlights, What's Changed and Checksums sections in that order, a Checksums block that matches GitHub's own SHA-256 digest of every asset, a closing Full Changelog link and no em dash. A missing or stale Checksums section, or a Full Changelog line that is not last, is corrected with `gh release edit`; anything else fails the job. v0.2.562 and v0.2.563 shipped without Checksums, as v0.2.555 and v0.2.556 had (F29).

### Changed

- Synchronized the lockstep `0.2.566` release across `dotfiles`, `dot-top`, and `dotfiles.github.io` (ADR-021).
- Bumped mise pins in `defaults/dot_config/mise/conf.d/00-dotfiles.toml` to the versions in use on the maintainer's machine, each past the seven-day release age: `govulncheck` `1.9.0` to `1.10.0`, `uv` `0.13.7` to `0.13.9`, `npm:eslint_d` `15.1.0` to `15.1.1` and `npm:typescript-language-server` `6.0.3` to `6.1.0`. `golangci-lint` stays at CI's `2.13.2`: `2.15.0` scores five baselined Go functions higher on cognitive complexity, which fails the Go ratchet. `opencode` stays on its pinned `1.x` line: the `2.x` tags in its repository are a separate product.

### Fixed

- The nightly `beta-testing` and `extended-tests` legs of `ci-enforced.yml` exported `USE_BETA_VERSIONS` and `RUN_EXTENDED`, which nothing reads, so both ran the same suite; they are one `full-suite` leg (F80).
- Resolved roster aliases through `ai_roster_bin` in `_ai_install_todo` (`plugins/ai/libexec/ai/ai-commands.sh`) so `dot ai install hc` and `dot ai install cl` map to `herdr-core` and `claude` instead of reporting no installer, and `dot ai install continue` maps to `cn` instead of matching bash's `continue` builtin.

## [0.2.565] - 2026-12-07

### Changed

- Bumped `pipx:standards-sync` in `defaults/dot_config/mise/conf.d/00-dotfiles.toml` from `0.0.17` to `0.0.18` to align with `standards` `v0.0.18`.

### Fixed

- Audited `https://releases.herdr.dev/core/install.sh` (127-line POSIX `sh` installer with `latest.json` tarball SHA-256 verification and macOS Apple `codesign` Team ID `2W9652Q7QR` verification) and updated its pinned SHA-256 in `security/remote-installers.sha256` so `dot ai install herdr-core` installs `hc` `0.1.23` cleanly.

## [0.2.564] - 2026-12-07

### Added

- `dot-agent-session` (`defaults/dot_local/bin/executable_dot-agent-session`), interactive zsh wrappers in `defaults/dot_config/zsh/rc.d/46-agent-session.zsh`, and `dot ai chat` routing so interactive `agy`, `claude`, `codex`, and `gemini` launches run inside a `tmux` session named after the active repository (`AGENTS.md` sections 10.1 and 10.2), with exact `=<name>:` session targeting and a detached wait when `@continuum-restore` runs on a cold `tmux` server start.

### Changed

- Synced all eight `standards` `v0.0.17`/`v0.0.18` files into `defaults/Code/` (adding `IMPLEMENTATION-PLAN-TEMPLATE.md`, `MCP-SERVER-STANDARD.md`, and `WEBSITE-STANDARD.md`), bumped `pipx:standards-sync` to `0.0.17`, updated `.chezmoiignore.tmpl` and `install/migrate/link-standards.sh` to cover all eight files, and linked `~/.gemini/GEMINI.md` and `~/.gemini/config/GEMINI.md` to `~/Code/GEMINI.md`.
- Updated GitHub Actions, ClusterFuzzLite Go builder image, `dot-ai-tui`/`dot-ui` Go modules, Neovim plugin lockfile, and `dot-sys` transitive dev-dependency `serde_json` to `1.0.157` (`RUSTSEC-2026-0649`, `RUSTSEC-2026-0650`).

### Fixed

- Replaced the legacy redirected NIST SP 800-61 Rev. 2 URL in `docs/security/INCIDENT_RESPONSE.md` with its direct `/pubs/sp/800/61/r2/final` URL (#1493).

## [0.2.563] - 2026-12-05

### Changed

- The npm install route in `install-routes.yml` installs the tarball it packs with `npm install -g --offline`: the package has no dependencies, so nothing is fetched, and a dependency added later fails the step instead of reaching the registry. `docs/security/SCORECARD.md` records Scorecard's Pinned-Dependencies alert on that line as a false positive.
- `pre-commit-audit.sh` checks the README signature in its own function, `check_readme_signature`, which keeps the hook's top level under its complexity limit.
- The complexity baseline records this release's decreases (`check_system`, `check_encryption`, `print_summary`, the audit hook's top level) and earlier ones that were never recorded; no value goes up.

### Fixed

- 33 `cmd | grep -q` tests in 20 scripts could read a match as no match under `pipefail`: `grep -q` exits at the first match and the writer dies of SIGPIPE. grep now reads a here-string or a process substitution (shellcheck 0.12.0's SC2337), and `cp -r` is `cp -R` (SC2336). The pre-push suite's portability check failed on any host with shellcheck 0.12.0.
- `dot security score` counted a stopped firewalld as a working firewall: `firewall-cmd --state` prints "not running", which contains "running".
- `test_rustup_provision` named its fixture homes with `$RANDOM`; a repeated number reused a home holding an earlier run's rustup and failed the download check.

## [0.2.562] - 2026-12-04

### Added

- `dot system icloud status` and `dot system icloud apply`: which macOS home folders link to iCloud Drive and why the others do not, and linking whatever is safe now. Both run the chezmoi hook itself (`status` as a dry run), so they cannot disagree with it; `dot doctor` shows the counts. The hook ends each run with a counted summary, caps its log at 256 KiB and writes nothing when opted out.
- `install-routes.yml` installs `dot` through Homebrew, Scoop, Nix (a new `packages.dot` in the root flake) and npm from the release PR's commit, and fails unless each reports the release version.
- `tools/ci/verify-release-tag.sh` and `verify-release-tag.yml`: a release tag is checked against the signers `install.sh` embeds, right after `scripts/ops/release.sh` creates it (a tag that fails is deleted before it is pushed) and again on every pushed tag. v0.2.558 shipped uninstallable this way.
- `docs/IMPLEMENTATION-PLAN.md`, the implementation plan, checked by Doc Drift for its title, dates and review date.

### Changed

- The man pages and shell completions are generated, not committed: `make`, the release archive and `chezmoi apply` produce `dot.1` and the 17 `dot-<domain>.1` pages, and chezmoi generates the bash, zsh, fish and nushell completions where each shell looks (PowerShell's profile regenerates its own). The 18 committed pages and five committed completion scripts are gone.
- The archive's `make install` installs every man page, not only `dot.1`, and the checkout install runs the same archive Makefile. The install smoke checks the exact installed tree against `tests/fixtures/install-tree.txt`, now on Alpine too, and fails when `make uninstall` leaves a file behind.
- `version-sync.sh` keeps a line marked `version-sync:keep` instead of excluding whole files, so the 22 files once skipped follow the release everywhere else.
- `~/Drop` and `~/Safe` link to iCloud Drive again.
- No workflow discards the test suite's exit code; Compliance Guard refuses `|| true` on a suite run.
- ssg is pinned in its own mise file, `~/.config/mise/conf.d/10-static-sites.toml`, deployed only with the new `features.static_sites` flag: mise compiles it from source, about 8 minutes, which put the README drill over its budget. A host that builds the static websites sets `static_sites = true` under `[data.features]` before applying, or `ssg` drops off its PATH.

### Fixed

- `man dot` after `chezmoi apply` printed only "See the file ...": the deployed page was a `.so` stub pointing at a path that never existed.
- `dot <Tab>` in zsh after `chezmoi apply` completed nothing: the deployed `_dot` sourced a path that never existed.
- The install tutorial downloaded one release and verified another's archive.
- markdownlint runs in local commits again: the pre-commit hook installs Node from the LTS line, not "latest", which nodeenv could not parse.
- The flake's `dot` package builds in the Nix sandbox, which has no `/usr/bin/env`.
- The test framework drops the developer's SSH agent, so a fixture commit no longer waits on a Touch ID prompt nobody sees; the live schedule test waits for the maintenance run's lock before turning the schedule off.

## [0.2.561] - 2026-12-02

### Changed

- The global `commit-msg` hook adds `Assisted-by: <agent>:<model>` only in the owner's own repositories: never under `~/Code/Forks` or in a repository with any remote that is not the owner's, so it no longer reaches upstream projects, some of which (Go, Kubernetes) forbid AI trailers. The owner is read from `attribution.owner` (the old `euxis.brandingOwner` still works). The hook describes the trailer as the owner's own convention: the Linux kernel, whose January 2026 format it follows, removed the trailer on 2026-10-14.

### Removed

- The EUXIS branding footer ("THE ARCHITECT ... / THE ENGINE ...") is no longer added to commit messages or required in pull request descriptions. It was the same on every commit, so it carried no information about any one of them and proved nothing anyone could not type. Its leading `---` line made `git format-patch` and `git am` drop every trailer after it, `Signed-off-by` included, and when the hook fell back to appending it after the trailers, git no longer parsed them: 97 commits across the owner's repositories already had an unparsable sign-off. The global `commit-msg` hook no longer inserts it, the repository's own `prepare-commit-msg` that appended it is gone (`scripts/git-hooks/install.sh` removes an installed copy, and only that one), and the `pr-signature.yml` workflow and its required check go with the PR template's signature block. Existing commits are not rewritten. The README credit stays: the brand belongs there, not in commit history.

### Fixed

- chezmoi deploys `~/.config/karabiner` as `0700`. Karabiner-Elements 17 makes the directory private when it installs or starts, so after the upgrade every Mac reported "chezmoi state drifted", and `chezmoi apply` loosened it to `0755` until Karabiner tightened it again. `karabiner.json` stays `0644`.

## [0.2.560] - 2026-12-01

### Added

- mise installs euxis 0.0.19, and chezmoi fetches the `data/` tree it reads at run time (playbooks, router, branding) into `~/.euxis/data` from the source archive of the same tag; the release archive ships only the binary, so without it every `euxis check` stopped at "Invalid Manifest". The external reads the version from the mise pin, so the binary and its data cannot drift, and is not `exact`, so the state euxis writes under `data/runtime` survives an apply.

### Changed

- The nightly `corralctl-sync.sh` run no longer clones forks (`--include-forks=false`). Every run re-cloned all 16 forks into `~/Code/Forks`, about 11 GB, even after they had been deleted on purpose. Forks already on disk are left alone; clone one by hand when it is needed.

### Fixed

- `mise upgrade` printed "No solution found when resolving dependencies" for `pipx:standards-sync` during its first week on PyPI: the global 7-day `minimum_release_age` became uv's `exclude-newer` and hid the pinned 0.0.16. It is first-party, so it is now exempt (`minimum_release_age = "0s"`), as the `github:sebastienrousseau/*` pins already were.
- CI's toolchain job installs with mise's lockfile off. On a fresh runner mise recorded linux-x64 checksums that did not match the release assets, a different set of tools each run, so the job failed whenever it ran; the per-tool checksum and signature checks still run.
- Tests no longer read the developer's zsh config or hang on a stuck host tool. The test framework drops an inherited `ZDOTDIR`, as it already did the XDG directories, so the `zsh -i` that `prewarm.sh` starts under a sandboxed HOME stopped loading the real `~/.config/zsh`. `prewarm.sh` runs each host tool (shell init, mise's warm-up, completions) under `dot_probe` with a 30-second limit (`DOTFILES_PREWARM_TIMEOUT`): one that never answers is skipped instead of stalling `chezmoi apply` or a test, and a completion file is replaced only by complete, non-empty output.

### Security

- `dot-mcp`'s Node servers resolve `cross-spawn` 7.1.2, and `package.json` pins it in `overrides` so no affected version can resolve. 7.0.6 was open to command injection on Windows when spawning batch files (GHSA-ghv9-86vm-4v8m, critical, fixed in 7.1.0).

## [0.2.559] - 2026-12-01

### Fixed

- `install.sh` could not install v0.2.558: the tag was signed with a Secretive (Secure Enclave) key, which the release signers in `KEYS.asc` and embedded in `install.sh` did not list, so every install stopped at the signature check and nothing was installed. Both Macs' Secretive keys (rousseau-mb-neo, rousseau-mbp-m1) are now release signers, and a test requires every Secretive key in `allowed_signers` to be one. Install v0.2.559 or later; v0.2.558's own installer still rejects its tag.

## [0.2.558] - 2026-11-30

### Changed

- A Secretive key (Secure Enclave, Touch ID for each use) is used on macOS once `~/.ssh/secretive.pub` exists. ssh goes through Secretive's agent and offers that key first, with the file key as a fallback. zsh, bash and fish point `SSH_AUTH_SOCK` at the agent, so git commit signing reaches the key; fish does this before its interactive-only check. git signs with `~/.ssh/secretive.pub` unless `chezmoi.toml` names a key other than the default `id_ed25519`. `Brewfile.cask` installs Secretive (32 casks). Machines without the file are unchanged.
- `Brewfile` and `Brewfile.cask` no longer install Ghostty (`ghostty`). An existing install is left alone, and the Ghostty config and theme sync stay for hosts that install it another way.

### Fixed

- Parallel Rust test builds on Linux no longer get killed for running out of memory: cargo links with `lld` when `ld.lld` is installed. GNU `ld` takes about 0.5 GB per link, so `jobs = -1` ran 12 or more links at once and systemd-oomd killed the terminal. Full parallelism is kept, and macOS is unchanged.
- `test_ssh_secretive.sh` covers a Secretive agent socket without `~/.ssh/secretive.pub` and the reverse, so the mutation gate catches a broken `&&` in the zsh, bash and fish checks. It also carries the `Regression for:` header the traceability hook requires.

## [0.2.557] - 2026-11-30

### Changed

- chezmoi now deploys `~/.ssh/config` on every machine; it was ignored, so the hardened template reached none. The file is `0600` (`private_config.tmpl`) and ships `~/.ssh/cm` for multiplexing. Per-host settings stay in `~/.ssh/config.d/*.conf`, which is still ignored and is included. The first `chezmoi apply` replaces a hand-kept `~/.ssh/config`: run `chezmoi diff ~/.ssh/config` first and move anything host-specific into `config.d`. On Windows the config leaves out `ControlMaster`, which Win32-OpenSSH cannot use. On macOS and Linux it carries colima's `Include` line, so colima and chezmoi stop rewriting each other.
- The SSH config prefers hybrid post-quantum key exchange (`mlkem768x25519`, `sntrup761x25519`) wherever the local OpenSSH supports it, so recorded sessions can't be decrypted later by a quantum computer. It used to pin classical `curve25519` only. It now removes the weak families (`ecdh-sha2-*`, `diffie-hellman-*`) from each OpenSSH's own defaults instead of naming algorithms, because naming `mlkem768x25519-sha256` is a fatal `Bad SSH2 KexAlgorithms` on OpenSSH before 9.9 (Ubuntu 22.04 and 24.04). Checked on OpenSSH 8.0, 8.9, 9.6, 9.9 and 10.5.
- A FIDO2 key at `~/.ssh/id_ed25519_sk` is tried before `~/.ssh/id_ed25519`. It is rendered only where the file exists, because OpenSSH prints `no such identity` on every connection otherwise; re-run `chezmoi apply` after creating one.
- `Brewfile` and `Brewfile.cask` no longer install Ice (`jordanbaird-ice`), so `Brewfile.cask` has 32 casks. An existing install is left alone.
- `allowed_signers` trusts the Secretive (Secure Enclave) signing key of rousseau-mb-neo (`ecdsa-sha2-nistp256`, `rousseau-mb-neo-secretive`), so `merge.verifySignatures` accepts the commits it signs. The machine's older ed25519 key stays trusted for past commits.
- Dependencies: the GitHub Actions minor and patch group (11 updates, #1474), `github.com/charmbracelet/x/ansi` 0.11.10 in dot-ai-tui (#1477), the `oss-fuzz-base/base-builder-go` image for ClusterFuzzLite (#1476), and the lazy.nvim lockfile (copilot.lua, gitsigns.nvim, indent-blankline.nvim, nvim-lspconfig, nvim-scrollbar, nvim-tree.lua, nvim-treesitter, tokyonight; #1478).

### Fixed

- The macOS SSH config was a fatal `Bad configuration option: usekeychain` for any OpenSSH other than Apple's, such as Homebrew's, which macOS needs for FIDO2 keys. It now sets `IgnoreUnknown UseKeychain` first.
- `test_vibe_delegate_run.sh` failed on a host that signs commits (`commit.gpgsign = true`), and so blocked every push there: its fixture commit read the user's global git config and asked for the signing key. The fixture now commits with signing off, as the other fixtures do.
- `dot-ai-proxy status`, `stop` and `start` also find an AI gateway that a release from before the state move started, which keeps its pid in `~/.local/state/dotfiles/ai-serve/serve.pid` until it stops. Before, status said it was not running and stop did nothing, while the state migration and `dot doctor` waited for it to stop and told the user to run `dot-ai-proxy stop`, so the move could never finish. A pid file holding anything but a number above 1 no longer counts as a running gateway (`kill -0 -1` and `kill -0 0` succeed), and `stop` refuses to signal such a pid even if that check slips, since `kill -1` signals every process the user owns.
- The mutation gate (`tools/ci/mutation-test.py`) runs each test in its own PID namespace and refuses to run where it cannot start one (`DOT_MUTATION_UNSANDBOXED=1` overrides that on a throwaway machine). A mutant that dropped the anchor of the pid check above turned `stop` into `kill -9 -1`: run locally it ended the desktop session, and in CI it killed the runner agent, so `Test / Mutation` hung until its timeout. The CI job allows the unprivileged user namespace that Ubuntu 24.04 blocks.
- A re-init (`chezmoi init`, `dot config init`) dropped every per-host override set by hand in `~/.config/chezmoi/chezmoi.toml`: `machine`, `[data.features]` (so `gui_apps = true`, as v0.2.556 says to set it, was lost), `[data.ollama]`, `[data.aliases.buckets]`, `[data.secrets.policy]` and the rest. `.chezmoi.toml.tmpl` wrote only the keys it prompts for and a few carried over by name; it now carries over every stored key it does not write itself, scalars inside `[data]` and tables at the end, and the result is one valid TOML document.
- `dot doctor` warned of a startup latency over threshold when run where mise's shims come first on `PATH` (a script, cron, a non-interactive shell): `benches/bench.sh` timed the shim, which re-executes mise before the shell (nu: 121 ms against 20 ms direct, over its 60 ms gate). It now times the binary mise runs.
- Every run of the test suite, and so every pre-push, rewrote the checkout's `.git/hooks/pre-commit`, `pre-push` and `prepare-commit-msg`: the coverage sweep ran `scripts/git-hooks/install.sh` with `--help`, no argument and an invalid flag, and the installer ignored its arguments and installed into the live checkout. A `pre-commit install` as `CONTRIBUTING.md` describes was undone each time. The sweep no longer runs the installer, and the installer prints its usage on `--help` and refuses any other argument, writing nothing.
- The nightly mutation run (`mutation-nightly.yml`) stopped before testing any mutant: Ubuntu 24.04 runners block the unprivileged user namespace its sandbox needs. It now allows it, as the pull-request mutation job already did.
- `test_perf_gate_calibration.sh` failed one flake-detector run in five on macOS: a load spike slowed the gated command 3.6x while the calibration read 2.1x. The slow-runner scenario keeps the first pass of up to three attempts, like the minimum-of-three baseline; the regression and cap scenarios stay single-shot.

## [0.2.556] - 2026-11-29

### Changed

- A fresh macOS `install.sh --provision` no longer installs the 33 GUI apps in `Brewfile.cask` (terminals, editors, utilities, mactex): their downloads took 6 to 17 minutes, and on a slow day the README's drill ran past its time limit. They are behind the `gui_apps` feature flag (off by default; set it under `[data.features]` in `~/.config/chezmoi/chezmoi.toml`). `Brewfile.cli` is still installed. Apps already installed stay.
- The shared `AGENTS.md` (installed as `~/Code/AGENTS.md`) follows standards 0.0.16: section 11 keeps dependencies to the strict minimum and section 12 states the four principles, with pointers from `GEMINI.md` and `REPO-STANDARD.md`. mise installs `standards-sync` 0.0.16.

### Fixed

- `scripts/version-sync.sh` run in a shallow clone left the previous release's installer digest in the README without a word, since a shallow clone without the new tag cannot compute it; CI's Sync Versions then had to correct the v0.2.555 and v0.2.556 release commits. It now refuses to write and says to run `git fetch --unshallow --tags`.
- Two tests failed on Linux distributions that package rustup or mise in `/usr/bin` (Arch and CachyOS do): `test_runner_hermetic.sh` hid rustup by dropping every PATH directory holding one, which dropped `/usr/bin` and with it bash and cat, and `test_provision_ai_tools_order.sh` found `/usr/bin/mise` in its without-mise case. Both now build their PATH with the framework's `path_without`, which leaves out only the named command.
- A re-init (`chezmoi init`, `dot config init`) keeps `standards_repo` instead of dropping it from `chezmoi.toml`: `.chezmoi.toml.tmpl` carries the stored value over, or takes `CHEZMOI_STANDARDS_REPO`, so `~/Code` stays linked into a standards clone outside `~/Code/Public/Other/standards` rather than reverting to stale copies.
- Drill A1 failed on `main` after every release pull request merged: the README then pins an installer that is published only with the release, and the workflow used the branch's own `install.sh` on pull requests alone. It now does so on any run where the pinned installer is not published yet.
- Drill A1 failed on every published release: the release starts it at once, while the packaging workflow uploads the installer about 20 s later, so its download returned 404 (v0.2.555: drill at 18:57:10, installer at 18:57:29). On a release the drill now waits for the published installer, up to 5 minutes, and still never substitutes the branch's own.
- The test suite ran mise's shims instead of the installed tools when the shims directory came first on PATH, as in a non-interactive shell. A shim run under a test's temporary HOME found no installs there and, with `auto_install` on, downloaded the tool into it: about 2.4 GB of Python per test, enough to fill the disk during a pre-push run. The test framework now replaces the shims directory with the install directories `mise bin-paths` reports and turns mise's auto-install off.

## [0.2.555] - 2026-11-26

### Changed

- The shared `AGENTS.md` (installed as `~/Code/AGENTS.md`) adds two session rules from standards 0.0.15: record in a repository's `AGENTS.md` what sessions keep rediscovering, and make session hooks fail open.
- Shipped scripts bound slow commands with `dot_bounded` (`lib/dot/probe.sh`), which needs no `timeout(1)`, and a CI check fails any shipped `timeout` call that does not first check that `timeout` exists.
- The README follows the workspace README template: Install, Requirements and Quick Start fit the first screen (Quick Start at line 83, from 258), with the verified installer on two lines and the other install methods in a table. Nine sections moved, unchanged, into the manual: the migration guide, the design rationale, the alias hub, agent governance, the `dot` CLI tour, the full comparison, the acknowledgements, and the theme, self-healing and fleet sections. The Documentation section opens with the family's four links, and Stability guarantees states the command-line contract (command names, `--json` output and exit codes are API; one release of deprecation, per ADR-020). CI enforces the template, and checks the README's toolchain floors against `docs/MINIMUM-TOOLCHAIN.md` and CI's chezmoi pin.
- `docs/ECOSYSTEM.md`'s repository map is generated from `docs/ecosystem.toml`, and `DEVELOPMENT.md` lists every CI job (169 across 60 workflows) with the local command that reproduces it, its egress policy and the secrets it reads, generated from `docs/ci-gates.toml` and the workflows; both are checked by `make check-drift`.
- A new CI drill runs the README's Install and Quick Start blocks on fresh Ubuntu and macOS runners and requires `dot doctor` to report no failures within 20 minutes. It runs when the README, the installer or the drill changes, when a release is published and weekly, against the installer the README pins (on a release pull request, the branch's installer, checked against the README's digest).
- The README's install passes `--provision`, so it installs the toolchain `dot doctor` checks; without it the installer deploys the configuration alone, which the README never said.
- mise is pinned to 2026.11.7 for both provisioning and CI, which used to pin different releases; a check keeps them the same.
- The site is built with ssg 0.0.76, the latest release.
- `standards-sync` is pinned to 0.0.15.
- `~/.claude/CLAUDE.md` puts hand-over scripts in `/tmp/<repo-name>/<script-name>.sh`, run as `zsh <path>` from any directory, as the shared `AGENTS.md` section 4 requires (it said `.git/<name>.sh` and bash). It also records three ways such scripts broke: `git rev-parse` run inside `.git/`, an unquoted `?` read as a zsh glob, and `"$VAR:x"` read as a zsh modifier.
- The `/vibe` skill's `vibe-delegate` is split into small shell functions and a Python helper installed beside it (`~/.claude/skills/vibe/tools/vibe_delegate.py`), which runs vibe in a pseudo-terminal and enforces its timeout itself, so delegation needs neither `timeout(1)` nor perl. Its output and run log are unchanged.
- `dot ai` no longer offers `cursor-agent` or `grok`: their install scripts download the binary without checking a checksum or a signature, and both had changed since they were pinned, so neither installed. They come back when what they install can be verified. The claude, amp and kimi installers, which verify their downloads, are pinned to their current scripts after review; agy's was reviewed too and is unchanged.
- The Ollama LaunchAgent sizes itself to the Mac's memory: with 8 GB or less it serves an 8K context (`OLLAMA_CONTEXT_LENGTH=8192`) and unloads a model after 2 minutes idle (`OLLAMA_KEEP_ALIVE=2m`), so a long chat on `qwen3.5:4b` no longer pushes the machine into swap. Larger Macs keep 32K and 30 minutes. The thresholds are `[ollama] low_memory_*` in `.chezmoidata.toml`, and `memory_gb` overrides detection.
- `dot ai` adds Continue CLI (`continue`, alias `cn`) and Cline (`cline`), installed through mise from npm packages with build provenance, at 1.5.47 and 3.0.74. A Cline prompt from `dot ai` runs with approval prompts on, not Cline's default of approving every tool.

### Fixed

- On a fresh Mac, the README's `dot theme set maui` stopped with "theme operation is locked by PID ...": the auto-theme LaunchAgent's first run, a full theme switch, held the lock past the 10 s a theme operation waited. Theme operations now wait up to 120 s and say once whose operation they wait for; `DOT_THEME_LOCK_TIMEOUT` and `--lock-timeout` still set the wait, and a dead owner's lock is still reclaimed at once.
- `dot doctor` failed every configs-only install: the README's install deploys configs and leaves the toolchain to `install.sh --provision`, yet the doctor counted zsh, starship, rg, fzf and the other toolchain commands as failures. Until `install.sh --provision` has succeeded on the machine (its record under `~/.local/state/dot/provision`), a missing toolchain command is now a warning that names `install.sh --provision`; after it, still a failure. chezmoi, which the installer itself installs, is always a failure when missing. The toolchain checks moved from `scripts/diagnostics/doctor.sh` (645 lines, over the 600 a changed script may have) into `lib/dot/doctor-toolchain.sh`.
- On macOS, when `brew install chezmoi` failed the installer stopped with "chezmoi installation failed" and discarded Homebrew's output. It now keeps that output in `$TMPDIR/dotfiles-brew-chezmoi.log`, says so, and installs the checksum-verified chezmoi binary instead. Drill A1 failed on this on macOS runners.
- Drill A1 could not pass on a release pull request: the README pins the installer that release is about to publish, so the drill's download returned 404. On a pull request whose pinned installer and signed tag are not published yet, the drill now runs the branch's `install.sh` in place of the download, still checked against the README's digest, and applies the branch's source through the installer's local-source path.
- On a fresh Debian or Ubuntu machine the installer refused Charm's genuine apt key ("Charm keyring must hold only ED927B38... (found 0 key(s), first none)"). `sudo gpg --dearmor` wrote the keyring under root's umask, and with a strict one the file was unreadable to the user (and to apt's `_apt` user), so the check read nothing. `/etc/apt/keyrings` is now created with mode 0755 and the keyring made world-readable, and the check lists it in a throwaway GnuPG home so the caller's `~/.gnupg` plays no part. The README's Install drill (Drill A1) failed on this.
- On macOS before 27, which ships no `timeout(1)`, several commands failed or lost their time limit: a new SSH agent never got `~/.ssh/id_ed25519` (the error was discarded), `/vibe` delegation never ran its delegate, `dot doctor` dropped its zsh hooks check, and the zsh startup benchmark and the examples gate ran with no deadline. Each now works without `timeout(1)`.
- `/vibe` delegation reported a timed-out delegate on no OS: under `set -e` the script ended at the failed pipeline, before the "VIBE TIMEOUT" report and the run log. It also exited 1 after a run that changed no files or left no session log.
- The nightly Flake Detector failed before running a test: it gave `setup-chezmoi` no chezmoi version. On macOS it now runs the suite under bash 5 with shellcheck, as the project requires, instead of Apple's bash 3.2.
- The test framework's `timeout` shim, used when `timeout(1)` is missing, broke tests that ran it through `env` or child shells and dropped the time limit; tests use `run_with_timeout`, which needs no `timeout(1)`.
- A fresh install reported every managed file as drifted: the installer applied the dotfiles under its own umask 077 (0600 files) and without `DOTFILES_AI=1`, unlike the shells it deploys. It now applies under 022, the umask those shells set (whatever umask the installer was started with; files marked `private_` stay 0600), and with `DOTFILES_AI=1`, and applies again after `--provision`. Existing installs: run `chezmoi apply` once to reset the modes.
- Right after an install, `dot doctor` in the terminal that ran the installer reported "chezmoi state drifted": the installer applies with `DOTFILES_AI=1`, the value the shipped shell profiles export, but that terminal had not loaded them, so chezmoi rendered the `dot-ai-tui` build script differently and saw it as pending. `dot` now defaults `DOTFILES_AI` to 1 for the commands it runs; an explicit `DOTFILES_AI=0` is kept. Drill A1 failed on this.
- A fresh `install.sh --provision` took about 27 minutes, over the 20 the README's drill allows: 16 of them went to compiling seven Rust development tools from source (cargo-edit, cargo-watch, cargo-audit, cargo-outdated, cargo-expand, cargo-nextest, cargo-deny). They are now behind the `rust_dev_tools` feature flag (off by default; set it under `[data.features]` in `~/.config/chezmoi/chezmoi.toml`). stylua and cargo-update, which the dotfiles use, are still installed. Machines that already have the tools keep them.
- `--provision` installed almost nothing on Linux: the mise it installed (2026.3.8) could not read the shipped mise config; the package step failed on its first line (a path under `defaults/`) and, once past that, on `fastfetch` (not in Ubuntu 24.04) and `yq` (not in 22.04), which made apt install none of its packages; and rustup's installer checksum URL does not exist. Each is fixed, and a minimal Ubuntu also gets `bzip2` and `libatomic1`.
- With `--provision`, the AI tools that run on node or python failed because they were installed before mise's runtimes; the login shell was never set on Linux because that step ran before zsh was installed; the Nerd Fonts download (134 MB) was over the 100 MiB cap (it now uses the 7 MB `.tar.xz`); and `pytest-cov` was refused by `uv tool`/`pipx` (it is now installed into pytest).
- The deployed PowerShell `dot.ps1` wrapper ran a path that does not exist (`defaults/bin/dot.ps1`).
- When the installer refuses the Charm apt keyring, it now says why: the keyring's size, owner and mode, and gpg's message.
- The README listed NixOS 23.11+ as a supported platform, which no document backs; it is removed.
- The cross-platform workflow's unit-test step ran no test on any OS (its glob pointed where no test file lives, it used `timeout(1)`, which macOS runners lack, and it turned failures into warnings); it now runs the 63 `dot` command and diagnostics test files and fails on a failure. The test runner fails a run whose pattern selects no file.
- `test_ai_gateway_auth.sh` failed now and then on slow runners: its `/health` stub answered before the stub server had started, so the terminal's hang-up could kill it. The stub now answers only once the server runs, as the real one does.
- `pre-push` failed on machines where PowerShell comes from mise (the Scoop `dot.ps1` check ran the mise shim under the test's `HOME`), and nested test runners could loop between their hermetic guards until the 900 s bound.

## [0.2.554] - 2026-11-25

### Changed

- `standards-sync` is installed by mise from PyPI (`pipx:standards-sync` 0.0.14, published with trusted publishing) instead of shipping as a copy in `~/.local/bin`. `chezmoi apply` removes the old copy, which would otherwise shadow the mise install on `PATH`. 0.0.14 also fixes a push that reported success after a failed write, `--install-hooks` overwriting an existing hook, and colour codes written into pipes.
- Contributors get issue forms for bugs, feature requests, plugin proposals and documentation problems; blank issues are off and vulnerability reports go to a private advisory. New pull requests open from the workspace PR template.
- CI checks more: codespell joins markdownlint and typos in the Pre-Commit job (and `make lint-docs` runs the same hooks), CodeQL analyses every pull request, a nightly job reruns the unit suite to find flaky tests, and a report-only job compares the README with the workspace template.
- Tests can no longer reach the network or start a real build: the test runner refuses `curl`/`wget` to outside hosts and the build or download commands of `cargo`, `rustup` and `go` unless a test declares the need (`# test-needs:`). Flaky test files can be quarantined with an owner and an expiry date (`tests/quarantine.tsv`).
- The fuzz builder and `go-licenses` (used by `gen-notice`) are pinned to exact versions instead of the latest.

### Fixed

- 227 files said "All rights reserved" in their copyright header, contradicting the project's Apache-2.0 OR MIT licence, and 13 banners said "License: MIT". Every header now declares the Apache-2.0 OR MIT grant in an SPDX line, and the copyright check fails on any header that reserves all rights, including in templates.
- `mkscript` no longer stamps new scripts with this project's copyright and "All rights reserved"; the header names the current year and your git `user.name`.
- fish now puts `~/.cargo/bin`, `~/.local/bin`, `~/bin` and the mise shims ahead of the system directories even when the parent process already had them on `PATH`, as a terminal started from a login session does. They were left behind `/usr/bin`, so a distro's `rustc` and `cargo` shadowed rustup (ignoring each project's `rust-toolchain.toml`) and `/usr/bin` tools shadowed their mise shims. `~/.local/bin` also now comes before `~/.cargo/bin`, as in bash and zsh.

## [0.2.553] - 2026-11-24

### Changed

- `~/Code`'s standard files (`AGENTS.md`, `GEMINI.md`, `PR-TEMPLATE.md`, `README-TEMPLATE.md`, `REPO-STANDARD.md`) are symlinks into the standards clone when one exists at `standards_repo` (`~/Code/Public/Other/standards`, new in `.chezmoidata.toml`). An edit in `~/Code` is then a change in the clone that git shows, and neither `chezmoi apply` nor `standards-sync` can copy over it. `chezmoi apply` makes the links (`install/migrate/link-standards.sh`): a missing file, an identical copy or a link elsewhere becomes the link, and a file edited in place is kept and named, with `standards-sync --pull` to adopt it. Without a clone, chezmoi installs plain copies as before.

### Fixed

- `standards-sync --push` and `--pull` leave a target that links to the source alone and report it `[LINKED]`, instead of copying each file onto itself and printing `[ERROR] ... are the same file`. The script is the standards repository's `scripts/sync.py` again, byte for byte.
- The test suite no longer passes a developer's exported `ZDOTDIR` to the tests. Every `zsh -i` a test started loaded the real zshrc against the test's own HOME; on a developer machine two tests never returned and the pre-push suite ran out of processes. CI, which exports no `ZDOTDIR`, never saw it.

## [0.2.552] - 2026-11-23

### Changed

- The shared `AGENTS.md` (installed as `~/Code/AGENTS.md`) adds a Definition of Done rule: where a repository has checks too slow or costly for CI, run them anyway (`make mutation`, `make corpus-live`), and report one that cannot run.

### Fixed

- `standards-sync --push` keeps a target file that was edited in place (its content is neither the source nor any version the standards repository committed) and exits 1 naming it, instead of overwriting it; one such overwrite replaced the workspace `AGENTS.md` with an October copy. `--pull` adopts the edit, `--push --force` overwrites it. The installed script is the standards repository's `scripts/sync.py` again, byte for byte.

## [0.2.551] - 2026-11-23

### Changed

- CI's Rust workflow uses taiki-e/install-action 2.90.5 (was 2.90.3), a patch release, pinned by commit SHA as before.
- Neovim's plugin lockfile (`lazy-lock.json`) moves nine plugins to their latest commits: copilot.lua, gitsigns.nvim, mason-lspconfig.nvim, nvim-lint, nvim-lspconfig, nvim-scrollbar, nvim-tree.lua, nvim-treesitter and outline.nvim.

## [0.2.550] - 2026-11-22

### Changed

- ollama moves to 0.40.17 and draft to 0.0.50, the newest releases of both (`[ai_tools]` in `defaults/.chezmoidata.toml` and `conf.d/00-dotfiles.toml`).

### Fixed

- `dot shell update --prewarm` (and every `chezmoi apply`, which runs it) no longer leaves zsh and fish without a mise cache: it clears the old copies, then has each shell write its own again through its `_cached_eval`, which keeps the cache free of the caller's `PATH`. `dot doctor` called the missing cache stale until a new shell was opened; its hint for a stale mise cache is now prewarm, as for every other tool.

## [0.2.549] - 2026-11-22

### Changed

- npm's seven-day wait for new releases (`min-release-age=7`) no longer applies to the first-party `@sebastienrousseau/*` packages (`min-release-age-exclude`), as mise already exempts `github:sebastienrousseau/*`. A lockstep release installs its own just-published siblings, which the wait refused with `ETARGET`; third-party packages still wait seven days.

### Fixed

- npm no longer runs with `prefer-offline=true`, which reused cached package metadata without asking the registry: a release published since the last fetch failed with `ETARGET` until the cache aged out, even for the exempt `@sebastienrousseau/*` packages. The seven-day wait already keeps new third-party versions out.
- rustup is the standalone install in `~/.cargo/bin` on macOS too. Homebrew's rustup leaves the Brewfiles and `PATH`: with both installed, each one's proxies fell back to the other's, so a missing component such as `rust-analyzer` recursed forever and Neovim's Rust LSP never started. `chezmoi apply` installs the standalone rustup when it is missing, checking `rustup-init.sh` against its published checksum, and only then removes Homebrew's; toolchains in `~/.rustup` stay. The Rust provisioner no longer suggests `mise use -g rust@stable`, which overrides every `rust-toolchain.toml`.

## [0.2.548] - 2026-11-20

### Security

- Floating tools wait seven days before mise installs a new release (`minimum_release_age = "7d"`, `auto_install = false`). The first-party `github:sebastienrousseau/*` tools are exempt per tool, and the trust tools (`age`, `minisign`, `uv`, tldr, poetry, govulncheck) get exact pins. Exact pins still install regardless of age.
- npm blocks install scripts (`ignore-scripts=true`) and waits seven days for new releases (`min-release-age=7`). `dot system update --globals` no longer runs `npm update -g` or `cargo install-update -a`; it upgrades pipx only. autohand-cli alone may run its own install scripts (its postinstall makes node-pty's `spawn-helper` executable) and is approved below aube's weekly-download threshold, so a fresh machine can install it.
- With no `~/.config/dotfiles/ai-policy.toml`, `dot cli hook check` now applies a deny-only floor: agents may not read the credentials dot manages (the chezmoi age identity, `chezmoi.toml`, `~/.netrc`, `~/.npmrc`, gh's `hosts.yml`, dot's secrets store, the AI gateway token, the macOS keychains) or run commands that print or decrypt them. Everything else is allowed, and without `dot-policy` (no Go) the hook allows as before. Every ai-policy-pack preset (now 1.0.1) denies the same credentials.
- The AI gateway runs on an API key by default. Routing third-party tools through a Claude subscription is an explicit opt-in (`DOT_AI_GATEWAY_SUBSCRIPTION=1`) that prints Anthropic's own terms on every start and refuses a start without a terminal unless `DOT_AI_GATEWAY_SUBSCRIPTION_ACK=1` is also set. With no key it stops and explains both options; it never falls back to the subscription.
- `install.sh` verifies the release tag's signature against the maintainer keys it embeds and requires HEAD to be the tagged commit; any failure removes the clone and stops before chezmoi runs. The chezmoi installer is pinned to the repo's chezmoi version, and the Neovim checksum checks the downloaded tarball itself, not a file in the working directory.
- The README downloads the installer into a private `mktemp -d` directory instead of the shared `/tmp/dotfiles-install.sh`, and no longer runs it after a checksum mismatch.
- `update-deps.yml` validates the upstream nerd-fonts tag and passes it through `env:`; four other workflows stop interpolating step outputs into `run:` scripts.
- `~/.netrc` no longer carries the GitHub token (the gh credential helper covers git); GitLab and Hugging Face tokens can come from 1Password or the keyring instead of plain `chezmoi.toml`.
- Keychain items are added with an empty trusted-application list, so other processes have to ask. Expect one "Always Allow" prompt per secret.
- The archived `mcp-server-sqlite` (an unfixed SQL injection upstream) is removed, and the MCP registry's attestations name the corralctl and passmcp-server versions that actually run.
- gitleaks no longer ignores keys that contain `test`, `example`, `cafebabe` or `deadbeef`, or anything under `docs/`; the two real false positives are allowlisted by exact value and fingerprint. CI and pre-commit run the same gitleaks (8.30.1), and Dependabot waits seven days on every ecosystem.
- The registry signing key is rotated to `3FC5303AB9BC3776` (from `903D6CC2B8EED517`, whose offline key was no longer available): `security/registry.pub` is the new public half and `docs/registry.json` is re-signed with it. Installs that still carry the old public key refuse the new index until they update the dotfiles, which ships the new key.
- `dot system update`, a fresh machine and CI now install `tldr` again: mise's embedded aube package manager refuses npm packages under 1000 weekly downloads, and it is approved by name (`allow_low_downloads`).

### Fixed

- The PR signature check reads the PR body from the API instead of the event payload. A rerun replays the payload from when the run started, so it kept failing after the signature was added (#1442).
- `chezmoi apply` (`dot sync`) checks its flags before taking the lock, always logs `apply_end` with its status and duration, logs each step, and backs up the files it is about to change (`backup_*_pre_apply`, capped like the other backups; `DOTFILES_BACKUP_ON_APPLY=0` turns it off), so `dot doctor rollback` can return to the last apply. Trace IDs come from a real random source.
- The CLI follows its own error contract (ADR-020): errors go to stderr, usage errors exit 64, and a word that names no command exits 127 with one message. `dot doctor nope` no longer runs the whole doctor, `dot tool nope` no longer reaches mise, and `--help` after an unknown verb reports the unknown verb.
- `install.sh --provision` runs only the provisioning scripts that changed since their last successful run (`--all` runs every one), and exits non-zero naming each script that failed instead of reporting success. The first run after upgrading runs them all once.
- Tool pins have one source, `conf.d/00-dotfiles.toml`: the repo's own `mise.toml` and `mise.lock`, `heal-tools`, the wasmtime version in CI and the docs now match it, and `test_pin_parity.sh` fails on any drift. `heal-tools` installs with `mise install` instead of `mise use --global --pin`, which shadowed conf.d and kept a host on old versions; `dot ai install` does the same for tools conf.d declares, and honours per-host `[data.ai_tools]` overrides.
- eslint_d, prettierd (replacing prettier_d, deprecated since 2019), typescript and typescript-language-server are exact mise pins, so they survive a Node.js switch instead of living inside one Node version's global packages.
- `DOTFILES_HYDRATED` is no longer exported, so tmux panes, IDE terminals and `exec zsh` started from a shell set up mise, atuin and zoxide again.
- zinit and its plugins load at the first command when zinit is installed, and are cloned only on an explicit `zinit` call; the stub made the deferred load a no-op.
- The compinit dump is refreshed after a full rebuild, so shells stop paying for a full compinit forever once it is a day old. One ssh-agent per host is reused instead of one started per shell.
- Alias loading no longer forks `uname` or rewrites the history file (`fc -W`, which could drop lines under `SHARE_HISTORY`).
- The Nix overlay reads `defaults/.chezmoidata.toml`; it read a path that does not exist and silently dropped every feature-gated package.
- The Go helpers (`run_onchange_24..27`) rebuild once Go is installed; before, a run without Go was recorded as done.
- `dot-theme-sync` honours `NO_COLOR` and prints no colour codes into a pipe.
- dot-policy cleans `HOME` before expanding `~`, so a HOME with a trailing or doubled slash no longer makes every `~` rule miss.
- The global commit-msg hook adds `Assisted-by` only when the commit is made inside an agent session (not whenever any agent runs or `ANTHROPIC_API_KEY` is set), and adds the branding signature only in repositories whose every remote names the owner.
- The perf gate fails a crashing `dot` command, profiles a real interactive zsh, and gates on the median instead of a three-run mean.
- One ssh-agent per host now holds on hosts with long names. The socket was `<dir>/dotfiles-ssh-agent.<host>.sock`, which passed the 104-byte cap on unix socket paths on many managed Macs, so every shell started (and leaked) an agent again; the host part is capped, and a too-deep directory moves the socket to a private `/tmp/dotfiles-ssh-<uid>`.
- `prewarm` takes its lock in the cache it warms (or `XDG_RUNTIME_DIR`), not in `/tmp`: any other prewarm on the machine, another user's or another HOME's, made it stand down having done nothing, and another user could block it for good.
- A full completion rebuild uses `compinit -i`: in a fresh shell compinit asked "Ignore insecure directories?" from preexec, which ate the first command typed or hung a pty driver for good. It now names the skipped directories and the fix on one line instead.
- The first prompt hydrates as designed: under `noclobber` the one-shot hydration fd could not be opened ("can't clobber parameter fd"), so every shell fell back to hydrating before the prompt.
- zsh-bench runs zsh-bench's zsh commands under a zsh `SHELL` (on Linux `script` ran them with bash and never returned) and under a deadline that prints what the shell last showed.

### Added

- `dot system clean --caches` prunes the uv, pip and Go build caches under `~/.cache/dot/builds` (23 GB on one workstation), and `dot doctor` warns when they grow large.
- `--json` with a versioned schema for `dot version`, `dot tool list` and `dot config profile`; the CLI-contract lint fails any new read command without `--json`, against a baseline that may only shrink. `dot -V` prints one line, `dot <version>`; planned commands move to `dot help --all`.
- CI installs the deployed mise toolchain: Linux on every pull request that changes the mise config (behind the Merge Gate), Linux and macOS weekly.
- zsh-bench (pinned by commit and checksum) gates first-prompt and first-command lag in `perf-baseline.yml`.
- Python (ruff C901, PLR0912, PLR0915) and Go (gocyclo, gocognit, funlen in every module, including `core/` and `fuzz/`) get the same complexity ratchet as shell, with baselines that may only shrink; `# noqa` and `//nolint` cannot hide a function. A pull request may not grow any of the three baselines.
- Plain-text logs (rollback, heal, last-run, AI watch) are announced in the log.v1 stream with a pointer event.

### Changed

- The first prompt no longer waits for mise, atuin and zoxide: they hydrate right after it is drawn, or before the first command if one is typed sooner.
- Theme templates parse only the active theme instead of the whole 460 KB `themes.toml` about 34 times, which cuts `chezmoi status` CPU time by more than half.
- The starship cache is no longer regenerated in every new shell, and the real `.zshrc` and `rc.d` files are zcompiled.
- direnv's directory hook runs only in flake mode (`DOTFILES_USE_FLAKE=1`) in zsh and fish; mise is the per-directory environment loader. bash still hooks it.
- `defaults/.chezmoiignore` is merged into `.chezmoiignore.tmpl`, with an identical ignore set on every platform.
- `mise-versions.lock.json`, which nothing read, is removed.
- `docs/AI.md` and the README describe the gateway's API-key default; the cockpit and `dot ai gateway` help no longer promise "zero keys".
- The shell complexity baseline is down to 171 (from 185), with Python and Go held to their own baselines.
- CI runs the full test suite once per push: `ci.yml` and `ci-enforced.yml` both ran it; the required, stricter copy in `ci-enforced.yml` stays.
- `tools/ci/validate-ci-config.sh`, which nothing ran and which checked a CI layout the repository no longer has, is removed.
- draft moves to its latest signed release, 0.0.47 (from 0.0.46), outside the age gate as a first-party tool.
- AI CLI pins move to their latest releases ahead of the seven-day gate, by request: Codex 0.170.0 (from 0.169.0), GitHub Copilot CLI 1.0.114 (1.0.112), opencode 1.19.6 (1.19.5, the aqua build and `npm:opencode-ai`) and Qwen Code 0.28.0 (0.27.4). `mise outdated --bump` offers opencode 2.3.2, but that is the separate `npm:@opencode/cli` package, which mise's registry now lists first; the aqua backend the pin installs from is at 1.19.6.
- Pinned CLI tools move to their latest releases: chezmoi 2.74.1 (from 2.72.0), Zellij 0.46.0 (0.44.3), Yazi 26.9.1 (26.5.6), Wasmtime 50.0.2 (48.0.2), Nushell 0.117.0 (0.114.1) and PowerShell 7.7.0 (7.6.6).
- Runtimes move to their current LTS lines: Node.js 26 (from 24), Ruby 3.4 (3.3) and Java 25 (21). Python adds 3.15 and drops 3.11, keeping 3.12 as the default and 3.14; aider still builds on 3.12. The npm package's `engines` range widens to `<27.0.0` so Node 26 satisfies it.
- **Breaking:** ZAI (`npm:@guizmo-ai/zai-cli`) leaves the toolchain: its roster entry (`dot ai run/start zai`, the `dot zai` alias, completions, man pages), `[ai_tools]` pin, mise conf.d entry, the `za`/`zac`/`zar` aliases and the commit-msg `ZAI_SESSION` attribution are gone. The maintainer does not use it, and it needed a standing `allow_low_downloads` exception to install. `chezmoi apply` also unregisters it from mise's global config when `dot ai install` put it there; the installed files stay.

## [0.2.547] - 2026-11-17

### Added

- On macOS a LaunchAgent (`com.sebastienrousseau.ollama`) keeps `ollama serve` running with the settings in the new `[ollama]` data table: flash attention, an 8-bit KV cache, one model resident, one request at a time and a 32K default context, sized for a 16 GB Apple Silicon Mac. It runs the `[ai_tools]` pin through the mise shim, restarts when the pin moves, and takes the port from any other `ollama serve` (one started by hand, by Raycast or by a client), which would otherwise serve without these settings. `server = false` under `[data.ollama]` in a host's `chezmoi.toml` removes it.

### Fixed

- The dotfiles checkout no longer gives mise a rust. `mise.toml` pinned `rust = "1.95.0"`, so mise exported `RUSTUP_TOOLCHAIN=1.95.0` to everything run inside it, outranking any `rust-toolchain.toml`: with that toolchain's install damaged, `rustc` failed throughout the tree with "missing manifest in toolchain '1.95.0'". rustup now decides there, as it already does everywhere else (`conf.d/00-dotfiles.toml` leaves rust out for the same reason), and `test_mise_lock.sh` has mise read both configs to keep it that way.

### Changed

- AI CLI pins move to the newest release at least seven days old: opencode 1.19.5 (from 1.19.0, the aqua build and `npm:opencode-ai`).
- AI CLI pins move to their latest releases ahead of the seven-day gate, by request: Codex 0.169.0 (from 0.162.1), GitHub Copilot CLI 1.0.112 (1.0.95), autohand 0.9.11 (0.9.8), Crush 0.101.0 (0.98.1), Ollama 0.40.16 (0.40.15) and Qwen Code 0.27.4 (0.25.1).
- The first-party tools, outside the age gate, move to their latest signed releases: passmcp, passmcp-graph, passmcp-lsp and passmcp-server 0.0.10 (from 0.0.8), and draft 0.0.46 (0.0.45).

## [0.2.546] - 2026-11-15

### Fixed

- `dot system update` no longer rebases a dotfiles branch with commits not yet on its upstream. Its Dotfiles step runs `chezmoi update`, which pulls with `--rebase`: unpushed work was rewritten unasked (a merge commit came back flattened). Like uncommitted changes, it now skips the step and says why; a branch only behind its upstream still updates.
- `chezmoi apply` removes `kiro-cli` from mise's global config (`~/.config/mise/config.toml`). `dot ai install` had registered it there with `mise use -g`, a file chezmoi does not manage, so 0.2.544's removal of its mise plugin left a declaration nothing could install: `mise install`, and with it the Mise tools step of `dot upgrade`, failed with "No repository found for plugin kiro-cli". `install/migrate/retire-mise-tools.sh` unregisters each tool the dotfiles retired, keeping its installed files.
- `dot doctor` no longer reports the mise shell cache as stale forever. Since v0.2.545 nothing writes a bash mise cache, and prewarm removes the others, yet the check wanted one in zsh, bash and fish and suggested prewarm. It now checks zsh and fish for mise and, when only mise is stale, says to open a new shell.
- `dot ai update` and `dot system update --globals` rebuild pipx venvs whose Python is gone. When Homebrew dropped `python@3.13`, every venv built on it failed `pipx upgrade-all` with "invalid python interpreter", and `dot ai update` reported only "pipx upgrade-all failed". Both now run `pipx reinstall-all`, pipx's own remedy, and upgrade again; any other pipx failure still fails.
- The theme fuzz test's 10kb-name check and the perf gate's integrity checks no longer fail on a loaded machine. The 10kb name is held against a 4-character one timed in the same run once it passes 500ms, and the gate's pass checks pin its runner factor, so they test the gate's verdicts rather than the machine's speed. A name whose cost grows with its length, and a gate that always fails, are still caught.
- The perf gate no longer fails at random on a reading of .9995 to .9999 seconds. bash 5.3's `time` prints those as `2.:00` (the fraction rounded up to 1000 without carrying), which the gate took for an unusable clock and refused to report, about one reading in 2000. It now reads `N.:00` as the next whole second.
- `dot ai update` updates Ollama on macOS by what installed it: a Homebrew formula with `brew upgrade ollama`, a cask with `--cask`, and a mise install not at all, since its `[ai_tools]` pin decides. It always ran `brew upgrade ollama --cask`, which fails for the formula and the mise install, so the step always read "Update via App". The version report shows the client version instead of the word "instance" from the warnings `ollama --version` prints when no server runs.
- `dot cli hook install` passes over an older `dot` first on PATH that does not know `dot cli` (a Homebrew install from before it), which answered every agent hook event with `Unknown command: cli`, and wires in this checkout's `bin/dot` instead.

### Changed

- mise allows two hours for a release download (`http_download_timeout`, default 30m): ollama's Linux tarball, about 1.5 GB, could outlast the default when GitHub served it slowly, and the install failed (#1427).
- Ollama 0.40.15 from 0.40.3, the newest release at least seven days old.

### Security

- The installer checksums for Goose and the Antigravity CLI follow upstream changes reviewed line by line: Goose's `download_cli.sh` moved to block/goose `e629eea1dd` (#12072, which shell files get the PATH line), and Antigravity's `install.sh` gained Termux (Android) detection. Until then `dot ai update` refused both with "Installer checksum mismatch".

## [0.2.545] - 2026-11-14

### Added

- mise installs minisign on every machine. `dot registry` checks its index signature with it and `tools/ci/check-registry.sh` needs it, but nothing installed it, so on a machine without a hand install both stopped with "minisign is required" (#1420).

### Changed

- `@hono/node-server` 2.1.8 for the dot-mcp Node servers, from 2.1.4 (#1413).

### Fixed

- The registry's end-to-end install test calls the real minisign binary. It skipped while minisign was missing; once mise installed it, the test ran `dot cli install` with `HOME` redirected, where the mise shim cannot see the host's trusted config, and five checks failed with "index signature verification FAILED" (#1420).
- `make lint-docs` skips `.git/`, so draft PR bodies kept in `.git/pr-bodies/` no longer fail the local run while CI passes (#1421).

- The cached mise activation no longer pins `PATH` when a shell where mise is already active (a tmux pane, an IDE terminal, an agent's shell) writes it: mise there undoes its session, unsetting `GOROOT`, `JAVA_HOME` and the other variables it manages, and builds `PATH` from its own snapshot, so v0.2.544's fix found no `PATH` to replace. zsh and fish now generate the activation without mise's session and against a sentinel `PATH`.
- fish's mise cache refers to `$PATH` instead of a snapshot, is rewritten when mise is upgraded, and expires when mise's config changes; before, a cache that existed was used as it was forever.
- `chezmoi apply`'s prewarm no longer writes a mise activation for bash, which never read it, or for fish, and removes stale copies.
- `dot system schedule set off` on macOS waits for launchd to let go of the maintenance job, booting it out again, instead of reporting it off while launchd still has it loaded, which it can for a moment after the job has just run. If launchd keeps it, the command says so and exits 1; the agent is deleted all the same, so it does not come back at login.

### Security

- hono 4.13.18 for the dot-mcp Node servers, pinned with an npm override so no affected version resolves: 4.13.15 and earlier carry five advisories (GHSA-46wx-v44x-9hh2, GHSA-4h7h-rv7c-7m2v, GHSA-4m76-xfj5-7975, GHSA-h7mg-cq63-vhpq, GHSA-3gg2-335m-rxc6), and it reaches the servers through `@modelcontextprotocol/sdk` and `@hono/node-server` (#1414).
- opentelemetry-api 1.45.2 for the sqlite MCP server, constrained in its `requirements.in` so no affected version resolves: 1.45.1 and earlier carry GHSA-mf5v-w3w3-f6cg, and it reaches the server through `mcp` (#1417).
- chezmoi 2.74.1 for `install.sh`, CI and the test images, pinned by SHA-256 from its cosign-verified checksums: 2.73.3 was built with `golang.org/x/net` 0.61.0 (CVE-2026-78661). 2.74.1 also fixes `chezmoi init --apply`, the install command in the README. 2.74.0 removed `chezmoi remove`, which only the drift guide still suggested.
- The test container's Ubuntu 26.04 base moves to the 12 November image, for apt 3.2.1ubuntu0.1 (CVE-2026-109518).
- The security pipeline runs when a dependency lock changes (`package-lock.json`, `requirements*.txt`, `go.sum`, `Cargo.lock`): before, the Grype scan never saw a lock-only fix, so main kept the alerts it had closed.

## [0.2.544] - 2026-11-12

### Added

- The registry carries its first verified modules (P1.6): `ai-policy-pack`, three AI policy presets (standard, strict, regulated), and `claude-statusline`, a Claude Code status line with the model, folder, agent mode and the session's cost against the policy budget. `tools/registry/build_modules.py` builds them into reproducible archives that the site serves beside the signed index, and the registry check fails when the index or an archive is not what a build writes.

### Changed

- The first-party AI tools move to their verified releases: corralctl 0.0.54, passmcp and its three companions 0.0.8, draft 0.0.45.
- crush comes from its cosign-signed GitHub release (`aqua:charmbracelet/crush` 0.98.1): its npm releases since 0.98.0 lack the provenance earlier ones had, so mise refused the pinned npm build as a trust downgrade.
- `golang.org/x/sys` updated in `core`, dot-ai-tui and dot-ui; two GitHub Actions updated.

### Removed

- **Breaking:** kiro-cli leaves the toolchain: its roster entry (`dot ai run/start kiro`, completions, man pages), `[ai_tools]` pin, mise conf.d entry, mise plugin and the `dkia`/`dkih`/`dkir` and `kiro`/`kiri`/`kic`/`kit` aliases are gone. Homebrew's cask stopped installing the app the plugin copied from, and the vendor serves a checksum only for its newest build, so no pin could be both verified and past the 7-day age gate. The next `chezmoi apply` deletes `~/.local/share/mise/plugins/kiro-cli`.
- The dotfiles no longer install shell-gpt. It was installed three ways (the mise declaration, the Python-tools provisioning script and `dot ai install`), so removing it from one let the others put it back; its roster package, `[ai_tools]` pin, mise declaration, provisioning line and lock entry go together. `sgpt` is still recognised when you install it yourself (#1412).

### Fixed

- `dot system update` no longer moves AI CLIs off their pins: the mise conf.d installed 14 of them at `latest`, so `mise upgrade` undid `[ai_tools]` and `dot doctor`'s pin check failed on every updated machine. conf.d now names the pin for each.
- `dot cli install`'s preview no longer crashes now and then with Homebrew's bash 5.3 when no `LANG` is set (cron, launchd, some SSH sessions): the C locale is set for `tr` alone, so bash never changes its own locale in a forked subshell.
- `dot ai eco` calls the doctor report directly, so shellcheck no longer reports SC2120 on `cmd_ai_doctor` and the pre-push audit passes again (#1412).
- zsh no longer starts from a stale `PATH`: the cached `mise activate zsh` output kept the `PATH` of whichever shell wrote it (old tool versions, or a test run's temporary directories), and `chezmoi apply`'s prewarm wrote that raw output too. The cache now writes `$PATH` instead of a snapshot, prewarm leaves it to the next shell, and it expires when mise's config changes.
- Running the test suite no longer rewrites your real caches: tests now ignore exported XDG base directories and resolve them from the sandboxed `HOME`, as on CI.
- Timing tests marked `# test-lane: quiet` run after the parallel pool drains, so `test_gate_integrity.sh` no longer fails the pre-push audit on a loaded machine.

### Security

- The registry index is signed with a new key: the secret half of the one committed in #1250 is no longer available. `security/registry.pub` is the new key; a checkout from before this release still holds the old one and refuses the new index until it is updated.

## [0.2.543] - 2026-11-11

### Added

- The cockpit header and the tmux status bar count live agent sessions and name blocked ones ("3 agents · 1 blocked"); `@dot_status_show_agents off` hides the tmux segment (P0.3).
- `dot ai watch service on|off|status` keeps the blocked-session watcher running from login, as a launchd agent on macOS or a systemd user service on Linux. It is opt-in (P0.3).
- herdr and herdr-core join the roster. `dot ai start --bg`, `dot ai send`, `dot ai wait` and `dot session` run agents in named terminals on herdr-core, else in one detached tmux session each; ADR-024 adds the verbs `send` and `wait`, and agent events name their tmux pane (P0.4).
- Prompt patterns are herdr-core templates: one role definition serves `dot ai run --style <name>` and `hc run <name>`, deployed by chezmoi and exported (P0.5).
- The AI policy (`~/.config/dotfiles/ai-policy.toml`, schema `ai-policy.v1`, ADR-025) is enforced at each agent's pre-tool hook, so a refused action is blocked with its reason (P1.1).
- The local gateway forwards images and returns tool calls. The policy's `[gateway]` table limits each request's models and input tokens, and `dot ai gateway show` prints the running gateway's statistics (P1.2).
- `dot ai cost show` prices each agent session from what the agents keep on disk, `dot ai status` gains a COST column, and the policy's `[budget]` warns at 80% and blocks a prompt at 100% of the daily or per-session cap (P1.3).
- `fleet.toml` takes `agents = [...]`: `dot fleet apply --agents` provisions each host's agents, and `dot ai status --fleet` and `dot ai check --on` ask every host at once (P1.4).
- `dot ai inventory show` lists each agent's version, pin, sign-in and hooks; `dot doctor` names each agent whose version is off its pin, and `dot fleet drift show --agents` names each host's agent drift and an AI policy that differs from this machine's (P1.5).
- draft's publisher identity is rendered into `~/.config/draft/config.toml` from chezmoi data (#1408).

### Changed

- Go 1.26.11 for GO-2026-6859 in `net/http`, reachable from dot-ai-tui.
- Neovim plugins updated; ten GitHub Actions updated (#1406).

### Fixed

- `dot doctor`'s portability check no longer warns on a checkout under the home directory: `DOTFILES_DIR` is written from `$HOME`.
- The release archive ships `benches/`, so `dot doctor` measures shell startup from every packaged install.
- The gateway's engine no longer saves a session transcript of each client prompt under `~/.claude/projects/`.
- The Build badge in the README template is built from the repository slug, not the host and path.
- CI: a mutation test that times out ends everything it started, and the changed-lines mutation job has 45 minutes for its capped sample.
- CI: when apt cannot install ripgrep or shfmt, they come from a pinned GitHub release checked against its SHA-256, so an unreachable Ubuntu mirror no longer fails the shell-lint jobs.
- Security: detect-secrets loads its allowlist filter, so inline `pragma: allowlist secret` comments count again, and the pre-commit audit no longer refuses changes to `.secrets.baseline`.

## [0.2.542] - 2026-11-08

### Added

- `dot ai status [--json]` lists the agent sessions heard from in the last 24 hours and their state, and `dot ai watch` sends a notification when one is blocked; both read the state files the hook writes, so nothing has to be running (P0.3).
- `dot cli hook run` takes an agent's hook payload (Claude Code, Gemini CLI, Codex notify) and records it as an `agent-event.v1` state under `$XDG_STATE_HOME/dot/cli/agents/`. `dot cli hook install` and `remove` wire the receiver into each agent's own configuration (P2.2).
- Inside herdr (`$HC_TERMINAL_ID` set), the hook also reports Codex and Gemini CLI status to the terminal as OSC 7501, so their panes show working, blocked or done (P0.2).
- `dot doctor` shows an "agent hooks" row, and `dot system update` offers `dot cli hook install` once per machine (P0.1).
- 34 wallpaper palettes, each in a dark and a light variant: 68 new themes.

### Changed

- The agent hook is 7x faster: p95 per event drops from 206 ms to about 30 ms. CI times it on Linux (30 ms budget) and macOS (60 ms) (P0.1).
- Each domain's state lives in `$XDG_STATE_HOME/dot/<domain>/`, moved there once from `$XDG_STATE_HOME/dotfiles/` (ADR-020 N12, P2.2).
- The ai cockpit's list of AI tools is the roster, not the fleet; the roster.toml key that keeps a tool out of the cockpit is now `cockpit`, and the old `fleet` key is refused.
- The Homebrew and Scoop bump commits go through GitHub's API, so the tap and bucket accept them as verified.
- mise installs new releases with no cooldown, so local tools match what CI resolves.
- Nerd Fonts v3.5.1; 39 Neovim plugins updated; two GitHub Actions updated (#1374).

### Fixed

- Security: `notify` passed its title and message into AppleScript (macOS) and PowerShell (WSL) source, so a quote ran what followed. The text is now passed as arguments.
- Security: secret governance and the pre-commit audit scan the lines a commit adds, read the staged blob in the checkout being committed, and no longer skip an added line that starts with `++ `.
- The pre-commit audit skips binary files, so a commit staging the favicon no longer fails.
- On a machine with Graphviz, `dot cli hook install`, `dot mcp serve` and dot-mcp ran Graphviz's `dot` instead of the dotfiles CLI.
- The state move finishes when a name is taken on both sides: the clash is set aside instead of retried on every apply.
- A login shell that prints a banner no longer aborts the post-apply checks with a broken pipe.
- CI: Syft and Grype come from pinned Docker Hub images, so the SBOM jobs survive github.com 504s; coverage measures `env -i` children under bash 5.3; the macOS hook bench runs under Homebrew bash.

## [0.2.541] - 2026-11-01

### Added

- Every event is a `cli/log.v1` JSON line (`schemas/cli/log.v1.schema.json`) in `$XDG_STATE_HOME/dot/<domain>/`: the agent session log, fleet events, metrics and the CLI's own log share one schema, and `dot_log` escapes the fields it writes (P2.2).
- Write and destructive commands hold a per-domain lock in `$XDG_STATE_HOME/dot/<domain>/lock`, so a scheduled `dot update` and a manual `dot config apply` no longer run at once; a second run waits or exits 75 with the holder's PID (ADR-020 N17).
- `dot ai update --check` reports AI pin bumps, and `dot system update` reads that report.
- govulncheck is in the base mise layer, so every machine gets it on apply.
- The source keeps the `geo:` association to `google-maps-geo-handler.desktop`, so an apply no longer drops it.

### Changed

- The checkout is exported as `DOTFILES_DIR`; the shells, aliases, scripts, `dot config export` and `dot config import` use it instead of assuming `~/.dotfiles` (P2.2 edge 5c).
- Every domain library lives in its plugin and the ai plugin owns its libraries; `tools/ci/plugin-imports-baseline.txt` is empty, so any import a plugin makes outside the SDK fails CI (P2.2 edge 5b).
- doc.dotfiles.io serves `/favicon.ico` and a `/sitemap.xml` that lists every page by its canonical URL; the build fails if a sitemap URL or hreflang alternate is not a built page, and `pages.yml` builds the site on pull requests with ssg 0.0.72.

### Fixed

- An AI pin bump stays on the pinned major: `dot update` had proposed `opencode 1.19.0 -> 2.1.4`.
- A theme switch skips files chezmoi no longer manages; on macOS every switch had rolled back on `~/.config/waybar/config.jsonc`.
- A delete-only push skips the pre-push audit, and the fleet tests no longer lock the real `~/.local/state/dot/fleet/lock`.
- The weekly dependency update commits through GitHub's API, verified and signed off; it had failed on every run since 2026-09-28.
- CI: harden-runner v2.22.3 and a count-bounded FuzzFrames run end two flakes that turned `main` red.

## [0.2.540] - 2026-10-31

### Added

- Plugins reach the host only through a declared SDK, plugin SDK v1: `bin/dot` runs each plugin with `DOT_SDK` pointing at its own `lib/dot` and `DOT_DOMAIN` naming the domain, and `lib/dot/README.md` documents what the SDK holds. A CI gate fails any other import a plugin makes; the 10 left from before the SDK are baselined and the baseline only shrinks (P2.2).
- A plugin can declare lifecycle hooks in its manifest. The first event is `on-apply`: `dot config apply` (`dot apply`) runs each plugin's hook, and the ai plugin's hook replaces apply's own AI step and its 14-entry tool list (P2.2).
- Chezmoi writes the active theme's palette to `~/.config/dotfiles/palette.env` (`palette.v1`, documented in THEMING.md). dot-ui and the AI CLI theme adapter read it instead of parsing the 17.6k-line theme manifest, and a theme switch rewrites it with the other themed files. Until an install's first apply after upgrading, dot-ui uses its fixed colours (P2.2).
- `DOTFILES_APP_STORES=0` skips the app-store phase (mas, flatpak, snap) of `dot system update`, for a machine whose store CLI is installed but does not work there.

### Changed

- The command table is built at run time from each plugin's route fragment and cached under `$XDG_CACHE_HOME/dot/cli`; the cache is rebuilt when a fragment, the version or the source tree changes (P2.1). User plugin directories wait for P2.3's signed trust path.
- Provisioning and `dot ai login` read the AI roster. Provisioning runs `dot ai install --yes`, so it now also installs crush, amp, cursor-agent and grok; `dot ai login [tool...]` honours the tools named (an unknown one exits 2) and takes each login command from the roster (P2.2).
- `lib/dot/utils.sh` no longer loads the AI installer for every command: sourcing it drops from 8.0 to 2.3 ms, and `dot theme --help` from 14.1 to 8.9 ms.
- dot-ui and dot-mcp take their version from the release at build time; dot-ui had reported 0.2.512. The Go modules move to `github.com/sebastienrousseau/dot-core`, `dot-ui`, `dot-mcp` and `dot-ai-tui`, and the 17 plugin manifests are versioned with the framework.
- `dot system update` shows the AI pin check as its own step and lists newer releases after the step list, instead of drawing them through it.
- macOS 15 or later is the tested floor: GitHub retires the macOS 14 runner image on 2026-11-02, so CI runs on macos-15 and macos-latest.
- The docs were audited against the code: about 420 false, stale or broken statements are corrected, among them commands removed in 0.2.538, the pre-plugin layout, and release and install steps that would fail.

### Fixed

- A first install backs up the user's existing dotfiles before applying; it had replaced `~/.zshrc`, `~/.gitconfig` and the rest with no copy kept.
- `dot config import` restores a bundle (it built a new one instead), checking that every member sits under `~/.dotfiles`, `~/.config/chezmoi` or `~/.local/share/mise` and asking before it overwrites anything.
- `dot config profile set` writes the profile where chezmoi reads it (`chezmoi.toml`), and `profile show` reads it from there; it had changed nothing. The secrets commands read `[data.secrets.policy]` from `chezmoi.toml` too.
- `dot attest export` writes to the path given (it exited 2, or wrote a file named `--fleet-store`), and `dot attest verify <file>` verifies that file.
- `dot doctor fix` exits 1 when a repair fails, and counts the failures.
- `dot fleet apply` runs `dot config update && dot doctor`; it ran a `--quiet` flag that does not exist.
- The ai cockpit's Control Centre and the MCP server run real commands (`dot mcp check`, `dot ai check`, `dot ai start <tool>`, `dot ai cost show`, `dot attest show --json`); the cockpit sent "mcp doctor" to Claude as a prompt.
- A Python MCP server install retries once without uv's cache, which recovers from a partly purged cache entry, and reports uv's own error instead of blaming the hash pins.
- Shell: `extract`, `backup` and `goto` are the same in zsh and bash (zsh's stub recursed); no alias exports `DOTFILES_VERSION=0.2.501` any more; `hom`, `lock-configs`, `tm` and `tmr` find their paths; zsh's Ctrl+R opens fzf's history widget; `gcpd` describes a project instead of deleting it; aliases for commands that do not exist are removed, as are `find='fd'` and `gofmt='go fmt'`, which shadowed real tools.
- A `DOTFILES_PROFILE` set for one session is kept; bash's eval cache is written 0600 through `mktemp`.
- tmux Prefix+K resizes; kill-server moves to Prefix+Q.
- kanshi knows the `hardware.toml` presets (surface-pro, macbook-t2); waybar's config stays off macOS and Windows; the deployed agent card names the current version and commands.
- A container or `DOTFILES_MINIMAL=1` install skips provisioning, as `--minimal` does; dot-ui rebuilds when any of its Go files changes; `DOTFILES_AI=0` turns the cockpit build off.
- The mise plugin example installs a release, verified against its `SHA256SUMS`.
- The README's verified-install digest names the published installer: version-sync and the release check share one rule, so a fix to `install.sh` between releases no longer breaks the documented install.
- The Sync Versions bot's commits are verified (made through GitHub's API), so a release PR passes the required-signatures rule without an admin merge.

### Removed

- The 0.2.503 migration hooks that could not run (`run_before_00-migrate`, `run_before_00-audit.sh`, `install/run_before_cleanup.sh`); the 0.2.503 rollback now prints the manual recovery and exits 1.

### Security

- `dot config export` leaves the age identity out of the bundle (any file holding an `AGE-SECRET-KEY` line) and says to carry it separately; it had archived it unencrypted.
- `dot config uninstall` keeps the age identity, and names a source directory outside `~/.dotfiles` instead of deleting it; it had removed both through `chezmoi purge`.
- `dot <word>` runs a user command from `~/.config/dotfiles/commands`, beside `bin/dot` or on `PATH` only with `DOT_ALLOW_PATH_PLUGINS=1`, with a deprecation warning; otherwise it names the file it found and exits 127 (ADR-016).

## [0.2.539] - 2026-10-27

### Changed

- Every domain with a built command now runs its own bundled plugin: `dot <domain> …` hands the words to `plugins/<domain>/dot-<domain>`, which runs the modules in that plugin's `libexec/` (P2.1). Theme, security, attest, secret, fleet, ai, agent, mcp, top, cli, tool, doctor, system, config and shell moved; the commands, their output and their exit codes are the same, and per-command help names the entry that runs it. Only the host's built-ins (`help`, `version`, `search`, `manual`, `docs`, `learn`, `keys`) stay in `bin/dot`.
- The AI tool lists come from one roster, `plugins/ai/roster.toml`: `dot doctor` checked 10 agents, `dot ai doctor` 19, and the cockpit left out kimi; all now read the same list (T0).
- `dot config check` lints the plugins' entries and modules too, and the coverage and mutation gates measure them.
- The nightly mutation floor for the core is 90%.
- Ten GitHub Actions in the minor and patch group are updated.

### Fixed

- Homebrew, AUR and Scoop installs work. The Homebrew formula installed `bin/` and `lib/` only, so every command but `dot version` exited 127; the AUR package built paths that no longer exist; the Scoop manifest pointed at a `dot.cmd` that does not exist. Each now installs the release archive's whole tree, and a test installs each recipe and runs a plugin command.
- The release archive and `make install` carry `plugins/`, `.chezmoiroot` and the licences, and keep `defaults/dot_config/dotfiles` in place: a packaged `dot agent`, `attest show`, `fleet policy show`, `config profile show` and `mcp list` could not find their data.
- A long pre-push hook no longer cancels `git push`: git sends SSH keepalives, so GitHub does not close the idle connection.
- The shell-startup performance gate fails, or says it skipped, when nothing was measured; it had been passing without hyperfine installed.
- `dot doctor restore --list` no longer exits 128 in a checkout with no commits.
- `dot security policy show` works from a read-only install: its report goes beside the audit log in `XDG_STATE_HOME` when the dotfiles root is not writable, instead of failing with "Permission denied".
- The release install smoke and the ClusterFuzzLite image build run again.

## [0.2.538] - 2026-10-24

### Removed

- The old command names (ADR-020) stop working, as announced in v0.2.537: each of the 88 exits 127 and names its new spelling, so `dot upgrade` prints `use 'dot system update'`. `docs/manual/command-index.md` lists them all.
- The `update` and `upd` shell functions; run `dot update`.
- `dot -v` no longer prints the version: `-v` is `--verbose`, and `dot -V` prints the version (N9).
- `dot keys` and its keybindings catalog: Git commit signing is reported by `dot doctor`, and the keybindings stay in `docs/security/KEYS.md`.

### Changed

- The CLI-contract lint checks that a removed name's target resolves, since the hint prints it, and the man pages and command index say when each old name started to exit 127.
- Install, the tour, `dot doctor` and the manual name `dot help tour`, `dot doctor perf` and `dot help` instead of the old names.
- The macOS performance gates scale their budgets by the runner's measured spawn cost, capped at 4x, and version-sync rewrites every man page, not only `dot.1`.

### Fixed

- On Linux, git's libsecret credential helper is configured only where the distro installed it (`/usr/lib/git-core` on Arch, `/usr/libexec/git-core` on Fedora, Debian's contrib build); a missing path no longer prints an error on every HTTPS credential lookup.
- On Linux, a dynamic HEIC wallpaper (such as `Maui.heic`) now applies the frame for the current mode: dark mode set DMS's dark wallpaper to the light frame, and every sync re-extracted both frames (about 60 MB) instead of reusing them.
- fish now puts the system directories in the same order as bash and zsh (`/usr/bin`, `/bin`, `/usr/sbin`, `/sbin`). It left `/sbin` first, so on a merged-`/usr` distro fish ran mise as `/sbin/mise` while zsh ran `/usr/bin/mise`, and each shell's reshim made `mise doctor` report every shim missing in the other.
- The container scan runs again: the test image deletes the `pebble` binary that no Ubuntu 26.04 package owns, so Trivy is reached.

### Security

- `KEYS.asc` trusts the rousseau-cachyos-geekom-a9 signing key, which signs this release; `pkg/VERIFY.md` and `docs/MAINTAINERS.md` list its fingerprint. GitHub already lists it as a signing key on the account.
- zod 4.6.6 for GHSA-mrhx-c7xc-m3w5 in the dot-mcp node servers; fast-uri 3.1.9 and body-parser 2.4.0.

## [0.2.537] - 2026-10-23

### Added

- Manage the nightly GitHub → NAS Gitea mirror (`corralctl.timer`, `corralctl-daily-run.sh`, `corralctl-gitea-mirror.sh`) per host behind `features.corral_gitea_mirror` (Linux only, off by default). The mirror syncs a dedicated tree holding a forced, pruned copy of every GitHub branch and tag, not the working clones; it then points each Gitea default branch at GitHub's and force-pushes whatever still differs (logging every overwritten ref), succeeds only on exact parity, and retries three times.
- Name every command under the ADR-020 grammar `dot <domain> [object] <verb>`: one manifest per domain in `plugins/<domain>/dot-plugin.toml`, a generated command table, a lint against ADR-020, and runtime resolution of the new spellings (N0.1 to N0.3).
- Generate help, man pages, PowerShell cmdlets and the completions for every shell from the manifests (N0.4).
- One update path, `dot system update` (shortcut `dot update`), with scheduled maintenance from `dot system schedule`; topgrade, the `update` script and the `update`/`upd` functions are gone (N0.5).
- Give every old subcommand a new spelling. Old names still work and print the new one; they stop in v0.2.538 with exit 127 and a hint.
- `dot fleet push user@host` replaces `dot teleport`; `dot doctor` reports Git commit signing.
- ADR-021 (one family version), ADR-022 (Go) and ADR-023 (the personal account owns the dot family).

### Changed

- The `dot ai` cockpit shows only measured figures: SCI and the energy estimate are removed, CPU history records raw samples, and the run log stores no joules or gCO2eq (T0).
- Documentation, examples and help teach the new spellings; history keeps the old ones.
- chezmoi 2.73.3 (built with Go 1.27.3) is the pinned, checksum-verified version for `install.sh`, CI and the test images.
- The container scan reports HIGH and CRITICAL findings that have a fix; other images' build files stay out of the test image.

### Fixed

- `dot clean-cache` routes again, so the weekly maintenance timer succeeds.
- `--style` for `dot ai run`, and old names through `bin/dot` on Windows.
- The test container writes valid TOML for chezmoi and checks the eza listing aliases by what they run.
- Tests keep host tools out of the unit suite and run the heal feature-matrix cases offline; the traceability gate no longer loses rows to SIGPIPE.
- `chezmoi init` keeps the stored age and theme settings on re-init.
- The niri config parses again, theme sync is validated, and the GTK CSS is GTK3-safe.
- chezmoi defaults to a theme that exists, and the deployed tree never contains Python bytecode.
- The registry test runs the real minisign round trip under a mise shim.
- The two flaky macOS performance gates take the median of five samples, and the test `gum` stub reads its whole menu like real gum, so the apply-phase install cases no longer lose their answer to a broken pipe.

### Security

- `KEYS.asc` trusts the rousseau-mbp-m1 signing key alongside rousseau-mb-neo, and the verification docs name both fingerprints.
- GitPython 3.2.1 for GHSA-83vg-56qc-22m7, `ip-address` 10.7.4 for GHSA-rxp7-6hxx-x8q5, Go 1.26.10 for GO-2026-6809, and a newer CA bundle for the dot-mcp git server.

## [0.2.536] - 2026-10-17

### Added

- Upgrade `dot ai` cockpit into a `btop`-grade terminal observability and control plane with a 2x2 Bento layout, ISO/IEC 21031:2024 Software Carbon Intensity (SCI) and Joule energy telemetry, Shannon entropy loop detection, and signal controls (`t`/`k`/`p`/`r`).
- Integrate `corralctl`, `passmcp` (`+ graph, lsp, server`), and `draft` via `mise` (`github:sebastienrousseau/*`) and add `dot ai corral`, `dot ai passmcp`, and `dot ai draft` subcommands.
- Throttle `45-standards.zsh` drift sentinel check to once per 24 hours on interactive shell startup.

### Fixed

- Disable `save_config_on_exit` in `btop.conf` to prevent local chezmoi drift and clear `GOROOT` during `dot-ai-tui` compilation under `mise`.
- Make the macOS developer test suite headless and chromeless, survive `.DS_Store` writes, and clear git worktree variables in the `pre-push` hook.
- Unblock the `pre-push` gate on Linux, pin `topgrade` `17.11.0` in `mise.toml`, bump AI CLI pins past the 7-day gate, and trust the `rousseau-agent` container signing key on `geekom-a9`.

## [0.2.535] - 2026-10-13

### Changed

- Initialize release iteration v0.2.535 across all 17 canonical surfaces.

## [0.2.534] - 2026-10-12

### Changed

- Initialize release iteration v0.2.534 across all 17 canonical surfaces.
- Harden version-sync to synchronize all surfaces including installer checksum.

## [0.2.533] - 2026-10-12

### Changed

- Version bump to v0.2.533 across all 17 live surfaces.
- Fix README download URLs, tarballs, sample configs, and installer SHA-256 in version-sync.
- Synchronize previous_dotfiles_version, llms.txt, and CITATION.cff in release flow.

## [0.2.532] - 2026-10-08

### Security

- A wallpaper file name could run as shell code at the next theme switch:
  theme fields were assigned with `eval`. They are now assigned as data,
  `themes.toml` values are written as real TOML strings, and wallpapers
  whose names contain `"`, `$`, a backtick or a control character are
  skipped. AppleScript receives wallpaper paths as arguments, not text.
- Theme switching reloaded any Neovim server whose socket it found under
  `/tmp`, including one another local user had planted. It now only talks
  to sockets you own, in a directory you own (Neovim 0.10+ locations,
  including `$TMPDIR/nvim.$USER` on macOS).
- `dot registry install` no longer runs module code: archives with
  templates, scripts or chezmoi special files are refused before chezmoi
  sees them, the preview is a file listing, and the apply uses neither your
  chezmoi config nor its state. The index must carry a valid minisign
  signature from `security/registry.pub`, cannot roll back to an older
  `updated`, and is fetched from `https://doc.dotfiles.io/registry.json`.
- Release downloads are checked against SHA-256 values kept in the repo
  (`versions.env`, the chezmoi pins), not only against the checksum file
  published beside them. The Charm apt keyring must hold exactly the pinned
  key; the pin is corrected to `ED927B38…`, as the old value matched no key
  Charm serves.
- Apply-time installs are pinned: `go install` and `cargo install
  --locked` use exact versions, tmux plugins a verified commit, and the AI
  CLIs the newest release at least 7 days old. `mistral-vibe` is removed.
- The default MCP servers install from hash-pinned PyPI wheels and a
  committed npm lockfile; the previous npm pins named versions that do not
  exist. `dot doctor`'s MCP checks read `type` as Claude does, check every
  server's paths, and scan `~/.claude.json` and project `.mcp.json` files.
- The local Claude proxy limits request size, time and concurrency, starts
  `claude` without other MCP servers or the proxy's own key, and replaces a
  token file that others can read.
- Keychain secrets go to `security` on stdin rather than in its arguments,
  and shell start-up loads secret buckets without a temp file.
- Terminal output from the registry, the model and the TUIs is stripped of
  control and bidi characters, and `dot-sys verify` refuses repeated keys.
- Release workflows treat tags and inputs as data, read-only checkouts no
  longer keep the job token, and the release jobs block outbound network
  access except to the hosts they use.

### Fixed

- Repository hooks run again under the global `core.hooksPath`, including
  the pre-commit framework's gitleaks and shellcheck hooks: each global
  hook first runs the repository's own hook of the same name.
- A rolled-back theme switch left chezmoi recording the failed apply, so
  the next `dot upgrade` stopped on "has changed since chezmoi last wrote
  it". The rollback now restores those records, and an unmanaged niri
  config no longer fails a switch.
- The secrets auto-loader called `dot env load`, which the mise handler
  intercepts, so no bucket ever loaded; it now calls `dot secrets load`.
- `dot restore --git REF --dry-run` is a dry run, and refs that look like
  options are refused.
- `dot init` without a terminal requires `--yes`; `dot-bootstrap` checks
  out only a release tag signed by a pinned key.
- The cargo aliases that called themselves are gone.

### Changed

- CI checks for download-to-shell patterns in YAML and Dockerfiles too,
  installs ripgrep where it scans (several checks had silently passed
  without it), and lints workflows for script injection.

## [0.2.531] - 2026-10-01

### Added

- `dot upgrade` and `dot ai` ask before they change the machine, and
  ask everything up front. `dot upgrade` offers to install mise (through
  Homebrew, or the pinned release verified against its checksums) and
  asks whether to upgrade system packages too (Homebrew, apt, dnf or
  pacman). `--yes` or `DOTFILES_YES=1` answers yes; with no terminal to
  ask, the answer is no and nothing extra is installed.
- `prefix T` opens the theme picker in a tmux popup and `prefix C-t`
  switches to a random theme. `~/.config/tmux/local.conf`, when present,
  is sourced last for your own overrides.
- Neovim follows the active theme through a generated `dotfiles`
  colourscheme and lualine theme.
- `DOTFILES_PACKAGES_TIMEOUT` (default 10 seconds) limits each
  `dot packages` query.

### Changed

- Every theme meets WCAG AAA contrast (7:1 for text) in light and dark,
  including kitty's 256-colour grey ramp.
- The tmux bars use Apple's system colours: the session badge is unique
  per session, and the top bar carries the window list and the CPU,
  memory and battery indicators, with the same elements at any width.
  kitty cells are 30% taller.
- The doc.dotfiles.io footer links the author's name to
  https://sebastienrousseau.com/ (`rel="author"`), and the shared Lucid
  footer matches dotfiles.io's byte for byte. The feeds keep the plain
  copyright line.
- The manual and README describe the mise and build-cache setup as it
  is. They no longer show a `GITHUB_TOKEN` exported from mise `[env]`
  (the config forbids that), `/tmp/builds` caches (now
  `~/.cache/dot/builds`), a shared Cargo `target-dir` (deliberately
  unset) or a chezmoi-managed `~/.config/mise/config.toml` (the managed
  file is `conf.d/00-dotfiles.toml`).
- The repository no longer carries the maintainer's personal address.
  Identity lines use the GitHub noreply address, and `KEYS.asc` lists
  the signing key under it (`git tag -v` reports that principal). The
  Code of Conduct and MAINTAINERS point to
  https://sebastienrousseau.com/contact/; OSS-Fuzz keeps the personal
  address, which it needs as a Google account.
- CI: the tmux screenshot contract waits for the status bar and for
  tmux to leave the prefix table, and the manual build caches its apt
  archives (the cache never saved before) and no longer installs the
  unused 629 MB `texlive-fonts-extra`.

### Fixed

- mise authenticates its own GitHub API calls through
  `github.credential_command = "gh auth token"`. Without it, one
  `mise install` lockfile refresh could use up the anonymous
  60-requests-per-hour budget, and later installs and `self-update`
  failed with 403. The token stays inside mise: `[env]` still exports
  none, and the test that guards this now checks `[env]` specifically.
- `dot theme` no longer times out on chezmoi's state lock, and its
  picker no longer lists rows twice.
- A `chezmoi apply` into a temporary HOME no longer replaces the real
  macOS auto-theme agent, so light/dark switches keep re-theming.
- lazy.nvim can update plugins whose upstream files use CRLF: the
  global `eol=lf` policy no longer applies inside
  `~/.local/share/nvim/lazy/`, where it made them look modified.
- A package manager that never answers no longer hangs `dot packages`;
  it shows `timed out` and the rest are still listed.
- `dot upgrade` asks for sudo before Homebrew cask upgrades that need
  it, or names those casks when there is no terminal, and says which
  casks are left if `brew upgrade` fails.
- `allowed_signers` trusts the owner's keys under the GitHub noreply
  address, so commits made with it verify as `G`.
- The commit-msg hook adds `Assisted-by` to the existing trailer block,
  so git still parses the `Signed-off-by` before it.

## [0.2.530] - 2026-09-29

### Fixed

- `upd` no longer upgrades the Go project you run it from. Its Go step
  ran `go get -u all` in the current directory, which upgraded every
  dependency of that module and rewrote its `go` directive. Go has no
  global module set, so the step is removed; Go toolchains stay with
  mise.
- `update --help`, or any unknown flag such as `update --dry-run`, no
  longer runs a full update. Unknown arguments were ignored, so either
  ran brew upgrade, `sudo apt upgrade -y`, npm, cargo, pip and a chezmoi
  pull. `--help` now prints usage; an unknown option exits 2 before
  anything runs.
- `update` and `upd` report failed steps instead of claiming success.
  A failed npm, pnpm, rustup, cargo, gem, brew or deno update printed
  "updated successfully"; rustup, pip and the chezmoi pull in `update`
  printed "Done:" whatever happened. On a PEP 668 (externally managed)
  Python every pip install fails, and each run said it had succeeded.
- `upd` no longer leaves nine `*_output` variables set in your shell.
- `version-sync` updates bare `vX.Y.Z` references under macOS sed. Its
  rule relied on GNU `\b`, so a local run on macOS left 184 files
  stale, `install.sh`'s default version among them. Releases, which
  run on Linux, were unaffected.
- `install.sh` names the migration it runs. `version-sync` had
  restamped the 0.2.503 migration's label with every release number.

### Changed

- The mutation gate and the source-grep and complexity ratchets run
  under Merge Gate, so they now block merges; before, none of them
  could.
- Complexity burn-down: `update_programming_tools`, the `update`
  script and the v0.2.503 migration now meet the limits. The baseline
  is down to 214 over-limit units. Each refactor was verified
  byte-identical against a golden harness.
- Tests run the code they check. The source-grep ratchet dropped from
  188 to 170 lines. New behavioural suites cover the update aliases,
  the `update` script, the v0.2.503 migration and `version-sync`'s
  rewrite rules; the attestation and A2A tests run the code instead of
  grepping it.
- Dependencies: x/ansi 0.11.8 in the Go TUIs, jsonschema 4.26.0.

## [0.2.529] - 2026-09-28

### Security

- Go toolchain pinned to 1.26.8 (`mise.toml`, lockfiles and a
  `toolchain` directive in every `go.mod`). go1.26.5 and earlier have
  reachable stdlib vulnerabilities (GO-2026-6218 net/url, GO-2026-6090
  crypto/tls, GO-2026-6088 encoding/xml, GO-2026-5972 encoding/asn1).
  A new `govulncheck` workflow scans every Go module on change, on
  `main` and weekly.

### Fixed

- `dot theme rebuild` no longer crashes with no wallpapers. It used to
  die before writing even the fallback themes. A `.heic` without
  ImageMagick no longer ends in a bare exit 127, and `--list` works
  without ImageMagick.
- Linux dynamic HEIC wallpapers apply again. `wallpaper-sync` called a
  converter before it was defined, so no frame was ever extracted.
- `compress` names its archive correctly under zsh. With zsh's 1-based
  arrays, `compress tar a.txt` wrote a hidden `.tar`.
- `dot fleet drift predict` survives a corrupt history line (it exited 5).
- The drift dashboard names the orphans file. It printed
  "pretty_path: command not found" and an empty path.
- `version-sync.sh` backups keep same-named files apart. The four
  `README.md` backups overwrote each other.
- `dot perf` rejects a missing or non-numeric flag value (exit 2).
  Before, `--runs` with no value exited silently and `--runs 0` divided
  by zero.
- `dot theme random --mode=` is validated.
- `ai-update` reports each failing updater and exits 1. Before, one
  failure stopped or hid the rest.
- The `version-consistency` pre-commit hook runs `release-preflight` in
  development mode, as CI does. Doc and manpage commits after a release
  no longer fail it.
- CI: the mutation gate full-fetches the base branch. A shallow fetch
  could leave no merge base and fail with exit 128.

### Changed

- Complexity burn-down. These now meet the limits (cyclomatic ≤ 10,
  cognitive ≤ 15, Halstead difficulty ≤ 30, ≤ 60 lines per function):
  `dot theme`, `dot apply`, `ai-update`, `dot ai`, `dot perf`,
  `dot health`, `dot fleet` (now in modules), `dot aliases`, `dot lint`,
  the drift dashboard, A2A conformance, alias governance, branch-cleanup,
  the feature-matrix gate, `version-sync.sh`, `rebuild-themes.sh`,
  `wallpaper-sync.sh`, the archives aliases and the coverage runner.
  The CI-enforced baseline, introduced at 265 over-limit units, is now 217.
  Each refactor was verified byte-identical against a golden harness.
- The coverage runner's aggregator moved to
  `tools/ci/coverage_aggregate.py`; `run-coverage.sh --print-ps4` prints
  the trace format.
- Tests run the code they check. The source-grep ratchet dropped from
  195 to 188 lines. New behavioural suites cover apply phases, perf
  scoring, branch-cleanup, lint, rebuild-themes, wallpaper-sync and the
  archives functions.
- Dependencies: bubbles 1.0, Debian 13 and Ubuntu test images, and
  GitHub Actions updates.

## [0.2.528] - 2026-09-27

### Security

- Agent RBAC kept the caller's role across mode switches. `dot mode set`
  rewrote `agent-mode.env` without `DOT_AGENT_ROLE`, so under strict
  enforcement a viewer could run `dot mode set ask` then
  `dot mode set apply`. The role is now carried forward.
- `dot agent delegate` now checks that the caller's role may use the
  delegate's profile; before, a developer on `apply` could run an
  `audit`-profile delegate.
- `dot fleet enforce` writes the same profiles file `dot mode` enforces
  (it ignored `AGENT_PROFILE_CONFIG`).
- The chmod pre-commit check catches `chmod 777/666` anywhere on a
  command line (`sudo chmod 777`, `x && chmod 666`, `chmod 0777`,
  `chmod -v -R 666`); it only matched line starts. The TLS check flags
  `-k` inside a flag cluster (`curl -sk`, `curl -fsSLk`) and no longer
  fails on a tree without curl or wget.

### Fixed

- `dot verify` reports drift. It read the exit code of `chezmoi diff`,
  which is 0 whether or not anything differs, so drift was "clean".
- `dot <TAB>` completes `agents`, `aliases`, `patterns` and `registry`
  in every shell; the command registry listed their subcommands only.
- `bm`: re-adding a name repoints it instead of breaking `bm goto`, and
  names are matched literally (`bm remove a/b` no longer crashes sed).
- `dot manual --help` shows the usage block, not the license header.
- `tools/maintenance/check-updates.sh` no longer throws an arithmetic
  error on zero updates, repeats actions on every run, or stops silently
  without a `CHEZMOI_VERSION` pin or GitHub API access.

### Tests

- One repo-wide hygiene suite (portable shebang, `bash -n`, shellcheck
  for the 43 extensionless executables CI lint never covered) replaces
  the per-file checks in 96 suites.
- About 45 more suites run the code instead of grepping it. Source-grep
  baseline: 195 lines, down from 434.

## [0.2.527] - 2026-09-26

### Security

- The MCP policy's `requireOauthForHttpTransports` now covers
  `streamable-http` servers. It only checked plain `http`, so a
  streamable-http server (the current remote MCP transport) registered
  without OAuth2 passed. The HTTPS rule reports one verdict for both
  transports instead of a success line beside a failure.

### Tests

- Four more suites run the code instead of grepping it: the strict alias
  policy, branch-cleanup (on fixture repos, with restore), doctor-unified
  flag routing, and the MCP doctor policy. Source-grep baseline: 434
  lines, down from 473.

## [0.2.526] - 2026-09-26

### Fixed

- aider starts again. mise installed it on the default Python 3.13, where
  it crashes at import (pydub needs the stdlib `audioop` module, removed in
  3.13); its environment is now built on Python 3.12, and `dot ai install
  aider` uses the same pinned spec.
- `dot doctor` no longer warns on a healthy mise machine. The PATH-length
  thresholds apply to the entries that are not mise tool directories
  (those are there on purpose), duplicates warn at any length, and doctor
  stops adding a duplicate `~/.local/bin` of its own. The zsh-hook count
  fires each hook once first, so self-removing deferred-init hooks are no
  longer reported as per-prompt work.
- The zsh lazy-layer `preexec` hook removes itself once the layers are
  loaded by other means (`dot load`, background prewarm).

## [0.2.525] - 2026-09-26

### Changed

- chezmoi moves from 2.47.1 (March 2024) to 2.72.2: `install.sh`, the
  devcontainer and every CI workflow install it, and MINIMUM-TOOLCHAIN
  records it as the floor, since CI no longer exercises anything older.

### Fixed

- `dot upgrade` no longer stops at `~/.npmrc` after `npm login`. The file
  is now a chezmoi modify-template that keeps the registry auth lines
  already in it; as a plain template it dropped them on every apply and
  chezmoi's overwrite prompt failed without a terminal. A token set in
  chezmoi data still wins for its registry.
- zsh keeps the lazily loaded alias and function layers after their first
  use. zsh runs `command_not_found_handler` in the forked child, so the
  layers it sourced died with it and every lazy call re-sourced them; a
  `preexec` hook now loads them in the shell itself.

### CI and tests

- The unit test suite installs chezmoi, so the template-rendering tests
  (zshrc, alias layers, gitconfig, installer, cross-platform branches)
  run in CI instead of skipping. Tests that relied on the host's own
  chezmoi source or data now render against the checkout in a sandbox.
- `Merge Gate` fails when a required job fails or is cancelled; it used
  to be skipped, which GitHub counts as passed.
- The framework-invariants suite gives each suite 360s and reports a
  timeout as one.
- A build-cache test no longer writes to the real `~/.cache` when run
  on a machine with the dotfiles installed.
- The unit test suite installs a pinned, checksum-verified fish 4.9.3,
  so the fish tests run in CI instead of skipping (Ubuntu ships 3.7).
- Four more suites run the code instead of grepping it: the fish `dot`
  completion (asks fish what it completes), the `dot aliases`
  subcommands, `health.sh` (from a fixture, with a recording heal stub)
  and the coverage runner (on a fixture project). The source-grep
  baseline falls from 520 to 473 lines.

## [0.2.524] - 2026-09-26

### Security

- `install.sh` no longer installs chezmoi when its checksum does not
  match. The embedded verifier, which the standalone release installer
  uses on machines without Homebrew or chezmoi, relied on `set -e` inside
  an `if !` subshell, where bash ignores it: a failed `sha256sum -c` fell
  through to the install and reported success. Every step now stops on
  failure. Installers up to and including v0.2.523 are affected.

### Fixed

- The lazy alias layer loads on hosts without nmap or ufw (nearly every
  Mac): those two alias files ended with a top-level `return` that, once
  concatenated into `91-ux-aliases-lazy.sh`, stopped every alias file
  after them (subversion, terraform, tmux, update, uuid, vagrant, wget,
  yarn) from loading.
- `dot sync --pull` fetches and applies and `dot sync --check` previews,
  as documented; both flags used to be passed to `chezmoi apply`.
- `dot env use node@22` and other versioned mise specs are accepted; the
  name check rejected every spec with `@`, `:` or `/`.
- `dot ai ask` searches `defaults/dot_config/shell` and
  `defaults/.chezmoitemplates`; it searched paths that stopped existing
  when the chezmoi root moved to `defaults/`, so only `docs/` was used.
- `dot-launch-or-focus` without niri launches the app by its short name
  with its arguments intact.
- `tools/release/package-policy-bundles.sh` finds the policy files under
  the chezmoi root.
- `is_wsl` returns 1, not 2, when `/proc/version` is missing.

### Changed

- The support matrix, MINIMUM-TOOLCHAIN and the manual's platform
  appendix match CI: macOS CI is Apple Silicon only, Ubuntu CI is 24.04,
  and `windows-latest` runs PowerShell 7.6 (the floor stays 7.4 LTS until
  2026-11-10). The appendix's feature table drops AeroSpace, which the
  repository does not configure.
- doc.dotfiles.io and dotfiles.io share one Lucid theme; code uses Monaco
  before Menlo on macOS so command hyphens read as hyphens.
- The three macOS performance gates that flaked on slow runners take the
  median of five samples; budgets are unchanged.
- Tests: 14 more suites run the code instead of grepping it (749 -> 520
  source-grep lines), which is how the fixes above were found.

## [0.2.523] - 2026-09-24

### Security

- Require a key on the local AI gateway (`dot-ai-serve`): `DOT_AI_API_KEY`
  or a generated 0600 token shared with `dot ai proxy local on`. Refuse
  requests whose `Host` is not the gateway's loopback address (DNS
  rebinding), compare keys in constant time, and run the `claude` engine
  with all tools disabled in an empty temporary directory.
- Verify downloads before they run: the Nix installer in `dot-bootstrap`
  (pinned release and SHA-256), the Ollama tarball in `ai-update` (release
  `sha256sum.txt` before `sudo tar`), the `ai_core` llamafile (pinned
  revision and SHA-256) and the kiro-cli Linux archive (release manifest).
- Linux plugin sandbox: kill x32-ABI system calls on amd64, deny
  `rt_sigqueueinfo`/`rt_tgsigqueueinfo`, and close inherited descriptors
  before exec. CI adds an arm64 Linux runner.
- `dot secrets`: refuse key names with path separators or a leading `-`/`.`,
  and never export bucket keys that are not shell identifiers.

### Fixed

- `dot rollback git-reset` no longer discards uncommitted work: it aborts
  unless changes are stashed (untracked files included) and keeps the
  previous HEAD on a `rollback-backup/<timestamp>` branch.
- `install.sh` keeps an existing `chezmoi.toml` (it was overwritten when it
  lacked `sourceDir`), and `--minimal`/container installs select the minimal
  profile in the per-host config instead of silently doing nothing.
- `dot fleet apply` rejects `--jobs 0` and non-numeric values (the throttle
  spun forever), ssh targets starting with `-`, and host names containing
  path separators; ssh gets `--` and keep-alive options.
- Plugins that overrun the stderr budget are rejected for it promptly
  instead of stalling on a full pipe.
- zsh takes the `compinit -C` fast path when the completion dump is fresh;
  the old check needed `EXTENDED_GLOB` and always rebuilt.
- `vibe-delegate` keeps its scratch files in a private temp directory
  (macOS `mktemp` left the `XXXXXX` literal, so runs collided in `/tmp`).
- Global `mise` installs run from a scratch directory, so npm install
  scripts no longer leave `archive-*` downloads in the dotfiles checkout.
- `dot doctor` no longer dies on macOS without Homebrew on `PATH` (it
  exited 127 with no output, `--json` included); the brew count reports n/a.
- `dot doctor --json` emits a JSON document shaped like `dot health --json`,
  and the chezmoi drift row is named `chezmoi state` so no two rows share a
  check name.
- `dot ai tools` probes each tool's version from a private scratch
  directory and reports the real version line. The npm Crush shim unpacked
  `archive-*` downloads into the current directory and its download
  progress was shown as the version.
- `dot fleet <unknown>` and `dot patterns view <unknown>` exit 1 naming the
  word; bare `dot attest -w`/`-F`/`-I`/`--max-age` is a usage error (exit 2).
- `dot restore --list`/`--latest` find the `backup_*` directories that
  `dot rollback backup` writes; `dot locks` keeps comment spacing; `dot
  profile show` prints the value on macOS; `dot aliases search` falls back
  to `grep -Ei` without ripgrep; `dot policy` logs under XDG state.
- The encryption check on Linux without `lsblk` exits 2 and says it cannot
  tell, instead of passing by omission.
- `dot-theme-sync` no longer crashes on macOS `/bin/bash` 3.2 when
  reloading Neovim (`local -A` needs bash 4).

### Changed

- All of doc.dotfiles.io is built with local ssg and the Lucid theme,
  replacing MkDocs Material: the documentation pages from `docs/_toc.yml`,
  the landing page, and the manual under `/manual/`, with every internal
  link checked (`make docs`). The manual keeps the terminal logo and
  green-on-ink palette (WCAG AAA in light and dark).
- The support matrix and minimum-toolchain pages match what CI runs:
  macOS CI is Apple Silicon only (`macos-14`, `macos-latest` = macOS 26),
  Ubuntu CI is 24.04, fish is the default shell, Fedora needs 41+, and
  Windows PowerShell 7.4 LTS is CI tested.
- Tests: behavioural cases replace source-grep assertions in the theme
  sync, critical-path and error-prone suites, a source-grep ratchet keeps
  the count from growing, and the behavioural-only coverage lane is gated.

## [0.2.522] - 2026-09-21

### Fixed

- Classify Ghostty's macOS-native mirror separately from chezmoi-managed files
  so targeted theme changes do not fail on an unmanaged mirror. Preserve
  renderer diagnostics with the transaction instead of discarding errors.
- Build Go helpers with private temporary directories despite stale shell/Go
  settings; preserve existing binaries and report attempted build failures.
- Wait for tracked Treesitter parser work and fail headless Neovim upgrades on
  plugin errors, registry failures, or install timeouts instead of quitting early.
- Reuse valid cached chezmoi binaries in CI by parsing the actual version
  output; reject mismatched, malformed, prerelease, and failing binaries.
- Preserve upgrade summaries when the progress renderer exits: contain SIGPIPE,
  keep stderr open, and fall back to plain step output. Failed upgrades now
  return nonzero and explain detached, untracked, or dirty source checkouts.
- Declare the tree-sitter CLI required by current Neovim parser builds in the
  managed mise defaults.
- Keep manual release uploads and checksum manifests in agreement, including
  raw HTML, plain text, the search index, and the Markdown source archive.
- Fail manual publication on missing outputs or checksum mismatches; reject
  empty and symlinked assets and exclude build intermediates from checksums.
- Add consumer-download, tamper, missing-output, and fast-build regressions
  for the next sequential patch, v0.2.522.

### Added

- Seventy-two deterministic rendered-config baselines covering six terminal/tmux
  consumers, two wallpaper families, both appearance modes and three platform
  inputs, checked on Linux and macOS CI hosts.
- A schema-defined inventory of 32 legacy theme transaction targets with
  adapter, format, ownership and snapshot-rollback contracts. This is audit
  evidence, not the future core's mutation authority.

## [0.2.521] - 2026-09-20

### Changed

- Began the production-hardening roadmap with an immutable release-identity
  preflight, same-commit reusable workflows, and task-scoped GitHub
  authentication instead of a globally inherited token.
- Promoted the verified, release-pinned installation path and tightened the
  npm bootstrap artifact contract.
- Added pure theme plans plus serialized, journaled theme transactions with
  pre-apply validation and automatic file/symlink rollback on required
  failures.
- Hardened AI CLI theme adapters with typed outcomes, malformed-config
  preservation, compare-before-commit writes, and global/per-provider opt-outs.
- Added an independently versioned palette audit covering truecolor, xterm-256,
  focus/selection contrast, perceptual separation, and color-vision simulation
  across all 228 themes; stabilized semantic status colors in both modes.

## [0.2.520] - 2026-09-13

### Added

- `docs/guides/MACOS_ICLOUD_SYMLINKS.md`, documenting what the hook does, the
  cases it refuses, and how to resolve each one by hand.
- A safety regression suite and a unit suite for the hook, covering the refusal
  paths that the destructive version never had.
- Performance budgets for the shell startup path, with the budget table and its
  rationale in `docs/operations/PERFORMANCE_BUDGETS.md`.
- A gate-integrity regression test asserting that the safety checks cannot be
  disabled without a test failing.
- `dot mcp serve` — a real stdio Model Context Protocol server, where the
  published card had previously described one that did not exist. Full
  lifecycle with version negotiation across three protocol revisions,
  `tools/list`, `tools/call`, resources and logging, with proper JSON-RPC
  error objects. All four tools are read-only and run from closed argument
  vectors without a shell; the mutating operations are deliberately
  unreachable. Go, standard library only.
- A feature matrix covering every routable command, flag, environment
  variable and config key, each row naming the regression test, benchmark,
  example and manual section that covers it. The gate fails when a command
  gains no row, or when a row names a test or example that does not exist,
  so coverage cannot be claimed in the table without being written.
- `dot attest --verify` (`--json|-j`, `--max-age|-a`): checks a workstation
  evidence record against the attestation policy by running `lib/wasm-tools`
  as WebAssembly under `wasmtime`. The module gets stdin, stdout and a clock
  and nothing else — no filesystem, no network, no environment — so the
  verdict does not depend on the tools installed on the machine under review.
  Eleven checks cover evidence freshness, the required identity fields, the
  git signing configuration, the agent profile and MCP health.
- `scripts/diagnostics/attest-verify.sh`, the caller behind that flag: it
  resolves the module and the runtime, builds the module on demand when a
  Rust toolchain is present, and forwards an evidence file, a pipe, or a
  fresh `dot attest --json`.
- `dot-sys` gained a real `wasm32-wasip1` target, a general JSON reader
  (`dot_sys::json`), an RFC 3339 UTC parser (`dot_sys::time`), the policy
  itself (`dot_sys::attest`), a `verify` subcommand, `--help` and
  `--version`, two more fuzz targets (`fuzz_json`, `fuzz_verify`), a fourth
  example, a second benchmark suite, and `tests/wasm.rs`, which executes the
  built module in a runtime rather than merely inspecting the artefact.
- `rust.yml` gained a `wasm` job: clippy for the target, a build, an
  execution assertion, the WebAssembly integration tests, the shell caller's
  test, and the `.wasm` uploaded as an artefact.

### Changed

- Bash line coverage went from 59% to **98.14%**. Roughly half of that came
  from fixing the measurement rather than adding tests: untraceable lines sat
  in the denominator, 540 of 706 test files discarded their traces through
  `2>&1`, silent timeout kills were counted as passes, and the sweep's `PS4`
  truncated at 100 characters so the figure depended on how long your checkout
  path was. Correcting those alone moved it 59.36% to 72.29% with no new test
  written. Both Go modules are at 100%, where fuzzing found four defects.
- The terminal palette now takes more than one colour from the wallpaper.
  `term.bg` had two distinct values across all 228 themes; it now has 36, and
  the status bar carries a secondary and tertiary alongside the accent. The
  background is *tinted* rather than replaced — lightness is unchanged, so the
  low-eye-strain surface the engine was built around is preserved, and
  `DOTFILES_TERM_TINT=0` restores the flat neutrals.
- Rust is no longer managed by mise. Its plugin exports `RUSTUP_TOOLCHAIN`,
  which silently overrides `rust-toolchain.toml` in every project — a
  repository pinned to 1.98.0 was being built with 1.97.1, and a local "all
  green" said nothing about CI. rustup governs instead, so each project's own
  pin is honoured.
- `~/.cargo/config.toml` no longer sets a global `target-dir`. Cargo takes an
  exclusive lock on it, so every repository sharing one path serialised: a
  build in one project blocked `cargo test` in another, and cargo prints
  nothing while it waits, so it read as a hang. sccache recovers the shared
  dependency cache without the lock.
- mise's tool directories are promoted above Homebrew and the shims on `PATH`,
  fused into the existing dedup pass rather than added as a second walk.

### Fixed

- AI provider dispatch now uses the installed CLIs' prompt modes; OpenCode
  installs through its native mise backend. Noninteractive status checks no
  longer open terminal pickers. Reviewed upstream installer checksums are refreshed.
- Ollama prompts and interactive chat default to `qwen3.5:4b`; set
  `DOTFILES_OLLAMA_MODEL` to select another downloaded model.
- Neovim configures the current Treesitter and mason-lspconfig APIs, preserves
  custom debugger configurations, and uses Mason's Python debug adapter.
- Health checks recognize named SSH key pairs and the configured age identity;
  doctor includes Codex and reports absent optional AI providers as information.
- Homebrew's rustup is available in the shared shell and Fish paths. Go uses
  its system temporary directory instead of a potentially missing custom directory.
- Terminal test fixtures explicitly control `NO_COLOR`.

- `dot doctor`, `dot health`, `dot fleet`, the scorecard and the drift dashboard
  no longer report permanent drift on macOS. The iCloud symlink hook is a
  `run_before_` script that chezmoi lists as pending on every apply by design,
  which made plain `chezmoi verify` exit 1 and every `chezmoi status` line
  count read 1 on a fully synchronised machine. Those callers now pass
  `--exclude=always`; files, directories, symlinks and `run_once`/`run_onchange`
  scripts still count as drift.
- markdown-preview.nvim no longer blocks `dot upgrade`'s plugin sync. Its build
  step ran `cd app && npm install`, which rewrote the upstream `app/yarn.lock`
  on every build and left the checkout dirty, so Lazy refused to update it.
  The spec now uses upstream's `mkdp#util#install`, which downloads the
  prebuilt preview server and leaves the checkout untouched.

- Replaced the destructive mechanism behind the macOS iCloud symlink hook. The
  previous implementation could remove real content from `~/Documents` and
  `~/Desktop`; the replacement only ever removes an empty directory, refuses to
  act on a non-empty one, and leaves an existing correct symlink untouched.
- Reported what it declined to do, and why, instead of failing silently.
- The health-probe record no longer claims `"engine": "wasm"` when it was
  produced by a host binary. `ENGINE` is now `cfg`-selected, so the field
  states where the bytes were actually computed: `wasm` from the module,
  `native` from the host build. This is what makes the field evidence rather
  than a label, and both halves are asserted in CI.
- Corrected the documentation that described `lib/wasm-tools` as vendored
  third-party tooling or as "not actually WebAssembly": `docs/ECOSYSTEM.md`,
  `docs/architecture/REPO_LAYOUT.md`, `docs/STRUCTURE.md`,
  `docs/ARCHITECTURE.md`, `docs/reference/TOOLS.md` and `REUSE.toml`.
- `workbench.colorTheme` had been commented out on every machine this was
  ever applied to. A template newline was chomped, welding the setting onto
  the comment above it. Two thirds of the theme labels also named themes no
  extension registers — "Tokyonight Mocha" and "Everforest Latte", where
  Mocha and Latte are Catppuccin flavours rather than a general dark/light
  suffix. The editor is now pinned to Catppuccin, and the icon theme ids are
  the ones the extension actually declares.
- Twelve documented defects, each with a regression test proven to fail
  against the unfixed code first: `dot theme set` aborting before its picker,
  `dot fleet namespace set` reporting success while writing nothing,
  `dot agent delegate` requiring a GNU `timeout` absent from stock macOS, a
  registry cache keyed by path so changing the URL served a stale index for
  six hours, and `dot doctor --audit` routing to a script not in the tree.
  Two of the reported findings turned out to be wrong, and correcting them
  was more useful than fixing them.
- `chezmoi apply` no longer silently discards edits made directly in `$HOME`.
  Local drift is captured into the source instead of overwritten.
- macOS home folders (`~/Desktop`, `~/Documents`, `~/Public` and the rest) are
  excluded from chezmoi management entirely, as a second layer beneath the
  iCloud hook's own refusals.
- `docs-coverage.sh` and `traceability-coverage.sh` stopped masking their own
  exit codes, so a failing gate now fails.
- `dot benchmark` is routed. Every layer but the router already had it.
- `dot upgrade` no longer hangs on a question nobody can see. Each phase's
  output is captured to a log, so when `chezmoi update` met a locally edited
  managed file it asked "has changed since chezmoi last wrote it?" on the
  terminal's tty while the run looked merely slow. The step runner now closes
  stdin and passes `--no-tty`, so the prompt fails fast, the step is marked
  failed, and the surfaced tail names the fix (`chezmoi apply` to choose per
  file, or `chezmoi update --force`).
- `dot upgrade`'s Neovim phase actually syncs plugins. `nvim -l` does not
  load `init.lua`, so `scripts/nvim/headless-upgrade.lua` never found
  lazy.nvim and logged "skipping plugin update" on every run. The phase now
  passes `-u` with the user's `init.lua` (honouring `XDG_CONFIG_HOME` and
  `NVIM_APPNAME`) ahead of `-l`, and reports a visible skip when there is no
  config to load.
- `dot doctor` no longer warns about a missing `cargo-install-update` on a
  machine that has no `cargo` for it to run through; the check now reports
  "not needed" there and keeps warning where a Rust toolchain is present.

## [0.2.519] - 2026-08-13

### Added

- Implemented the Model Context Protocol server the discovery card has always
  advertised. `dot mcp serve` now speaks JSON-RPC 2.0 over newline-delimited
  frames on stdin/stdout: `initialize`, `initialized`, `ping`, `tools/list`,
  `tools/call`, `resources/list`, `resources/read`,
  `resources/templates/list`, `logging/setLevel`, and a clean shutdown on EOF.
  It is a third Go module, `defaults/dot_local/share/dot-mcp`, deployed to
  `~/.local/bin/dot-mcp`.
- Served four read-only tools — `mcp-doctor`, `agent-mode`,
  `workstation-attestation` and `fleet-status` — each a fixed `dot` argument
  vector run without a shell, and five read-only resources covering the MCP
  policy, the MCP registry, the agent profiles and both discovery cards.
  Mutating paths are deliberately not exposed.

### Changed

- Corrected `.well-known/mcp/server-card.json` to describe the server that now
  exists: the stdio transport is `dot mcp serve` rather than the one-shot
  `dot mcp --strict --json` audit, and the declared tools, resources and
  capabilities are pinned to the running registry by tests that fail in both
  directions. `entrypoints.mcp` in the A2A card was updated to match.

### Fixed

- Rendered the Nerd Font check as a chezmoi template so its verified-download
  dependency is resolved before an apply begins. This avoids an unreliable
  nested `chezmoi source-path` call while chezmoi is executing the hook.
- Added a real-apply regression test for the font hook's source resolution.

## [0.2.518] - 2026-08-13

### Changed

- Added binary-aware cached initialization for mise and zoxide in PowerShell,
  bringing PowerShell startup behavior in line with Bash, Fish, Nushell, and
  Zsh.
- Activated the existing PowerShell 7.5.2 mise installation in the managed
  workstation tool configuration, preventing an unresolved `pwsh` shim.
- Pruned duplicate and nonexistent PATH entries after deferred mise hydration
  so tool upgrades resolve through the current mise environment.

### Fixed

- Normalized chezmoi source paths ending in `defaults` in both Nerd Font hooks.
  This prevents a verified `dot apply` from failing to locate
  `lib/dot/verified-download.sh` after the v0.2.503 repository reorganization.
- Updated workstation diagnostics to recognize the PowerShell cached-init
  implementation instead of reporting a false shell-coverage warning.

## [0.2.517] - 2026-08-12

### Changed

- Updated the GitHub Actions minor/patch dependency group across the CI,
  security, release, documentation, and reliability workflows. The reviewed
  updates include Harden Runner 2.20.1, Checkout 7.0.1, CodeQL 4.37.6,
  Checkov Action 12.3115.0, Paths Filter 4.0.3, and Build Provenance 4.2.2.
- Refreshed all same-repository reusable workflow pins from the v0.2.511
  baseline to the immutable v0.2.516 commit.

### Fixed

- Kept the block-mode egress and documentation-drift contract tests aligned
  with the reviewed Harden Runner 2.20.1 SHA, preventing dependency updates
  from invalidating otherwise-correct CI security policy checks.
- Documented Dependabot's current support for grouped updates to immutable
  same-repository reusable workflow references.

## [0.2.513] - 2026-08-06

- **Verified module registry installation.** `dot registry install` now validates the v1 index, verifies immutable archive SHA-256 digests, rejects traversal and link-bearing archives, previews with chezmoi by default, and applies only with explicit `--yes`. CI validates the published registry contract and JSON Schema.
- **Native PowerShell daily workflow.** `dot.ps1` now handles core chezmoi operations, status, doctor, mise inventory, agent checks/listing, and local fleet status without bash. Windows CI exercises the cmdlets directly, and the parity matrix now distinguishes native behavior from bash bridges.
- **Checksum-verified self-healing tools.** Nushell, Pueue, Wasmtime, SOPS, Yazi, and Zellij recovery now uses exact mise/aqua pins instead of mutable GitHub release URLs and unverified executable downloads.
- **Reproducible toolchain lock.** The development toolchain now ships a cross-platform `mise.lock` covering Linux, macOS, and Windows with exact download URLs and available SHA-256 checksums. Font archives, distro signing keys, and binary archives now fail closed on integrity or unsafe archive structure.

### Security

- Enforce signed commits, linear history, required merge/reliability/DCO/PR
  signature checks, conversation resolution, and up-to-date branches on
  `main`.
- Default GitHub Actions tokens to read-only, disable workflow PR approvals,
  enable secret push protection, and pin the SLSA reusable workflow to its
  immutable commit.
- Verify every remotely executed installer against a committed SHA-256
  allowlist. CI rejects direct download-to-shell execution and verifier
  bypasses.

### Fixed

- Make CLI snapshots hermetic across hosts by normalizing platform facts,
  installed-tool paths, versions, health counts, and timing measurements.
- Keep `dot health` best-effort when an interactive zsh startup probe fails or
  omits timing output, so macOS diagnostics still reach the health summary.
- Measure both unit and mandatory regression tests in Bash coverage, retain
  function-probe xtrace, and cache source normalization. Measured line
  coverage rises to 59.32%, the enforced floor rises to 58%, and aggregation
  now completes in seconds instead of minutes.
- Run the reliability audit's integration phase without repeating the full
  unit and regression suites.
- Keep `master` as a verified, fast-forward-only compatibility mirror of
  `main` for historical raw-content install URLs.
- Package a self-contained `dot` distribution including command modules,
  operational scripts, policies, schemas, help data, and the verified-download
  manifest. Previously published archives omitted the command modules required
  by most subcommands.
- Add `make install PREFIX=... DESTDIR=...` and `make uninstall` using the
  same tested staging path as release archives. Published releases now run a
  provenance-verified clean-install smoke test on Linux and macOS.
- Store CLI benchmark baselines under `XDG_CACHE_HOME` instead of requiring a
  writable source checkout.
- Make focused help work for `apply`, `agents`, and `registry`.
- Make an explicit version-sync target update `package.json` atomically and
  distinguish historical roadmap versions from current-version references.
- Correct documentation that conflated 100% executable-module mapping with
  measured Bash line coverage.

## [0.2.512] - 2026-07-21

### Added

- **`dot-ui`** — a shared Bubble Tea (Go) renderer for the `dot` CLI: themed
  tables across all list/table commands, a unified `dot-ui pick` that replaces
  fzf in the theme picker, and a step-runner façade. Degrades gracefully when
  Go is absent, so it never fails a `chezmoi apply`.
- **AI CLIs** — Kimi Code CLI support, with a Kiri compatibility shim.
- **Themes** — regenerated the full theme set from the updated wallpaper
  library; system wallpapers are now opt-in (only discovered themes are
  assembled); `bloom-light` is the new default theme.
- **`corralctl`** — scheduled daily repo sync.
- Symlink iCloud Drive folders into home.

### Changed

- **Theme engine overhaul** — terminals always use the dark palette with an
  AAA light ramp; Apple-consistent light ANSI ramp; accurate wallpaper counts
  and dominant-colour tracking; `dot-theme-sync` now drives through the shared
  UI.
- **mise** — folded `~/mise.toml` overrides into the managed base layer; bumped
  topgrade to 17.4.0 and dropped the typos pin.
- Bumped GitHub Actions pins (minor-patch group plus setup-go/node/python,
  codeql-action, and action-gh-release), folding Dependabot #977 and #978.

### Fixed

- **Themes / terminals** — readable light-mode palettes (fixed bg/fg with
  AA/AAA ANSI contrast); kitty now renders light themes, is opaque in light
  mode, and gets a runtime reloader; tmux client redraw across all servers so
  existing sessions refresh immediately; regen-proof fallback themes; correct
  macOS accent mapping and per-mode HEIC frame resolution; no workspace freeze
  or WallpaperAgent restart on apply.
- **git** — render `allowed_signers` and guard it on a missing key / unset
  email.
- **CI / reliability** — portable `timeout` shim for macOS (real `gtimeout`);
  reliability tests made portable and environment-tolerant; diagnostics
  scorecard to 100; copyright and coverage gate fixes.
- **aliases** — the CD-completion load-once guard now actually gates.
- Push the AUR package to `master`, not `main`.

## [0.2.511] - 2026-07-08

Bug-fix release: restore shell aliases that were silently dropped after the CD-completion fragment.

### Fixed

- **`reload`, `r`, `mkcd`, `quit` — and every alias/function defined after the CD-completion block — were undefined** whenever `compdef` was not yet available when `90-ux-aliases.sh` was sourced (profiles that don't run `compinit`, and fast-startup shells). The zsh branch of `defaults/.chezmoitemplates/aliases/cd/cd-completion.aliases.sh` skipped completion registration with a **file-scope `return 0`**; because that fragment is inlined into the single concatenated `90-ux-aliases.sh`, the bare `return` aborted the whole file, dropping `set_default_aliases()` (which defines `reload` et al.) and everything after it. Replaced the early-return with a positive `if command -v compdef …; then … fi` guard, so only the completion block is skipped when `compdef` is not ready.

### Changed

- **`scripts/version-sync.sh`**: excluded the two dated release write-ups (`docs/articles/2026-07-05-*.md`) from version verification. They record the release they shipped in ("shipped in v0.2.510" + release-tag link) as historical fact; the `--verify` pass was false-flagging those refs as inconsistent even though the update pass correctly leaves them alone.

## [0.2.510] - 2026-07-05

Post-v0.2.509 quality-of-life release: default branch renamed `master` → `main`, docs site relit with a custom dark + terminal-green MkDocs Material theme, shells warmed up (fish alias→abbr, zsh PATH prune), font bumped to 20pt across every terminal template, themes rebuilt from wallpapers.

### Added

- **Custom docs theme** (#960). doc.dotfiles.io now serves MkDocs Material with a bespoke palette (near-black `#0b0e14` background, terminal-green `#7ee787` accent), Inter + JetBrains Mono fonts, hero + 8-card feature grid landing page. Header, tabs, sidebar, TOC, admonitions, code blocks, tables, custom scrollbar all restyled in `docs/stylesheets/extra.css`.
- **CLAUDE.md `## Handing over commands` rule** (#959). Cross-project preference deployed to `~/.claude/CLAUDE.md`: when Claude Code needs the user to run shell steps themselves, it must hand them over as one runnable script file, not fenced code blocks or scattered one-liners.
- **`mirror-main-to-master` workflow** (#961). Fast-forwards `master` from `main` on every push during the rename grace period so bookmarked `raw.githubusercontent.com/…/master/…` install URLs keep resolving. Retire on 2027-07-05 per tracking issue #962.
- **fish alias-cache pre-warm** (#964). New `run_onchange_after_30-regen-fish-alias-cache.sh.tmpl` regenerates `~/.cache/fish/bash-aliases.fish` at chezmoi-apply time when the alias sources change, so the first fish shell after apply doesn't pay ~200ms rebuilding the cache from scratch.

### Changed

- **Default branch: `master` → `main`** (#961). GitHub-side rename plus 96 in-repo edits (workflow triggers, docs URIs, install URLs, ruleset filename, git aliases). Every `raw.githubusercontent.com/…/master/…` and `github.com/…/blob/master/…` reference now points at `/main/`. Workflow `pull_request:` / `push:` triggers keep `master` as a grace-period fallback until the mirror is retired.
- **Portability + missing commands** (#953). Ships as part of v0.2.509 via PR #953 (already tagged) — cross-platform fixes for macOS/BSD/Alpine/openSUSE (base64 `-D` fallback, `sort -V` stdin buffering, `date +%s%3N` guards, zypper/apk/pkg package-manager detection) plus wiring for `dot teleport`, `dot uninstall`, `dot policy`, `dot secret-audit`, `dot completion <bash|zsh|fish|nu>`, `dot fonts patch`. Cross-shell parity for `dot secrets load --shell posix|fish|nu` and auto-secret-load in bash/fish/nushell. See [v0.2.509 release notes](https://github.com/sebastienrousseau/dotfiles/releases/tag/v0.2.509).
- **Terminal font 12 → 20** (#963). `defaults/.chezmoidata.toml` and every terminal template (alacritty, wezterm, ghostty, kitty, waybar) bumped so a fresh install reads at 20pt across the surface.
- **Themes rebuilt** (#963). K-Means CIELAB color extraction re-run over all 206 detected wallpapers → 752 theme sections. Five dark themes removed where the underlying wallpaper is inherently light-toned (hello, iphone, valentine, modern, firewatch) — their `-light` counterparts kept.
- **Zsh PATH prune** (#963). The pre-existing dedup+prune tail in `00-core-paths.sh` was gated behind `[ -z "$ZSH_VERSION" ]`, so zsh never pruned. Now runs native zsh path-array iteration for zsh (89 → 77 entries with no non-existent dirs) alongside the existing bash 4+ associative-array and bash 3.x awk paths.

### Fixed

- **Fish startup 217 ms → 119 ms** (#963). `defaults/dot_config/fish/conf.d/aliases.fish.tmpl` now writes the bash-bridge cache as `abbr --add NAME -- VALUE` instead of `alias NAME=VALUE`. Fish's `alias` builtin creates one function per entry (~183 µs); `abbr` is a command-line-time expansion at ~40 µs. Sourcing the same 878-entry cache went 170 ms → 34 ms. Cache self-heals on upgrade (staleness now also fires on the old `alias` format).
- **Scorecard code-scanning alerts** (this release, #965). Nine `TokenPermissionsID` alerts closed by adding top-level `permissions: contents: read` (least-privilege default) to workflows that only declared job-level write permissions. One `PinnedDependenciesID` alert closed by hash-locking `requirements-docs.txt` via `pip-compile --generate-hashes` and switching pages.yml to `pip install --require-hashes`.

### Housekeeping

- Bumped `package.json`, `defaults/.chezmoidata.toml`, and every managed markdown reference from `v0.2.508` → `v0.2.510` (26 files consistent).
- Pruned the stale `feat/v0.2.509` local branch (its remote was deleted at merge time).
- Retired the `.git/*.sh` session helper scripts left over from the rename + docs-theme + housekeeping PRs.

## [0.2.508] - 2026-06-30

Makes `dot apply` / `dot update` behave like an OS package-manager update —
unattended and reliable on macOS — and converts the cross-platform required
check into an always-runs gate so documentation-only PRs are mergeable.

### Fixed

- **`dot apply` / `dot update` run unattended** (#946). They no longer stall on
  chezmoi's "file changed since chezmoi last wrote it" prompt, which could not
  be answered because chezmoi always runs under `gum spin`/captured output (no
  controlling TTY) and aborted with "could not open a new TTY". They now apply
  the canonical source with `--force` by default, like `apt`/system updates;
  local drift to *managed* files yields to the source. Opt back into prompts
  with `DOTFILES_INTERACTIVE_APPLY=1`, and keep machine-local tweaks in the
  unmanaged `~/.zshrc.local` or `~/.config/zsh/rc.d.local/*.zsh`.
- **macOS apply no-op** (#946). The concurrency lock used `flock(1)`, which does
  not exist on macOS — `! flock` took the "already running" branch and made
  `dot apply` exit 0 without applying anything. It now falls back to an atomic
  `mkdir` lock when `flock` is absent (portable to macOS/BSD). The optional
  AI-provider installer menu is also gated on real interactivity (TTY + not CI).

### Changed

- **CI required check** (#944). `Test on ubuntu-latest` (path-filtered, so it
  never ran on docs-only PRs and left them unmergeable) is replaced by an
  always-runs `Cross-Platform Tests` gate that reports success when the OS
  matrix is skipped and failure when it fails.

## [0.2.507] - 2026-06-30

This release ships the **`dot ai` cockpit** — an interactive Bubble Tea TUI for
the 18-agent AI fleet with a local Claude gateway — grows the bundled theme
collection from 150 to 173, and repairs the AI provider install path
end-to-end.

### Added

- **`dot ai` cockpit** — bare `dot ai` now opens an interactive Bubble Tea TUI
  to browse, launch, install, and monitor the AI fleet, backed by a local Claude
  gateway and an 18-agent provider roster (#936).
- **Floral theme collection** — grew the bundled themes from 150 to 173 (#940).

### Fixed

- **AI installs (`dot ai install`):** three reproducible failures (#942).
  - *Duplicate banner* — the cockpit shells out to `dot ai install <tool>` once
    per tool, and each subprocess reprinted the full command banner. `dotExec`
    now sets `DOT_AI_RAW=1`, matching the streaming path.
  - *amp* — `@sourcegraph/amp` publishes only prerelease-tagged npm versions,
    which mise filters out (`@latest` resolves to nothing). Routed to amp's
    native installer, pre-resolving `AMP_VERSION` to dodge an upstream bug where
    amp's own version fetch builds a malformed checksum URL.
  - *Cursor* — `cursor.com/install` User-Agent-sniffs and served marketing HTML
    to curl (failing the shebang check); now sends a browser UA to fetch the
    real install script.
  - Also unified the `dot ai tools` fallback install loop (amp/cursor/goose/grok
    were silently skipped there) and added an `ai` command summary line.
- **CI / release reliability:** theme nil-guard and shfmt-absent skip (#939);
  repinned a stale reusable shell-lint workflow and hardened pin-bumping (#937);
  the distribute workflows now poll for the release asset before consuming it
  (#931).

## [0.2.505] - 2026-06-04

Claude Code is no longer installed through mise/npm. npm 11 silently drops
the platform-native `optionalDependency` on global installs, leaving a stub
binary that errors with "claude native binary not installed". The fix moves
Claude Code to Anthropic's native installer and audits the other AI tools for
the same class of bug. This release also repairs Linux install breaks, hardens
cross-platform shell parity (bash, fish, nushell), and adds SPDX license
headers across the source tree.

### Fixed

- **Claude Code install** — switched off the mise `npm:@anthropic-ai/claude-code`
  pin onto Anthropic's native installer (`~/.local/bin/claude`, self-updating),
  which fetches the platform binary directly and sidesteps the npm 11
  optional-dependency bug. Bootstrap (`run_onchange_15-ai-cli-tools`), `dot ai`,
  and `dot apply`'s "install missing providers" flow all install Claude Code
  natively now instead of reinstalling the broken package.
- **Linux install breaks (every distro):** Neovim fetched `nvim-linux64.tar.gz`,
  an asset Neovim renamed after v0.10.3, so the pinned v0.11.6 download 404'd and
  aborted the whole provision run — now arch-aware (`nvim-linux-{x86_64,arm64}`)
  with ARM support; AIChat defaulted to a `latest` tag baked into the asset
  filename (also a guaranteed 404) — now pinned via `AICHAT_TAG`.
- **Clipboard (`cb`):** crashed under `set -u` on non-Wayland Linux
  (`$WAYLAND_DISPLAY` was referenced unguarded); added `command -v` guards, an
  `xsel` fallback, and clear per-backend (Wayland/X11/WSL) error messages.
- **Bash parity:** `dot_bashrc` shipped ~14 hardcoded aliases and none of the
  library functions — it never sourced the shared `~/.config/shell/*` hub. It
  now loads the same layers zsh does (867 aliases + 185 functions), matching its
  documented Tier-1 "Full" status.
- **fish/nushell `goto`/`cdls`:** these change directory but were run through a
  `bash -c` subshell, so the `cd` was discarded — they silently no-op'd.
  Reimplemented natively (fish functions; nushell `def --env`, the only form
  whose `cd` propagates to the caller).
- **Docs:** fixed 18 hardcoded absolute markdown links (`/home/seb/.dotfiles/…`,
  broken on GitHub and on any other machine) to file-relative paths.

### Changed

- **Removed two redundant mise pins** uncovered while auditing the other AI
  tools: `npm:codex-cli` (a legacy package — codex.js — that collided on the
  `codex` bin name; Codex is already provided by the native `codex` pin) and
  `npm:opencode-ai` (a broken-wrapper duplicate of the native `opencode` pin).
  Both shims already resolved to the native builds, so runtime behaviour is
  unchanged. copilot/gemini/qwen/zai were checked and are unaffected.
- **Extracted** the shared Claude native-installer helper and the AI
  provider→mise-package map into `lib/dot/ai-install.sh`, removing duplication
  across `dot ai` and `dot apply`.
- **Cross-distro robustness:** Debian/Ubuntu now symlink `~/.local/bin/{bat,fd}`
  to `batcat`/`fdfind`; a missing apt/dnf/pacman warns loudly instead of silently
  installing nothing; WSL gets a best-effort `wslu` install for `wslview`. fish
  and nushell now export `EDITOR`/`VISUAL`/`PAGER` to match the zsh/bash profile.
<!-- REUSE-IgnoreStart -->
- **Licensing:** added `SPDX-License-Identifier: MIT` headers (SPDX-first / REUSE
  form) and normalized the copyright line to `Sebastien Rousseau` across 831
  repo-only source files; dropped the contradictory `All rights reserved.`.
<!-- REUSE-IgnoreEnd -->
- **README** — fixed the OpenSSF Best Practices badge (was linking to the
  new-project form with a static label; now the live `cii/percentage/12840`
  endpoint linked to the real project).

## [0.2.504] - 2026-06-03

First-class **stock-macOS** support: the installer and the entire `dot` CLI
now run correctly under the system `/bin/bash` 3.2, and the mise↔chezmoi
ownership conflict is resolved structurally. Found by performing a clean
end-to-end install and exercising every command. Full suite: 4821/4821.

### Fixed

- **macOS bash 3.2 compatibility** across the CLI, which had assumed bash 4+:
  - iTerm2 profile `run_onchange` used `declare -A` and aborted `chezmoi apply`; rewritten with indexed arrays.
  - `dot ai` used `local -n` namerefs + `declare -A`; now passes arrays by value and reads probe results from the cached TSV via `awk`.
  - `dot security-score` and the `matrix` effect dropped `declare -A` (parallel arrays / `case`).
  - `dot fleet apply` replaced the bash-4.3 `wait -n` throttle with a portable PID-FIFO; `dot theme rebuild` now requires bash 4 and re-execs under a newer bash when available.
  - `dot perf` / `dot bundle` / `dot benchmark` / `dot doctor` / `dot sync` and the pre-commit hook: empty-array `"${arr[@]}"` under `set -u` aborted on bash 3.2; cleanup traps now use the `set +u` idiom.
  - `.bashrc` guards bash-4-only `shopt` options (`globstar`, `dirspell`, `autocd`).
- **Installer:** backup loop no longer recurses into live `~/.ssh/agent` sockets; seeds git identity from `git config --global` and prints a hint when none is set. The v0.2.503 migration no longer exits non-zero under `set -e`.
- **mise:** the chezmoi-managed base config moved to `conf.d/00-dotfiles.toml`; `~/.config/mise/config.toml` is now mise's `.chezmoiignore`'d writable global, so `mise use -g` no longer drifts the source. An absent `gh` token no longer breaks the whole config, and the x86_64-only hyperfine aqua package (unrunnable on Apple Silicon) is no longer managed by mise. `version-sync.sh` no longer hangs on a non-TTY stdin (rg now searches the tree, not stdin) and respects `EXCLUDE_FILES`.
- **`Brewfile.cli`:** add `zellij` and `sops` (checked by `dot doctor`, previously absent).
- **`dot version-locks`** is `.chezmoiroot`-aware again (had reported "config not found" since the v0.2.503 reorg).
- **Tests:** robust large-HEIC wallpaper dimension probe (`-ping`); `test_perf_percentiles` trusts mise in its isolated environment.

### Changed

- Homebrew/Scoop release installers now actually install (sha256 substitution, Scoop `extract_dir` + Windows entrypoint).

## [0.2.503] - 2026-05-30

Polish + cross-platform + Scorecard release **plus** the
incremental repo reorganisation per
`docs/operations/RFC_v0_2_503_reorganization.md`. The reorg ships
in phases across this PR; each phase is independently atomic and
verified by `dot lint` + the existing test matrix.

### Added

- **`STRUCTURE.md`** + **`scripts/README.md`** — repo-map docs so a new contributor orients in <30s. Explains the chezmoi naming contract that forces the current layout.
- **`MAINTAINERS.md`** + **`GOVERNANCE.md`** — formal single-maintainer declaration + decision/RFC process. Required by the OpenSSF Best Practices badge application; contextualises the Scorecard `Code-Review` 0/30 score.
- **`docs/operations/ROADMAP_V0_2_503.md`** — seven-workstream scope for this release.
- **`docs/operations/RFC_v0_2_503_reorganization.md`** — 267-line formal RFC for the v0.2.503 framework / user-config split. Covers target layout (Debian/aws-cli discipline), `.chezmoiroot` strategy, 7-step idempotent migration script, distribution surface table, ~5-week implementation plan.
- **`docs/security/VERIFY_RELEASE.md`** — end-user "how to verify a `dot` release" walkthrough. Three independent attestations (SBOM, Cosign keyless, SLSA L3); identity-bound `cosign verify-blob` recipe; `slsa-verifier` recipe; one-liner `verify-dot-release` shell function.
- **`install/{homebrew/dot.rb, scoop/dot.json, aur/PKGBUILD}`** + **`install/README.md`** — distribution-channel scaffolds for the v0.2.503 standalone-CLI tarball. Publication checklist per channel.
- **`scripts/qa/check-version-consistency.sh`** — catches drift between `.chezmoidata.toml` (source-of-truth) and the 8 human-visible version surfaces (CLI banner, man page, bento splash, README badge, etc.). `--quiet` mode for hooks; `--fix` for auto-correct. Wired into pre-push.
- **`tools/docs/generate-command-index.sh`** — regenerates `docs/manual/command-index.md` from `dot help all` (caught 9 missing entries, 58 → 67). `--check` mode for CI gating.
- **`scripts/qa/scorecard-snapshot.sh`** — refreshes the per-check table in `docs/security/SCORECARD.md` from `api.scorecard.dev` between BEGIN/END markers.
- **`.github/workflows/doc-drift.yml`** — gates PRs on the two new `--check` hooks (`command-index`, `version-consistency`).
- **`.github/ISSUE_TEMPLATE/scorecard.md`** — Scorecard regression issue scaffold matching the triage flow in `SCORECARD.md`.
- **`.github/PULL_REQUEST_TEMPLATE.md`** — Euxis signature block embedded so contributors don't trip `pr-signature.yml`.
- **`tools/ci/windows-smoke-test.ps1`** — native `chezmoi apply --dry-run` check (no bash required). Catches Go-template syntax errors on Windows.
- **README badges** — OpenSSF Best Practices ("in progress") + License (MIT) shields.

### Fixed

- **`LICENSE`** — normalised 1284-line MIT+GPL3+GPL2+Apache+QRCode conglomerate to clean 21-line MIT. GitHub's license detector now returns `MIT` (was `NOASSERTION`). Expected effect: Scorecard `License` 9 → 10.
- **`.github/workflows/scorecard.yml`** — wired `SCORECARD_TOKEN` PAT path (falls back to `github.token` when absent). Unlocks `Branch-Protection` + `Webhooks` checks from `-1` to 10 once the maintainer creates the PAT (one-time setup, ~5 min per `docs/security/SCORECARD.md`).
- **Version sweep** — `scripts/version-sync.sh 0.2.503` across 26 files, plus manual fixups for `bento.sh` banner and man-page header (not in version-sync's file list — now in `check-version-consistency.sh` spec to prevent recurrence).

### Documentation

- **`docs/security/SCORECARD.md`** — added baseline snapshot (7.6 / 10 at 2026-05-17), updated "Closed this cycle" log with v0.2.502 + PR #894 SLSA backfill, full PAT-creation walkthrough for unblocking the `-1` checks.

### Reorganisation (per RFC, incremental phases)

- **Phase 0 — RFC in-scope.** `RFC_v0_2_503_reorganization.md` repositioned from "deferred to v0.3.0" to "shipping in v0.2.503". CHANGELOG + ROADMAP + scaffold docs updated.
- **Phase 1 — `lib/` move.** `scripts/dot/lib/{utils,ui,platform,log,bento}.sh` → `lib/dot/{utils,ui,platform,log,bento}.sh`. Every `source` path in `scripts/dot/commands/*.sh` updated. Non-breaking for end users (lib is not chezmoi-deployed).
- **Phase 2 — `bin/` dispatcher.** `dot_local/bin/executable_dot{,-bootstrap,-theme-sync,-load-benchmark-pty}` → `bin/<name>`. Chezmoi-deployed wrappers at the old paths still exec the canonical for backward compatibility on existing installs.
- **Phase 3 — `share/` man + completions.** Man pages, zsh completions, and shell-init fragments moved out of `dot_local/share/` into top-level `share/`.
- **Phase 4 — `defaults/` + `.chezmoiroot`.** All 33 chezmoi-tracked source paths (every `dot_*`, `private_dot_*`, `run_onchange_*`, `.chezmoi*`) moved into `defaults/`; `.chezmoiroot=defaults` activated. Chezmoi natively re-bases its source-root; the included migration script (`install/migrate/migrate-v0_2-to-v0_2_503.sh`) handles the user-machine transition idempotently. Repo root is now strictly project metadata + framework distribution; all user-config payload lives under `defaults/`. New `resolve_chezmoi_source_dir()` in `lib/dot/utils.sh` separates chezmoi-content lookups from repo-root lookups.
- **Phase 5 — `tools/` split.** Repo-only ops (`scripts/{ci,release,maintenance,docs}` → `tools/{ci,release,maintenance,docs}`). 68 references swept across workflows, CHANGELOG, READMEs, PR template, PowerShell parity matrix.
- **Phase 6 — automatic seamless migration.** `install/migrate/migrate-v0_2-to-v0_2_503.sh` wired into `install.sh`, `chezmoi run_before` hook, and direct invocation. State-file guard at `$XDG_STATE_HOME/dotfiles/v0_2_503-migration/.complete` ensures real work runs exactly once per host. Snapshot kept for inspection.

### Big-ticket features (per "what else" iterations)

- **`dot env emit`** — v1 workstation-environment manifest emitter. JSON Schema 2020-12 at `docs/schema/dot-env-v1.json`; doc + downstream-consumer matrix at `docs/operations/MANIFEST.md`. Closes R3 §7.4 strategic-reversal item ahead of the 2026-09-17 / 2026-09-11 AGNTCon + EU CRA windows.
- **Native PowerShell module** — `scripts/dot/powershell/Dot.psm1` + `bin/dot.ps1` dispatcher. `dot version` / `dot help` / `dot agents check` now zero-bash on Windows. POWERSHELL_PARITY.md updated, smoke test extended.
- **OSS-Fuzz scaffold** — `oss-fuzz-integration/` ready-to-PR upstream bundle. Two native Go fuzzers (`FuzzValidateName`, `FuzzInitURLResolver`) verified at 2M+ execs each. CI workflow runs them per PR. `docs/security/FUZZING.md` covers onboarding + when-to-add-a-harness.

### Phase 1 hardening (test framework + CI quality gates)

- **`DOT_STRICT=1` test mode** — promotes silent `command not found` / `unbound variable` inside `cov_exercise_functions_file` to test failures. Default stays tolerant. Caught the `require_source_dir` regression that escaped pre-v0.2.503 review. Regression test in `tests/unit/misc/test_cov_strict_mode.sh`. Documented in `docs/operations/TESTING.md`.
- **Pre-commit drift gates** — `command-index-drift` + `version-consistency` hooks added to `.pre-commit-config.yaml`. Same checks already enforced by `doc-drift.yml` in CI; now also caught at commit time so contributors don't push, wait for CI, and then re-push.
- **FINAL SUMMARY per-file failure list** — `test_runner.sh` now lists which test files failed (not just the total count). With 4000+ assertions a single failure was previously a 3-grep search through the run log; now it's at the bottom of the summary.
- **`perf-baseline.yml` on push** — added `feat/**` push trigger so regressions catch at PR time, not the Monday cron. Cron remains source-of-truth for the recorded baseline; push runs are measure-only and emit `::warning::` on regression.
- **`bump-reusable-pins.yml`** — auto-PR caller workflows (`ci.yml`, `ci-enforced.yml`) when a `reusable-*.yml` merges to master. Closes the two-commit fix-and-bump-pin foot-gun that bit us on the shfmt globstar fix. SHA-pinned, signed via `ACTIONS_BOT_SIGNING_KEY`.

### Phase 2 release engineering (signing + packaging + distribution)

- **`release-package-dot.yml`** — on `release.created`, stages bin/lib/share/completions into a canonical `dot-VERSION/` tree and produces a deterministic `dot-VERSION.tar.gz` + `.zip` (sorted, TZ=UTC, owner=0, zip -X -D). Reproducible across runners. Uploaded as release assets.
- **`security-release.yml` manifest job** — on `release.published`, builds `ALL_SHA256SUMS` over every release asset and Cosign-keyless-signs it. One signed manifest now covers every artefact in a release; downstream verification is `cosign verify-blob ALL_SHA256SUMS` then `sha256sum -c ALL_SHA256SUMS`. SBOM + SLSA L3 provenance were already in place.
- **`release-attestation-check.yml`** — weekly watchdog that walks the latest release, asserts the full attestation bundle (SBOM + sig + cert + intoto + manifest + sig + cert) is present, opens / comments on a tracking issue if anything is missing. Catches silent upload failures the release-time workflow can't detect.
- **`release-distribute-{homebrew,scoop,aur}.yml`** — three sibling workflows that, on `release.published`, hash the new release artefacts and ship to each distribution channel. Homebrew + Scoop open PRs to `sebastienrousseau/{homebrew-tap,scoop-bucket}`. AUR pushes directly to `ssh://aur@aur.archlinux.org/dotfiles-git.git` via `AUR_SSH_KEY`. All idempotent, signed-commit, default-branch-detection, comment-on-existing-PR for re-runs. Three were drafted by Mistral Vibe via the new delegator (see below); 49% saved vs Claude.
- **`docs/operations/RELEASE_PIPELINE.md`** — end-to-end map of all five release workflows, their triggers, dependencies, and secrets. Single source of truth for the release flow.

### AI cost optimization

- **`/vibe` Claude Code skill** ported from [pcx-wave/vibe-skill](https://github.com/pcx-wave/vibe-skill) and shipped via chezmoi to `~/.claude/skills/vibe/`. Delegates coding tasks to a cheap model (Mistral Vibe / DeepSeek / Gemini Flash) while Claude only sees the final `git diff` + tool-call summary (~500-1500 tokens per delegation regardless of how many file reads happen internally). Slash commands: `/vibe`, `/vibeon`, `/vibeoff`, `/vibestatus`, `/vibe-model-pick`, `/vibe-model-clear`, `/vibe-report`.
- **`dot ai delegate "<prompt>"`** + **`dot ai cost [--since N]`** — CLI shims so the same delegator + cost reporter work from the terminal without Claude Code. Both expose the underlying `vibe-delegate` / `delegate-report` tools deployed by the skill.
- **Unified provider log** — every `dot ai <provider>` invocation now appends a JSONL entry to `~/.local/share/delegate-runs.jsonl`, so `dot ai cost` reports spend across Claude + Gemini + Aider + Vibe etc., not just Vibe. Token-level fields stay zero for providers that don't surface them; the report tolerates the gap.
- **`docs/architecture/AI_COST_OPTIMIZATION.md`** — pattern, prices, deployed pieces, state files, provider coverage matrix, future work (budget guard, prompt cache, model routing, rate-limit awareness).

## [0.2.502] - 2026-05-17

### Added

- **`dot agents`** — multi-harness AI agent context generator. `CLAUDE.md` is canonical; `dot agents render` mirrors it into `AGENTS.md` (the cross-harness standard read by Codex/Copilot/Cursor/Windsurf/Amp/Devin), `.cursor/rules/dotfiles.mdc`, and `.codex/config.toml`. `dot agents check` returns rc 0 when in sync (suitable for a pre-commit hook). Round-1 audit gap #1 closed.
- **`dot init <github-user|owner/repo|url>`** — analogue to `chezmoi init`. Bootstrap a foreign dotfiles repo through this framework's harness with `--dry-run`, `--no-apply`, `--force` flags; an interactive trust prompt warns before SSH/HTTPS clones; refuses plain HTTP. Owner/repo and bare-user shorthands validated against `[A-Za-z0-9._-]+` to block shell-metacharacter injection.
- **`dot fleet apply`** — SSH-based fleet reconciliation across hosts in `~/.config/dotfiles/fleet.toml`. Parallel fan-out (default 4-way) via background-job semaphore (no `xargs -d` so it works on macOS BSD xargs too). Hostnames validated against `[A-Za-z0-9._@:+/-]+` before fan-out. Flags: `--host`, `--cmd "<shell>"` (trust boundary — warning shown), `--dry-run`, `--jobs <n>`. Per-host stderr captured; collision-safe `mktemp -d -t dotfiles-fleet.XXXXXX` temp dir.
- **`dot registry`** — JSON-indexed module marketplace scaffold. Subcommands `list / search / info / install / url / set-url`. Default registry at `https://sebastienrousseau.github.io/dotfiles/registry.json` (published from `docs/registry.json` via GitHub Pages). 6h cache TTL; `set-url` validates HTTPS-only (or `file://` for testing) and writes atomically via `mktemp + mv`. Full module contract + contribution flow in [`docs/operations/REGISTRY.md`](docs/operations/REGISTRY.md).
- **Sub-100ms CLI cold-start gate** — `tools/ci/dot-cli-startup-bench.sh` measures median dispatcher startup under a clean `env -i`. New workflow `.github/workflows/dot-cli-bench.yml` runs on every PR touching `bin/dot` or `scripts/dot/**`. Current observation: median 47ms locally; CI budget 250ms.
- **`docs/operations/HARD_AUDIT_2026.md`** — consolidated audit (round 1 + round 2 addendum) of operational reliability, performance, documentation accuracy, cross-platform parity, security posture, competitor positioning, 2026 industry trends, and adoption playbook. Produced from twelve parallel research-agent runs.

### Fixed

- **`install.sh`** — removed the unverified `get.chezmoi.io` curl|sh fallback. The SHA256-verified installer is now the only path; if it fails, we refuse to bootstrap rather than silently degrading (H6).
- **`scripts/dot/lib/platform.sh`** — `dot_path_to_unix` / `dot_path_to_native` return rc 2 with a stderr error when called in WSL without `wslpath`, instead of silently echoing a Windows-format path (H9).
- **`bin/dot`** — user-provided custom commands now run in a subshell so a `exit` in the user script can't kill the whole CLI (H1).
- **`scripts/dot/commands/fleet.sh`** — `dot fleet namespace set` writes via `mktemp + mv` instead of the brittle GNU/BSD `sed -i` dance (H3).
- **`dot_config/zsh/dot_zshrc.tmpl`** — `_cached_eval` uses `mktemp` instead of `${cache}.tmp.$$`, eliminating the PID-collision race under shell recycling (H4).
- **`scripts/dot/commands/meta.sh`** — cache-clear uses `find ... -type f -delete` with a directory guard instead of `rm -rf "$cache_dir/zsh"/*-init.zsh`, which expanded the literal pattern when no files matched (H5).
- **`scripts/dot/commands/agent.sh`** — replaced three `set +e / "$@" / set -e` blocks with idiomatic `if !` so bash errexit suspension is implicit (M4).
- **`scripts/dot/commands/core.sh`** — `cmd_status` captures chezmoi stderr and inspects the exit code, so a chezmoi crash is now distinguishable from a clean tree (M1).
- **`scripts/dot/lib/ui.sh`** — `ui_run_cmd` guards the rc-file read with `[[ -s ]]` to avoid races between the subshell write and the parent read (M3).
- **`scripts/security/lock-configs.sh`** — pre-checks `sudo` availability and TTY attachment before attempting `chattr +i`, instead of failing per-file in automation (M5).
- **`tools/ci/install-chezmoi-verified.sh`** — unsupported-architecture error now names the supported set (x86_64/amd64, arm64/aarch64) and points at the upstream release page (M7).
- **`docs/manual/03-reference/01-dot-cli.md`** + **`docs/manual/command-index.md`** — removed six commands that were documented but never shipped (`dot verify`, `dot benchmark`, `dot prewarm`, `dot clean-cache`, `dot remove`, `dot update`). Added the new `agents`, `init`, `registry`, and `fleet apply` sections (C3).
- **Version drift** — bumped `v0.2.501` → `v0.2.502` in five doc surfaces (`docs/manual/00-introduction.md`, `docs/manual/_toc.yml`, `docs/index.md`, `docs/manual/03-reference/02-config-files.md` × 2) (C2).
- **`docs/manual/index.md`** — new landing page for `https://doc.dotfiles.io/manual/` (the Jekyll site was 404ing because `jekyll-readme-index` had no `README.md`/`index.md` to render in `docs/manual/`).

### Security

- **`scripts/dot/commands/agents.sh`** — render only writes when the resolved root contains `.chezmoidata.toml`, so a user running `dot agents render` from inside an unrelated git repo can't accidentally write agent configs there. Output files get explicit `chmod 0644`.
- **`scripts/dot/commands/init.sh`** — owner/repo and bare-user shorthands are now validated against `[A-Za-z0-9._-]+` before URL construction.
- **`scripts/dot/commands/fleet.sh`** — hostnames validated against `[A-Za-z0-9._@:+/-]+` before SSH fan-out; an attacker controlling `fleet.toml` can no longer inject shell metacharacters.
- **`scripts/dot/commands/registry.sh`** — `set-url` refuses non-HTTPS schemes (with a `file://` exemption for local testing) and writes config atomically.

### Documentation

- **`docs/operations/REGISTRY.md`** — module contract, JSON schema, and contribution flow for the new registry.
- **`docs/operations/COVERAGE.md`** — documents the achieved unit-test floor (~47%) plus the structural ceiling for xtrace-only instrumentation; closes #883.

### Round 3 (HARD_AUDIT_2026.md Part 7)

- **C1 closed — GPG disclosure key published.** Generated `security@sebastienrousseau.com` ed25519 + cv25519 keypair, fingerprint `55AFAD364FD9DB3819E61F0C8D688FAFA9144693`, expires 2029-05-15. Published to WKD at `sebastienrousseau.github.io/.well-known/openpgpkey/`. Repo carries the armored public key at `docs/security/security-pubkey.asc`.
- **`.github/workflows/verify-gpg-wkd.yml`** (N1) — imports both the in-repo `.asc` and the live WKD-fetched key, compares fingerprints, fails loud on mismatch. Runs on push/PR + weekly schedule (Mondays 09:00 UTC). Wires the expiry monitor as the final step.
- **`scripts/security/check-disclosure-key-expiry.sh`** (N2) — monitors the 2029-05-15 expiry; warns at 90 days remaining, fails CI at 30 days.
- **`dot fleet apply --verify-hosts`** (N4) — closes the TOFU window per-invocation. Aborts the apply unless every host in `fleet.toml` is already present in `~/.ssh/known_hosts`.
- **`install.sh` Charm GPG pin** (N5) — pins `CHARM_GPG_EXPECTED_FPR=C026D31B92F9BBE91D5DB75AB07AE17C9E0A6585`; aborts (removing the keyring file) on mismatch.
- **`scripts/lib/secrets_provider.sh` exit codes** (N6) — `dot_secrets_get` now returns `2` (no provider), `3` (provider returned empty / key not found), or the provider's own rc; stderr names provider + key for diagnosis.
- **R3 docs drifts** — purged 5 orphan dispatch routes + 1 orphan help-table entry in `bin/dot`; relabelled `dot agents` + `dot fleet apply` from "Full" to "Stub (bash-bridged)" on Windows-native in `docs/reference/POWERSHELL_PARITY.md`; corrected Microsoft Build 2026 date from "2026-05-19 in Seattle" to actual `2026-06-02 to 2026-06-03 in San Francisco (Fort Mason)` in `ROADMAP_2026.md`.
- **R3 mocked-SSH test catches 2 real bugs.** `tests/unit/fleet/test_fleet_apply_mocked_ssh.sh` (5 tests with PATH-shim overriding `ssh`) caught: (a) subshell counter loss via pipe — fixed with `done < <(printf '%s\n' "$entries")`; (b) RETURN trap referencing `local tmpdir` failed under `set -u` — fixed with `printf -v _cleanup 'rm -rf %q' "$tmpdir"`.
- **R3 strategic reversal.** Ship `dot env emit` BEFORE `--attest` (driven by AGNTCon Amsterdam 2026-09-17 deadline + EU CRA SBOM binding 2026-09-11). Full rationale in `HARD_AUDIT_2026.md` §7.4.

### Round 4 (HARD_AUDIT_2026.md Part 8)

- **Zero reliability findings** — second consecutive 0-finding round. 4 of 5 candidate perf claims were false positives (SSH-agent guard, completion-chain forks, FNM completion, carapace defer) caught by live verification.
- **Documentation completeness fixes:**
  - `README.md` — removed 4 stale references to ghost commands `dot verify` / `dot benchmark` / `dot prewarm` (none ship). Routed to `dot secrets verify`, `dot perf`, `dot health`.
  - `docs/manual/03-reference/05-feature-flags.md` — documented the 9 previously-undocumented flags (`alias_wrapper`, `zellij`, `fuzzel`, `mako`, `foot`, `kanshi`, `touch`, `t2`, `surface`) with purpose + platform applicability + requirements.
  - `dot_local/share/man/man1/dot.1` — header bumped `v0.2.500 → v0.2.502`, `April → May 2026`.
  - `dot_config/zsh/rc.d/30-options.zsh.tmpl` — completion-block comment no longer references the non-existent `dot prewarm`.
- **Strategic outputs** (deferred to follow-up PRs / R5):
  - OSPS Baseline v2026.02.19 Level-2 adoption path documented as the cross-walk for EU CRA Article 24, NIS2 Article 21, SSDF v1.2.
  - **R5 headline** identified: Shai-Hulud-class personal-device defence (credential-locality policy + honeytoken + shell-init integrity manifest + post-incident playbook in `SECURITY.md`).
  - **Strategic leapfrog** identified: `dot attest --format=trustmee-wasm` — Wasm-verifiable workstation attestation (composes SLSA-Graduated + arXiv:2602.13148 TrustMee + MCP-exposed workstation state). No competitor reaches this.
  - **Top-5 de-facto adoption gaps**: Homebrew tap, AUR `PKGBUILD`, Scoop manifest, Hyprland config, awesome-dotfiles listing.

### Performance + polish (post-R4)

- **`dot_config/zsh/dot_zshrc.tmpl`** — `_cached_eval_impl` writes use `>|` (force-clobber) instead of `>`, so the just-`mktemp`'d temp file is not rejected when the user has `setopt noclobber` set globally via `dot_config/shell/05-core-safety.sh:15`. Fixes the `_cached_eval_impl:64: file exists` warning surfaced on every interactive shell with a cache miss.
- **`dot_config/shell/00-core-paths.sh.tmpl`** — system paths added via `path_prepend` (which removes duplicates first) instead of `PATH="...:${PATH}"`, eliminating the duplicate-system-path bloat that accumulates when the parent shell already had those entries (macOS launchd default).
- **`dot_config/zsh/dot_zshrc.tmpl`** — re-apply `typeset -U path` after `_dotfiles_async_init` runs cached `export PATH=...` from mise/atuin/etc, since those bypass zsh's `-U` flag on the `path` array.
- **`scripts/diagnostics/doctor.sh`** — only flag tools that actually emit shell-init eval and are not already lazy-loaded; raise PATH-length thresholds (60 ok / 120 warn) to match a populated mise-managed dev machine; skip `nu` when `cached_eval.nu` is present.
- **`dot_config/git/hooks/executable_commit-msg`** — replaced a hardcoded user-home path with `${HOME}` so the hook is portable across hosts.
- **`dot_config/fish/conf.d/{direnv,mise-activate}.fish`** — empty shadow files that override Homebrew `vendor_conf.d` to prevent eager init. fish dedupes `conf.d/` by basename, user wins. Saves ~140ms on every fish shell start; both tools are loaded lazily via `_cached_eval` in `init.fish`.
- **`.devcontainer/Dockerfile`** — chezmoi install now goes through `tools/ci/install-chezmoi-verified.sh` (SHA256-verified) instead of the unverified `curl -fsSL https://get.chezmoi.io` fallback. Closes R4 §8.3 P3 / mirrors R1 H6 fix in `install.sh`.
- **`typos.toml`** — extended file exclusions (`**/*.asc`, `**/*.pgp`, `**/*.gpg`, `**/*.sig`) to skip armored cryptographic blobs; added `fpr` / `FPR` to the allow-list (GPG `--with-colons` fingerprint column label).

## [0.2.501] - 2026-05-14

### Added

- **Warp + iTerm2 theme support** — the two terminals the theme system did not yet cover are now first-class. `dot_warp/themes/dotfiles.yaml.tmpl` deploys a Warp theme; `run_onchange_22-iterm2-profile.sh.tmpl` writes an iTerm2 Dynamic Profile to `~/Library/Application Support/iTerm2/DynamicProfiles/dotfiles.json`. Both pick up the active theme's `.term` palette, so one `chezmoi apply` switches all six supported terminals (kitty, alacritty, wezterm, foot, warp, iterm2). The README's "Why this repo is different" surface lists this under wallpaper-driven themes.
- **Starship Transient Prompt (fish)** — `dot_config/fish/conf.d/init.fish.tmpl` calls `enable_transience` after the cached `starship init`, collapsing past prompts to the `[character]` glyph in scrollback. The zsh implementation is a forward-compatibility hook only — Starship 1.24.2 does not yet ship `enable_transience` for zsh (upstream tracker [starship/starship#3522](https://github.com/starship/starship/issues/3522)). Rationale and rejected alternatives recorded in [ADR-010](docs/adr/ADR-010-starship-transient-prompt.md).
- **`_cached_eval` enhancements (#847)** — `EVALCACHE_DISABLE=true` bypass for debugging, realpath sidecar pin to catch PATH-shadow swaps, file-path argument mtime check, init-failure handling (warns and returns rc instead of caching an empty output), and a new `_cached_eval_clear` helper. Applied to all three implementations (zsh, bash, fish). Adds shdoc docstrings.
- **JSON Schema for `.chezmoidata.toml`** — `config/chezmoidata.schema.json` (draft-07) plus `.taplo.toml` and a new `lint-chezmoidata` CI job. Catches typos in feature flags, profile names, `default_shell`, and `node_manager` at PR time.
- **OIDC trusted publishing for npm (#836)** — `publish-npm` workflow authenticates via OIDC instead of a long-lived `NPM_TOKEN`. Provenance is attached to every published tarball. The migration is breaking on the CI side: `NPM_TOKEN` is no longer used. **Manual followup needed before the first OIDC release**: configure Trusted Publishing on npmjs.com for `@sebastienrousseau/dotfiles` pointing at `sebastienrousseau/dotfiles` + `.github/workflows/npm-publish.yml`.
- **`lint-copyright` in `ci.yml` (#834)** — the fast CI pipeline now runs the reusable copyright-header lint. Previously only `ci-enforced.yml` ran it.
- **Test coverage roadmap, Slices 1–5d (#883)** — replaced the broken kcov pipeline with a pure bash xtrace runner that works on Linux and macOS. Eight iterations land the floor at **33% measured, 36.73% real (5,783 / 15,744 lines)**:
    - Slice 1: 2.72% baseline + xtrace runner (`PS4 + BASH_ENV`).
    - Slice 2: 12.01% — 59 shallow → deep conversions via new `tests/framework/coverage_helpers.sh` (sandbox + safe-mode entry-point exercise).
    - Slice 3: 18.90% — 47 auto-generated exercise tests + 119 deep conversions.
    - Slice 4: 19.16% — smart-output shims (`chezmoi`, `git`, `curl`) and subcommand probes.
    - Slice 5: 34.10% — `cov_exercise_functions_file` helper (source + call each function), sandbox `$HOME/.dotfiles` symlink unblocks scripts that guard on a managed checkout, `test_auto_dot_driver.sh` drives the top-level `dot` dispatcher through 70 read-only subcommands, aggregator filters lines after `set +o xtrace` (intentionally unmeasurable in `security-score.sh` / `scorecard.sh`) and structural-only keywords (`fi`, `done`, etc.).
    - Slice 5b: 33.73% honest — PS4 `set -u` guard (`${BASH_SOURCE:-}`) and SF: path canonicalization (collapses duplicate keys like `commands/../lib/log.sh`).
    - Slice 5c: 36.10% — `cov_exercise_functions_file` added to every existing auto-test.
    - Slice 5d: 36.73% — seven more auto-tests for scripts the existing-test scan had skipped.

    `MIN_COVERAGE_PCT` floor: 0 → 10 → 17 → 18 → 30 → **33** (3-point cushion absorbs cross-platform jitter).
- **GitHub Pages deploy of `docs/` to doc.dotfiles.io** — new `.github/workflows/pages.yml` builds the Jekyll site (cayman theme, kramdown, Liquid disabled for chezmoi-template snippets) and publishes on every push to master that touches `docs/**`. Replaces the old approach where `manual-publish.yml` deployed the multi-format manual to Pages.
- **PR consolidation — 8 Dependabot bumps (#839–#846)** — major bumps: `actions/deploy-pages` 4→5, `softprops/action-gh-release` 2→3, `actions/download-artifact` 4→8.0.1, `docker/setup-buildx-action` 3→4, `actions/upload-pages-artifact` 3→5, `actions/github-script` 8→9. Minor and SHA-only refreshes for `actions/cache`, `actions/setup-node`, `bridgecrewio/checkov-action`, `devcontainers/ci`, `docker/login-action`, the `github/codeql-action` family, and `trufflesecurity/trufflehog`. All actions remain pinned by full commit SHA.
- **Re-source guards** on the five shared library files where re-sourcing would corrupt state: `tests/framework/{assertions,mocks}.sh` and `scripts/dot/lib/{utils,ui,log}.sh`.
- **`tests/unit/ci/test_validate_chezmoidata.sh`** — 13 assertions covering the new schema-validator script. Restores the 100% module-coverage floor that the schema commit had broken.
- **`tests/unit/ci/test_check_*.sh`** — four new module-coverage tests for `check-insecure-tls`, `check-dangerous-chmod`, `check-regression-traceability`, and `run-coverage`. Keeps module coverage at 221/221.
- **`docs/operations/COVERAGE.md`** — documents the why-not-kcov decision (Ubuntu 24.04 bash 5.2 incompatibility) and the xtrace approach (`PS4 + BASH_ENV`).
- **`.chezmoiignore`** — new file at the repo root. Excludes 880 → 408 paths from chezmoi's managed surface: build artifacts (`coverage/`, `nightly-reports/`, `_build/`), repo metadata (`README.md`, `CHANGELOG.md`, `LICENSE`, `.github/`, `.git/`), documentation tree (`docs/`, intended for doc.dotfiles.io, not `$HOME`), and CI scaffolding (`scripts/`, `tests/`, `examples/`, `install/`, `nix/`, `config/`, `.well-known/`). Also gates `dot_warp/` to macOS via a template conditional. Before this file, any developer machine that had run the test suite locally would have ~600 MB of coverage trace data deployed under `~/coverage/` on the next `chezmoi apply`.
- **Goose and Codex CLI in `dot ai`** — both AI agents now appear in the status surface under "Agents (autonomous)". `goose` and `codex` are wired in `_ai_mise_pkg` (so `dot ai-setup` knows their install targets), in the bridge `case` (so `dot goose --pattern X "prompt"` and `dot codex --pattern X "prompt"` route correctly), and in the route table in `bin/dot`.
- **Spinner feedback on slow operations** — `dot ai` now shows `Probing N AI tools (cached for 300s)…` during the cold-cache refresh. Previously the command sat silent for 15–30s on the first run after the 5-min TTL expired.

### Changed

- **README rewrite for accuracy and readability** — three concrete inaccuracies fixed: PowerShell was incorrectly listed as Tier-3 (ADR-007 does not place it in the tier system), `dot bundle --manual` was a flag that does not exist (correct command is `dot manual --offline`), and the supported-terminal list missed Warp and iTerm2. Six coverage gaps filled (Starship Transient, JSON Schema, OIDC, `_cached_eval` enhancements, Bash as explicit Tier-1, and several previously-unmentioned `dot` subcommands). Command count corrected from "30+" to "over 80". Flesch baseline 28.3 → 42.9 raw / 47.7 prose-only.
- **Header badges unified to `for-the-badge` style** — OpenSSF Scorecard and Codespaces badges now use shields.io renderings at the same height as Build / Version / Downloads.
- **`manual-publish.yml`** — Pages-deploy steps removed. The workflow now only builds the multi-format manual and attaches it to releases.
- **Coverage runner is now Linux + macOS** — the kcov-only runner had a hard Darwin skip. The xtrace runner works on both, so the pre-commit hook can invoke it on developer machines regardless of platform.
- **`MIN_COVERAGE_PCT` in `.github/workflows/coverage.yml`** — raised from aspirational `50` (which never measured anything) to a real `10` floor based on the Slice 2 baseline. Ratchets up with each subsequent slice.
- **`dot ai` runs probes in parallel** — the 14-tool cold-cache refresh now runs via `xargs -P` (defaults to `$(nproc)` workers, override via `DOTFILES_AI_PROBE_JOBS`). Cold-cache wall-time on a fast laptop: 6.2s → 1.9s. Warm-cache (within the 5-min TTL): ~0.07s, unchanged.

### Fixed

- **`core.hooksPath` config gap** — the global `commit-msg` hook is now tracked under chezmoi and pointed at by the user's git config, so the AI-attribution trailer fires on every commit.
- **Liquid templating false-mangle of chezmoi snippets in docs** — 14 files containing `{{ … }}` Go-template syntax inside code blocks were being silently evaluated as Liquid by Jekyll. Bulk-wrapped with `{% raw %}` / `{% endraw %}`.
- **Multiple `A && B || C` antipatterns** — restructured to proper `if/then/else` blocks across `tests/fuzz/fuzz_install.sh`, `tests/snapshots/test_snapshots.sh`, three diagnostics tests, two security tests, and `tests/unit/security/test_pre_push_bypass.sh`.
- **macOS reliability gate** — the `cov_exercise_script` helper now probes for `timeout` then `gtimeout` (coreutils on macOS) before falling back to no-timeout. The previous version returned `rc=127` for every script on macOS-latest.
- **Windows chezmoi installer fallback** — `setup-chezmoi` composite action now uses the upstream installer's `-t v$version` flag on Windows (Git Bash). The previous positional-arg form made chezmoi try to run itself as a subcommand and exit non-zero.
- **Typos hook allowlist** — added 9 entries for alias names (`yout`, `hom`, `cod`, `dsk`, `dwn`, `mus`, `pic`, `wth`) and SLSA terminology (`intoto`, `writeable`) that the hook incorrectly flagged.
- **`tools/ci/check-insecure-tls.sh` and `compliance-guard.yml`** — both now exclude themselves and the `tests/` tree from the curl/wget/chmod pattern scans. The scanners were flagging their own legitimate pattern fixtures.
- **`dot health --fix` chezmoi-sync detection** — `chezmoi status` output has two columns: column 1 (last-applied vs. actual) and column 2 (actual vs. target). The health dashboard previously counted both columns, so a single uncommitted edit to a source file (column-1-only drift, normal during development) was reported as "1 file out of sync" even though `chezmoi apply` had nothing to fix. The dashboard now counts only column-2 drift (the apply-actionable kind) and surfaces source-only drift as an informational footnote.
- **`dot health --fix` post-apply verification** — `heal_chezmoi_drift` previously ran `chezmoi apply --force` via `_pkg_install`, which silenced stdout/stderr. When apply partially failed (e.g., on conflicting files), the next health-check pass showed the same drift count and the user had no signal that anything was wrong. The heal now captures the apply log, re-runs `chezmoi status` to verify the drift cleared, and reports either "✓ X file(s) synced" or "⚠ X applied, Y still drifted — run `chezmoi diff` to inspect". On hard failure, the last 5 lines of the apply log are surfaced inline.
- **`ui_spinner_stop` rc=1 on a TTY** — the function's last line was `[[ ! -t 1 ]] && printf "\n"`, which evaluates to rc=1 when stdout is a TTY. Under `set -euo pipefail`, that rc killed every caller, including `_ai_refresh_status_cache` — silently leaving the user with an empty cache file. Added explicit `return 0`.
- **macOS `xargs -I{} -n1` payload splitting** — `_ai_refresh_status_cache` originally passed `-n1` on top of `-I{}`, which on BSD-xargs triggers a quirk where the input line is word-split on whitespace. Entries like `"0|Agents (autonomous)|…"` arrived as `["0|Agents", "(autonomous)|…", …]`, garbling every probe. Removed the `-n1` (it's redundant with `-I{}`).
- **macOS `xargs` apostrophe-quote bug** — BSD-xargs reads `Block's coding agent` as an unterminated single quote, aborts parsing, and drops every record after the offending one. Switched the probe pipeline to null-delimited input (`printf '%s\0' …` + `xargs -0`). This was masking Goose's presence: it had been silently absent from `dot ai` even when installed.
- **AI dispatcher route gaps** — four bridge tools (`autohand`, `vibe`, `qwen`, `zai`) were accepted by the bridge `case` in `ai.sh` but missing from the route table in `bin/dot`. `dot autohand …` was hitting "Unknown ai command". Routes filled in.
- **`run_ai_with_context` missing handlers for Goose and Codex** — `dot codex "prompt"` and `dot goose "prompt"` would route correctly through the dispatcher and bridge case but then fall through to "Unsupported tool" because the per-tool execution case was missing. Added `codex)` and `goose)` arms.

### Security

- **OIDC trusted publishing for npm** — see Added above. Drops the long-lived `NPM_TOKEN` from CI.
- **SHA-pinned GitHub Actions everywhere** — confirmed across all workflows after the Dependabot consolidation.
- **`bash-dbgsym` not required** — the kcov-based coverage runner needed Ubuntu's debug symbols for bash, which created a supply-chain question (additional apt source). The xtrace replacement removes that requirement.

## [0.2.500] - 2026-04-16

### Added

- **Wallpaper-driven theme engine** — themes are no longer hand-crafted. `extract-theme.py` uses K-Means clustering in CIELAB color space to extract dominant colors from any wallpaper image and generate a full terminal palette (16 ANSI colors, accent, bg/fg, panel, border) with WCAG AAA contrast enforcement.
- **Automatic wallpaper discovery** — `rebuild-themes.sh` scans system wallpapers (macOS `/System/Library/Desktop Pictures/`, Linux `/usr/share/backgrounds/`) and custom wallpapers (`~/Pictures/Wallpapers/`). Custom overrides system. Themes are cached and only regenerated when wallpapers change.
- **`dot theme rebuild`** — new command to regenerate themes from discovered wallpapers. Supports `--force` (ignore cache) and `--list` (show wallpapers without rebuilding). Parallel processing (4 jobs).
- **System wallpaper fallback** — when no custom wallpaper exists, `wallpaper-sync.sh` maps theme names to platform-native wallpapers before falling back to "skip gracefully".
- **HEIC → PNG auto-conversion** on Linux via `magick`/`heif-convert`/`convert`.
- **macOS accent from wallpaper** — `macos_accent` field in generated themes maps wallpaper dominant hue to macOS accent color. `dot-theme-sync` reads it from themes.toml instead of a hardcoded case statement.
- **Build artifact redirection** — Cargo, Go, pip, uv, Zig caches → `/tmp/builds/`.

### Changed

- **themes.toml is now auto-generated** — run `dot theme rebuild` after adding wallpapers. Do not edit manually.
- **Theme family derived from themes.toml** — `get_theme_family()` in `switch.sh` reads the `family` field dynamically instead of hardcoded case patterns.
- **macOS appearance refresh** — kills cfprefsd/SystemUIServer/Dock/System Settings after accent changes.
- **Graceful wallpaper fallback** — theme switching works without custom wallpapers. Core changes (colors, accent, dark/light) always apply; wallpaper is optional.

### Removed

- **Static theme definitions** — all hand-crafted theme entries replaced by wallpaper-driven generation.

## [0.2.497] - 2026-03-22

### Added

- **Verified chezmoi installer** — `install.sh` prefers `tools/ci/install-chezmoi-verified.sh` with SHA256 checksum validation before falling back to `get.chezmoi.io`.
- **detect-secrets baseline** — `.secrets.baseline` for pre-commit secret scanning alongside gitleaks.
- **Lua plugin module headers** — `@module` docstrings for ui.lua, coding.lua, lsp.lua, editor.lua, dap.lua explaining plugin selection rationale.

### Changed

- **CI hardening** — Pinned `nix-installer` to SHA, removed `continue-on-error` from Home Manager build, replaced `mapfile` with portable `while read` loops.
- **Plugin version pins** — toggleterm pinned to `^2`, venv-selector uses `version = false` instead of `branch = "main"`.
- **DAP port configurable** — `DAP_DEV_SERVER_PORT` environment variable overrides default port 3000.
- **SSH template hardening** — Added `hasKey` guard for `.chezmoi.kernel` in SSH config template.
- **Test framework** — Restored `TESTS_PASSED`/`TESTS_FAILED` counter names for backward compatibility with 383 test files; fixed `mock_os` PATH restoration between test cases.
- **Documentation** — Fixed default shell reference (Zsh → Fish) in INSTALL.md, added CI badge and test runner to README, added function docstrings to `utils.sh`.

### Fixed

- **Shell compatibility** — Replaced zsh-only `unfunction` with POSIX `unset -f` in shell templates.
- **Quote nesting** — Fixed broken double-quote nesting in `run_onchange_after_fonts.sh.tmpl`.
- **Quoted expansion** — Added missing quotes around `$ZINIT_HOME` in zinit bootstrap.
- **JSON injection** — Escaped double quotes in `health.sh` JSON output fields.
- **Arithmetic portability** — Replaced `$(seq ...)` with `((i=N; i>=1; i--))` in `log-rotate.sh`.

## [0.2.496] - 2026-03-15

### Added

- **Startup budget tracking** — CI now captures per-component timing from `DOTFILES_DEBUG=1` and fails on regression.
- **Behavioral unit tests** — 10 critical functions now have runtime behavior tests (extract, genpass, encode64, path_prepend, platform detection, lazy loaders).
- **Property-based tests** — `property_testing.sh` framework wired up with roundtrip, idempotence, and length-invariant tests.
- **git-cliff configuration** — Automated CHANGELOG generation from conventional commits.
- **Nix CI gate** — Home Manager activation package built and validated in CI.

### Changed

- **Performance** — Lazy-loaded `thefuck` (~200ms saving) and cached `carapace` output via `_cached_eval` (~50ms saving).
- **Starship timeout** — Reduced `command_timeout` from 2000ms to 500ms for snappier prompts in large repos.
- **PATH consolidation** — All PATH mutations now originate from `00-core-paths.sh.tmpl`; removed scattered prepends from zshenv/zprofile stubs.
- **heal.sh modular split** — Broken into domain modules (heal-shell, heal-tools, heal-perms, heal-cache) for testability.
- **dot CLI modular split** — Subcommands dispatched to individual scripts in `scripts/dot/commands/` for maintainability.

### Fixed

- **Security** — Replaced `curl|sh` pipes in `heal.sh` (starship, atuin) with download-to-temp + shebang validation. Pinned all heal.sh GitHub release versions with SHA256 checksums.
- **Security** — `install.sh` now uses the secure `install/lib/chezmoi.sh` library instead of inline `curl|sh`.
- **Security** — `dot-bootstrap` Nix installer now downloads to temp file with validation before execution.
- **Security** — Extended `insecure-tls-check` pre-commit hook to cover `.tmpl` files.
- **Security** — Added `sudo` availability guard in `heal.sh` before package manager calls.
- **Documentation** — Fixed placeholder URLs in WSL2 troubleshooting guide.
- **Documentation** — Added ADR-007 and ADR-008 to ADR index.
- **Documentation** — Linked hero-shot.svg from README; updated hero-shot to show factual `dot doctor` output.
- **Reliability** — `bench.sh` now uses `mktemp` instead of hardcoded `/tmp/bench.json`.

## [0.2.495] - 2026-03-08

### Fixed

- **Installation failure (Issue #807)**: Resolved "unbound variable" errors in `install.sh` by correctly initializing color and path variables.
- **Shell Compatibility**: Fixed syntax errors when running `install.sh` with `sh` by ensuring the script runs with `bash` and updating documentation accordingly.
- **Broken Links**: Updated installation instructions in `README.md` and `docs/guides/INSTALL.md` to use the GitHub raw URL, bypassing issues with the `dotfiles.io` redirect.
- **Documentation Sync**: Synchronized versioning and installation commands across all documentation and source files.

### Changed

- **Repository Restructuring**: Reorganized non-deployed files for improved discoverability.
  - Docs categorized into `architecture/`, `guides/`, `reference/`, `security/`, `operations/` subdirectories.
  - Tests promoted to top-level `tests/` with domain-based unit test subdirectories.
  - Function templates grouped into subdirectories matching `groups.json` groups.
  - `install/helpers/` merged into `install/lib/`.
  - Renamed `.chezmoitemplates/gnome/` to `.chezmoitemplates/desktop/`.
  - Added `docs/NAMING_CONVENTIONS.md` standardization guide.
  - Added `dot_config/.module-manifest.json` for logical grouping of flat config directories.

## [0.2.493] - 2026-03-04

### Added

- Implementation of `_cached_eval` for Zsh, Bash, and Fish for ultra-fast startup.
- Full integration of `zoxide` and `atuin` in Nushell with caching.
- Explicit management of `sgpt`, `poetry`, `fisher`, `micro`, and `pueue` configs.
- Robust `target_os` detection for Arch/CachyOS in `install.sh`.

### Changed

- Refactored `install.sh` to use a modular `main()` function.
- Moved XDG exports in `dot_bashrc` above interactive checks.
- Optimized Zellij configuration with 2026-ready UX (rounded corners, compact layout).

### Fixed

- Resolved 100% of security alerts regarding `apt-get` recommendations.
- Achieved 100.00% module test coverage with new maintenance tests.
- Fixed Nix profile sourcing drift in `dot_zshenv`.
- Resolved CI failures across linting, formatting, and unit test suites.



### Added

- **2026 Frontier Stack** — Full support for Fish (Autoloading) and Nushell (Structured Data).
- **Deterministic Portability** — Nix Flakes integration for bit-for-bit identical environments.
- **Async Task Management** — Integrated Pueue daemon for non-blocking background operations.
- **Local AI RAG** — `dot-ai` semantic search over your dotfiles configuration.
- **Wasm Runtime** — Wasmtime support for ultra-fast, pre-compiled Rust/Zig tools.
- **One-Command Provisioner** — `dot-bootstrap` for instant environment setup on clean servers.
- **OS Theme Sync** — `dot theme sync` to match OS appearance (macOS/GNOME).
- **Yazi Synergy** — `yy` wrapper for "cd-on-exit" directory navigation.

### Changed

- **Fish Shell** — Transitioned from monolithic aliases to a dynamic function autoloading pipeline.
- **Starship** — Added async indicators for background tasks and Nix environments.
- **Diagnostics** — `dot doctor` and `dot heal` are now mise-aware and 2026-stack compatible.
- **Neovim** — Migrated IDE toolchain (LSPs/Linters) into the Nix Flake.

## [0.2.491] - 2026-02-27

### Added

- **Fast mode** — `DOTFILES_FAST=1` skips heavy startup work for the quickest first prompt.
- **Runtime toggles** — `DOTFILES_DEFER_ZINIT` and `DOTFILES_ENABLE_COLORS` controls.
- **Ultra-fast mode** — `DOTFILES_ULTRA_FAST=1` runs a minimal init path.
- **Minimal prompt** — `DOTFILES_ULTRA_FAST_PROMPT=1` keeps the ultra-fast prompt lightweight.
- **AI opt-in** — `DOTFILES_AI=1` enables AI helper scripts.

### Changed

- **Deferred tool init** — Atuin, Starship, Zoxide, and FZF now load after the first prompt.
- **Zinit bootstrap** — Deferred by default to reduce first-prompt latency.
- Updated all version references to v0.2.491.

### Documentation

- Added performance mode guidance and updated benchmark wording to reflect real-world variance.

## [0.2.478] - 2026-01-31

### Added

- **Lazy alias loading** — Tool-specific aliases (~137KB across 35+ categories) now load after the first prompt via a `precmd` hook, keeping shell startup fast while retaining full alias coverage.
- **GPG signature verification** in `install.sh` — Verifies chezmoi release checksums against the upstream GPG signature with graceful degradation when `gpg` is unavailable.
- **Unit tests for all refactored scripts** — 100 new tests across 7 test files covering alias split, lazy hooks, FNM fix, PATH entries, GPG verification, CI pinning, gitleaks config, heal.sh fixes, and `dot new` Python guard.

### Changed

- **Alias split architecture** — Separated monolithic alias template into eager (`90-ux-aliases.sh`, 14 core categories) and lazy (`91-ux-aliases-lazy.sh`, 35+ tool categories).
- **FNM triple initialization fixed** — Removed eager `eval "$(fnm env)"` from `.zshrc` and duplicate lazy-load block from `30-options.zsh`; single lazy-load via wrapper functions remains.
- **CI chezmoi version pinned** to v2.47.1 with correct `-t` tag flag (was `-v`, which is invalid for `get.chezmoi.io`).
- **`dot_zshenv` PATH entries** — Added idempotent `~/.local/bin` and `/opt/homebrew/bin` PATH guards so tools are available before `.zshrc` loads.
- **`dot new` Python guard** — Moved Python pre-flight check before filesystem operations to avoid creating empty directories on failure.
- Updated all version references to v0.2.478.

### Fixed

- **`heal.sh` SC2015** — Replaced `A && B || C` pattern with proper `if/then` to satisfy shellcheck.
- **`heal.sh` shfmt formatting** — Fixed case branch spacing and pipe operator alignment.
- **Gitleaks false positive** — Allowlisted chezmoi GPG public key fingerprint via inline annotation and commit SHA.

### Documentation

- Added shell startup flow (16 phases) to `ARCHITECTURE.md` with rc.d and shell/ load order tables.
- Added alias system documentation covering eager/lazy split, glob ordering, and manifest convention.
- Added startup flow diagram to `README.md`.

## [0.2.477] - 2026-01-28

### Added

- **Topgrade provisioning parity** across macOS, Linux, and WSL
  - Added `topgrade`, `mise`, `rustup`, `tmux`, `pipx`, `ruby`, `yazi` to Brewfile.cli
  - Added Linux binary installs for topgrade, mise, yazi with SHA256 verification
  - Added rustup via official installer with `--no-modify-path`
  - Added `cargo-install-update` for topgrade's cargo step
  - Added `gh` (GitHub CLI) to Linux package managers
  - Added `tmux`, `pipx`, `ruby` to Linux system packages
  - Created `run_onchange_12-tmux-plugins.sh.tmpl` for tpm provisioning
  - Added chezmoi-managed `topgrade.toml.tmpl` with platform-specific disable lists
  - Moved stylua and delta installs after rustup so cargo is available
  - Replaced yazi hint-only block with actual binary download

- **Security and GPG**
  - Added `gnupg` to Brewfile.cli and Linux package lists (#381)
  - Updated GPG agent cache TTL to 1 day (86400 seconds) (#392)

- **Node.js tooling**
  - Added `.npmrc` config with scoped registries support (#439)
  - Added `.yarnrc.yml` for Yarn Berry configuration (#440)
  - Added `.noderc` for Node REPL configuration (#271)
  - Added `eslint_d` global install for fast linting (#441, #267)
  - Added `prettier_d` global install for fast formatting (#442, #268)
  - Added `typescript` and `typescript-language-server` global installs

- **Bun**
  - Added `bunfig.toml` configuration (#447, #273)
  - Added Bun paths to core-paths

- **Kubernetes**
  - Added KUBECONFIG merge logic for `~/.kube/config.d/*` (#487, #313)
  - Added `hm` alias for `helm` (#489, #315)
  - Added K9s configuration with Catppuccin Mocha skin (#314)
  - Added `kube-linter` to Brewfile.cli (#319)
  - Added `kubesec` to Brewfile.cli (#318)

- **Neovim**
  - Added `ts_ls` (TypeScript) to mason-lspconfig ensure_installed (#269)
  - Added DAP configuration with `js-debug-adapter` support (#270)

- **macOS**
  - Added Finder List View as default view mode (#511)
  - Added Finder path bar, status bar, and folders-first sorting

- **Dot CLI**
  - Added `dot packages` command to list installed packages (#375)

- **Testing**
  - Added 14 security validation tests in `test_security_fixes.sh`
  - Added unit tests for TOCTOU prevention, input validation, and safe parsing

### Changed

- Updated all version references to v0.2.477
- **CI/CD consolidation**
  - Consolidated 5 workflow files into 3 (`ci.yml`, `codeql.yml`, `security-release.yml`)
  - Implemented 5-stage pipeline: LINT → SECURITY → TEST → QUALITY → BENCHMARK
  - Added consistent naming convention: `Category / Specifics`
  - Added concurrency groups for faster PR feedback
  - Merged Docker tests and benchmarks into main CI workflow

### Fixed

- **Security hardening (OWASP)**
  - `mount_read_only.sh`: Input validation and secure temp file with `mktemp`
  - `chezmoi-apply.sh`/`chezmoi-update.sh`: Safe flag parsing with `read -ra`
  - `tmux-sessionizer`: Session name sanitization to prevent injection
  - `install.sh`: Escaped sed metacharacters for safe pattern matching
  - `teleport.sh`: Added tar safety flags (`--no-absolute-names`)
  - `permission.aliases.sh`: Added warnings for overly permissive modes (666/777)
  - `genpass.sh`: Numeric input validation
  - `backup.sh`: Enhanced error handling for tar operations
  - `age-init.sh`: Safe JSON output with `json.dumps`

- **Cross-platform compatibility**
  - `99-custom.paths.sh`: Added macOS guards and path existence checks
  - `00-default.paths.sh`: Added darwin guard for Homebrew, Linuxbrew support
  - `view-source.sh`: Plain curl command for portability
  - `configuration.aliases.sh`: File existence checks before sourcing
  - `install_neovim.sh`: Linux-only guard, user-local fallback when no sudo
  - `upgrade_neovim_nightly.sh`: Platform guard, sudo fallback
  - `run_before_00-audit.sh`: Container-safe hostname detection
  - Removed hardcoded `/usr/bin` paths in `last.sh`, `hexdump.sh`, `httpdebug.sh`, `caffeine.sh`

## [0.2.476] - 2026-01-27

### Added

- **AI CLI Tools (NPM-based)**
  - Added `claude` (@anthropic-ai/claude-code) - Anthropic Claude CLI for AI-powered coding
  - Added `gemini` (@google/gemini-cli) - Google Gemini CLI for terminal AI assistance
  - Added `codex` (@openai/codex) - OpenAI Codex CLI for code generation and understanding
  - Added `opencode` (opencode-ai) - OpenCode AI assistant with TUI
  - Added `droid` (@factory/cli) - Factory AI Droid for intelligent code orchestration
  - All tools installed globally via npm/fnm
  - Auto-install fnm and Node.js LTS if not present

### Changed

- Updated all version references to v0.2.476

## [0.2.474] - 2026-01-25


### Added

- **Shell configuration**
  - Added `.profile` with POSIX-compatible login shell configuration
  - Added `.bashrc` fallback for non-Zsh environments
  - Added `.inputrc` with enhanced Readline configuration
  - Added `.vimrc` legacy support for environments without Neovim
  - Added `.Xresources` with X11 configuration and Catppuccin theme

- **Database CLI configuration**
  - Added `.psqlrc` with enhanced PostgreSQL CLI configuration
  - Added `.sqliterc` with SQLite CLI settings
  - Added `mycli` configuration for MySQL CLI
  - Added `redis-cli` configuration
  - Added `mongosh` configuration for MongoDB Shell

- **Kubernetes tooling**
  - Added `kubectx` and `kubens` aliases for context/namespace switching
  - Added `stern` aliases for multi-pod log tailing
  - Added `kube-linter` aliases for manifest linting
  - Added `kubesec` aliases for security scanning
  - Added `minikube` configuration and aliases
  - Enhanced Kubernetes aliases with comprehensive kubectl shortcuts

- **Nix integration**
  - Added `packages` output to Nix flake
  - Added `dot-utils` meta-package derivation
  - Added `tmux`, `eza`, `yq`, `age`, `gnupg` to package list
  - Added install hook script for `nix profile install`

- **Dot CLI**
  - Added `dot --version` to display version information
  - Added `dot add` to add files to chezmoi source
  - Added `dot status` to show configuration drift
  - Added `dot cd` to print source directory path
  - Enhanced `dot tools` with `install` subcommand for Nix shell

- **Docker tooling**
  - Added comprehensive Docker aliases (`dco`, `dprune`, `dlogsf`, `dexec`)
  - Added Docker Compose aliases (`dco` for `docker compose`)
  - Added Docker Buildx aliases for multi-platform builds
  - Added Lazydocker configuration (`config.yml`)
  - Added support for Dive and Hadolint

- **Tmux enhancements**
  - Added vim-style copy bindings (`v` for selection, `y` for yank)
  - Added tmux-sessionizer script for fuzzy session switching
  - Updated clipboard integration for macOS and Linux

- **CI/CD**
  - Added Luacheck CI for Lua linting
  - Added shfmt format checking for shell scripts
  - Added Gitleaks secrets scanner
  - Added link rot checker for documentation
  - Added idempotency double-run test
  - Expanded test matrix to include macOS-13, macOS-14, and multiple Ubuntu versions

- **Completions**
  - Added Bash completion for the `dot` CLI
  - Enhanced Zsh completion with command descriptions

- **Documentation**
  - Enhanced installation guide with Nix instructions
  - Enhanced troubleshooting guide with more common issues
  - Added comprehensive tools list with tables
  - Added aliases reference documentation
  - Added feature flags documentation
  - Enhanced architecture documentation with diagrams
  - Enhanced CODEOWNERS with detailed ownership rules
  - Enhanced contributing guide with PR guidelines

### Changed

- Updated all version references to v0.2.474
- Made shebangs portable (`#!/usr/bin/env bash`)
- Improved documentation with Apple-style clarity
- Updated Brewfile.cli with Kubernetes tools

### Fixed

- Fixed duplicate alias conflicts in Docker aliases


## [0.2.472] - 2026-01-24

- See the release notes and commit history for detailed changes.

[0.2.584]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.583...v0.2.584
[0.2.583]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.582...v0.2.583
[0.2.582]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.581...v0.2.582
[0.2.581]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.580...v0.2.581
[0.2.580]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.579...v0.2.580
[0.2.579]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.578...v0.2.579
[0.2.578]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.577...v0.2.578
[0.2.577]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.576...v0.2.577
[0.2.576]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.575...v0.2.576
[0.2.575]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.574...v0.2.575
[0.2.574]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.573...v0.2.574
[0.2.573]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.572...v0.2.573
[0.2.572]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.571...v0.2.572
[0.2.571]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.570...v0.2.571
[0.2.570]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.569...v0.2.570
[0.2.569]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.568...v0.2.569
[0.2.568]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.567...v0.2.568
[0.2.567]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.566...v0.2.567
[0.2.566]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.565...v0.2.566
[0.2.565]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.564...v0.2.565
[0.2.564]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.563...v0.2.564
[0.2.563]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.562...v0.2.563
[0.2.562]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.561...v0.2.562
[0.2.561]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.560...v0.2.561
[0.2.560]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.559...v0.2.560
[0.2.559]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.558...v0.2.559
[0.2.558]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.557...v0.2.558
[0.2.557]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.556...v0.2.557
[0.2.556]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.555...v0.2.556
[0.2.555]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.554...v0.2.555
[0.2.554]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.553...v0.2.554
[0.2.553]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.552...v0.2.553
[0.2.552]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.551...v0.2.552
[0.2.551]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.550...v0.2.551
[0.2.550]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.549...v0.2.550
[0.2.549]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.548...v0.2.549
[0.2.548]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.547...v0.2.548
[0.2.547]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.546...v0.2.547
[0.2.546]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.545...v0.2.546
[0.2.545]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.544...v0.2.545
[0.2.544]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.543...v0.2.544
[0.2.543]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.542...v0.2.543
[0.2.542]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.541...v0.2.542
[0.2.541]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.540...v0.2.541
[0.2.540]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.539...v0.2.540
[0.2.539]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.538...v0.2.539
[0.2.538]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.537...v0.2.538
[0.2.537]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.536...v0.2.537
[0.2.536]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.535...v0.2.536
[0.2.535]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.534...v0.2.535
[0.2.534]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.533...v0.2.534
[0.2.533]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.532...v0.2.533
[0.2.532]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.531...v0.2.532
[0.2.531]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.530...v0.2.531
[0.2.530]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.529...v0.2.530
[0.2.529]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.528...v0.2.529
[0.2.528]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.527...v0.2.528
[0.2.527]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.526...v0.2.527
[0.2.526]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.525...v0.2.526
[0.2.525]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.524...v0.2.525
[0.2.524]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.523...v0.2.524
[0.2.523]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.522...v0.2.523
[0.2.522]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.521...v0.2.522
[0.2.521]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.520...v0.2.521
[0.2.520]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.519...v0.2.520
[0.2.519]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.518...v0.2.519
[0.2.518]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.517...v0.2.518
[0.2.517]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.513...v0.2.517
[0.2.513]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.512...v0.2.513
[0.2.512]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.511...v0.2.512
[0.2.511]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.510...v0.2.511
[0.2.510]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.508...v0.2.510
[0.2.508]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.507...v0.2.508
[0.2.507]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.505...v0.2.507
[0.2.505]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.504...v0.2.505
[0.2.504]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.503...v0.2.504
[0.2.503]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.502...v0.2.503
[0.2.502]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.501...v0.2.502
[0.2.501]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.500...v0.2.501
[0.2.500]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.497...v0.2.500
[0.2.497]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.496...v0.2.497
[0.2.496]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.495...v0.2.496
[0.2.495]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.493...v0.2.495
[0.2.493]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.491...v0.2.493
[0.2.491]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.478...v0.2.491
[0.2.478]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.477...v0.2.478
[0.2.477]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.476...v0.2.477
[0.2.476]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.474...v0.2.476
[0.2.474]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.472...v0.2.474
[0.2.472]: https://github.com/sebastienrousseau/dotfiles/releases/tag/v0.2.472
