// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The commands: what is typed after `/`, what it means, and its key. They
//! are Claude Code's, and do the same with every agent. `act.rs` does them.

/// One thing to be done.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Command {
    /// Begins a thread.
    Clear,
    /// Goes to the list of threads.
    Threads,
    /// Chooses the agent.
    Agent,
    /// Chooses the model.
    Model,
    /// Chooses what the agent may do unasked.
    Access,
    /// Asks for a plan.
    Plan,
    /// Stops the turn.
    Stop,
    /// Shows the last changes.
    Diff,
    /// Commits.
    Commit,
    /// Pushes.
    Push,
    /// Opens a pull request.
    PullRequest,
    /// Has the agent shorten what it remembers.
    Compact,
    /// Says how full the agent's memory is.
    Context,
    /// Asks beside the work, in a thread of its own.
    Aside,
    /// Goes on from here in a second thread.
    Branch,
    /// Says how to go on from a phone.
    Phone,
    /// Limits what the thread may use.
    Limit,
    /// Goes back to an earlier point.
    Rewind,
    /// Begins a thread in a worktree of its own.
    Worktree,
    /// Names the thread.
    Rename,
    /// Keeps the thread at the top, or no longer.
    Pin,
    /// Puts the thread away, or takes it back.
    Settle,
    /// Removes the thread.
    Delete,
    /// Copies the last answer.
    Copy,
    /// Writes the thread to a file.
    Export,
    /// Offers the earlier messages.
    History,
    /// Opens the message in the person's editor.
    Editor,
    /// Has the agent describe the project.
    Init,
    /// Has the last changes made simpler.
    Simplify,
    /// Has the agent review the changes.
    Review,
    /// Opens the project's instructions for the agent.
    Memory,
    /// Offers the skills.
    Skills,
    /// Lists the MCP servers.
    Mcp,
    /// Shows what the agents cost.
    Usage,
    /// Shows what each agent does.
    Status,
    /// Checks the agents.
    Doctor,
    /// Signs in to the agent.
    Login,
    /// Opens the agent's own screen.
    Native,
    /// Shows or hides the panel.
    Panel,
    /// Shows or hides the list.
    Sidebar,
    /// Says where to report a fault.
    Feedback,
    /// Shows the commands and keys.
    Help,
    /// Leaves.
    Exit,
}

/// What the person reads of a command.
pub(super) struct Row {
    pub command: Command,
    /// What is typed after `/`.
    pub name: &'static str,
    /// Other words for it.
    pub others: &'static [&'static str],
    pub says: &'static str,
    /// Its key, or "".
    pub key: &'static str,
}

pub(super) const fn row(
    command: Command,
    name: &'static str,
    others: &'static [&'static str],
    says: &'static str,
    key: &'static str,
) -> Row {
    Row {
        command,
        name,
        others,
        says,
        key,
    }
}

/// All, in the order of the menu.
pub(super) const TABLE: [Row; 43] = [
    row(
        Command::Clear,
        "clear",
        &["new", "reset"],
        "Start a new thread",
        "",
    ),
    row(
        Command::Threads,
        "resume",
        &["continue", "agents", "tasks", "background", "bg"],
        "Go to your agents and threads",
        "ctrl+b",
    ),
    row(
        Command::Agent,
        "ai",
        &["provider"],
        "Choose the AI: Claude Code, Codex, others",
        "",
    ),
    row(Command::Model, "model", &[], "Choose the model", "alt+p"),
    row(
        Command::Access,
        "permissions",
        &["allowed-tools"],
        "Choose what the agent may do unasked",
        "shift+tab",
    ),
    row(
        Command::Plan,
        "plan",
        &[],
        "Ask for a plan first, with nothing changed",
        "",
    ),
    row(Command::Stop, "stop", &[], "Stop the agent", "esc"),
    row(
        Command::Diff,
        "diff",
        &[],
        "Show what the last turn changed",
        "",
    ),
    row(Command::Commit, "commit", &[], "Commit the changes", ""),
    row(Command::Push, "push", &[], "Push the branch", ""),
    row(Command::PullRequest, "pr", &[], "Open a pull request", ""),
    row(
        Command::Compact,
        "compact",
        &[],
        "Shorten what the agent remembers",
        "",
    ),
    row(
        Command::Context,
        "context",
        &[],
        "How full the agent's memory is",
        "",
    ),
    row(
        Command::Aside,
        "btw",
        &[],
        "Ask something beside the work",
        "",
    ),
    row(
        Command::Phone,
        "phone",
        &["remote-control", "rc", "mobile"],
        "Go on from your phone",
        "",
    ),
    row(
        Command::Limit,
        "limit",
        &["budget"],
        "Stop the agent after so much money or time",
        "",
    ),
    row(
        Command::Rewind,
        "rewind",
        &["undo", "checkpoint"],
        "Go back to an earlier point, files too",
        "esc esc",
    ),
    row(
        Command::Branch,
        "branch",
        &["fork"],
        "Go on from here in a second thread",
        "",
    ),
    row(
        Command::Worktree,
        "worktree",
        &[],
        "Start a thread in a copy of the project",
        "",
    ),
    row(Command::Rename, "rename", &[], "Give the thread a name", ""),
    row(
        Command::Pin,
        "pin",
        &[],
        "Keep the thread on top, or no longer",
        "",
    ),
    row(
        Command::Settle,
        "archive",
        &["settle"],
        "Put the thread away, or take it back",
        "",
    ),
    row(Command::Delete, "delete", &["rm"], "Delete the thread", ""),
    row(Command::Copy, "copy", &[], "Copy the last answer", ""),
    row(
        Command::Export,
        "export",
        &[],
        "Write the thread to a file",
        "",
    ),
    row(
        Command::History,
        "history",
        &[],
        "Find an earlier message",
        "ctrl+r",
    ),
    row(
        Command::Editor,
        "editor",
        &[],
        "Write the message in your editor",
        "ctrl+g",
    ),
    row(
        Command::Init,
        "init",
        &[],
        "Describe the project for the agent",
        "",
    ),
    row(
        Command::Review,
        "review",
        &["code-review", "security-review"],
        "Have the agent review your changes",
        "",
    ),
    row(
        Command::Simplify,
        "simplify",
        &[],
        "Have the last changes made simpler",
        "",
    ),
    row(
        Command::Memory,
        "memory",
        &[],
        "Edit the agent's instructions",
        "",
    ),
    row(
        Command::Skills,
        "skills",
        &[],
        "Use one of your skills",
        "$",
    ),
    row(Command::Mcp, "mcp", &[], "The tool servers you have", ""),
    row(
        Command::Usage,
        "usage",
        &["cost", "stats"],
        "What your agents cost",
        "",
    ),
    row(Command::Status, "status", &[], "What each agent does", ""),
    row(
        Command::Doctor,
        "doctor",
        &["checkup"],
        "Check the agents and their sign-in",
        "",
    ),
    row(Command::Login, "login", &[], "Sign in to this AI", ""),
    row(
        Command::Native,
        "open",
        &["config", "settings", "hooks", "plugin", "logout"],
        "Open the agent's own screen",
        "",
    ),
    row(
        Command::Panel,
        "panel",
        &[],
        "Show or hide the project",
        "ctrl+t",
    ),
    row(
        Command::Sidebar,
        "sidebar",
        &[],
        "Show or hide the threads",
        "",
    ),
    row(
        Command::Feedback,
        "feedback",
        &["bug"],
        "Say what is wrong with dot ai",
        "",
    ),
    row(Command::Help, "help", &[], "All commands and keys", "?"),
    row(Command::Exit, "exit", &["quit"], "Leave", "ctrl+d"),
];

/// The keys that are no command's, for the help.
pub(super) const KEYS: [(&str, &str); 18] = [
    (
        "enter",
        "send; while the agent works: tell it, or wait in line",
    ),
    ("shift+enter", "a new line; also ctrl+j"),
    ("/  @  $", "commands, files, skills"),
    ("left, tab", "your agents and threads, from an empty box"),
    ("alt+1 to 9", "open that thread of the list"),
    ("alt+up, down", "the thread above, the one below"),
    ("y  a  n  v", "yes, for this session, no, read all of it"),
    ("esc", "stop the agent; twice: empty the box, or go back"),
    ("up", "the last message again"),
    ("ctrl+o", "the work of a turn, or its short form"),
    ("ctrl+l", "draw the screen anew"),
    ("pgup, pgdown", "scroll; the wheel does too"),
    ("tab", "in a menu: write the command, to add to it"),
    ("in the list:", ""),
    ("space", "look at it, answer or write, and come back"),
    ("ctrl+x", "stop it; twice: delete it"),
    ("ctrl+t ctrl+r", "keep it on top; rename it"),
    ("ctrl+c", "close, empty the box, stop, then leave"),
];

impl Command {
    pub(super) fn row(self) -> &'static Row {
        let found = TABLE.iter().find(|row| row.command == self);
        found.unwrap_or(&TABLE[0])
    }

    /// The command that `word` names, without its `/`.
    #[must_use]
    pub fn named(word: &str) -> Option<Self> {
        let is = |row: &&Row| row.name == word || row.others.contains(&word);
        TABLE.iter().find(is).map(|row| row.command)
    }

    /// The command of a message, and the words after it. Only a first word
    /// that is one makes a command: any other message is the agent's.
    pub(super) fn of_text(text: &str) -> Option<(Self, &str)> {
        let text = text.trim().strip_prefix('/')?;
        let (word, rest) = text.split_once(char::is_whitespace).unwrap_or((text, ""));
        Some((Self::named(word)?, rest.trim()))
    }

    /// The command of a key.
    pub(super) fn of_key(key: &str) -> Option<Self> {
        let is = |row: &&Row| row.key == key && (key.contains("ctrl+") || key.contains("alt+"));
        TABLE.iter().find(is).map(|row| row.command)
    }

    /// Whether words can follow it.
    pub(super) const fn takes_words(self) -> bool {
        self.needs_words()
            || matches!(
                self,
                Self::Agent
                    | Self::Model
                    | Self::Access
                    | Self::Limit
                    | Self::Compact
                    | Self::Export
                    | Self::Rename
                    | Self::Init
                    | Self::Simplify
                    | Self::Review
            )
    }

    /// Whether it means nothing without them.
    pub(super) const fn needs_words(self) -> bool {
        matches!(self, Self::Plan | Self::Aside)
    }
}
