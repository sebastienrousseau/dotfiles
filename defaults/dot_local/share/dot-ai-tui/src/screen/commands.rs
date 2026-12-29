// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the person can have done, from the menu, a key or a click.

use super::menu::{Choice, Source};
use super::theme::Theme;
use super::{Focus, Message, News, Page, Screen};
use crate::changes;
use crate::provider::{Access, Answer, Kind, accesses};
use crate::sanitise::marked;
use crate::threads::Item;
use petitcarnets as tea;
use petitcarnets::style::Style;
use std::path::PathBuf;
use std::process::Command as Program;

/// One thing to be done.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Command {
    /// Begins a thread.
    New,
    /// Begins a thread in a worktree of its own.
    Worktree,
    /// Goes to the list of threads.
    Threads,
    /// Chooses the agent.
    Agent,
    /// Chooses the model.
    Model,
    /// Chooses what the agent may do unasked.
    Access,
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
    /// Opens the agent's own screen.
    Native,
    /// Keeps the thread at the top, or no longer.
    Pin,
    /// Puts the thread away, or takes it back.
    Settle,
    /// Removes the thread.
    Delete,
    /// Shows or hides the list.
    Sidebar,
    /// Shows or hides the panel.
    Panel,
    /// Leaves.
    Quit,
}

/// What the menu calls each command, and its key; in the order they are
/// declared in.
const WORDS: [(&str, &str); 18] = [
    ("New thread", "ctrl+n"),
    ("New thread in a worktree", ""),
    ("Find a thread", "tab"),
    ("Agent", "ctrl+g"),
    ("Model", "ctrl+p"),
    ("Access", "shift+tab"),
    ("Stop", "esc"),
    ("Open diff", "ctrl+d"),
    ("Commit", ""),
    ("Push", ""),
    ("Open a pull request", ""),
    ("Open the agent's own screen", ""),
    ("Pin or unpin", ""),
    ("Settle or take back", ""),
    ("Delete this thread", ""),
    ("Show or hide the threads", "ctrl+b"),
    ("Show or hide the panel", "ctrl+t"),
    ("Quit", "ctrl+c"),
];

impl Command {
    /// All, in the order of the menu.
    pub const ALL: [Self; 18] = [
        Self::New,
        Self::Worktree,
        Self::Threads,
        Self::Agent,
        Self::Model,
        Self::Access,
        Self::Stop,
        Self::Diff,
        Self::Commit,
        Self::Push,
        Self::PullRequest,
        Self::Native,
        Self::Pin,
        Self::Settle,
        Self::Delete,
        Self::Sidebar,
        Self::Panel,
        Self::Quit,
    ];

    /// What the person reads, and the key.
    const fn words(self) -> (&'static str, &'static str) {
        WORDS[self as usize]
    }

    /// What the person reads.
    #[must_use]
    pub const fn label(self) -> &'static str {
        self.words().0
    }

    /// Its key, or "".
    #[must_use]
    pub const fn key(self) -> &'static str {
        self.words().1
    }

    /// The command of a key.
    pub(super) fn of_key(key: &str) -> Option<Self> {
        let direct = |c: &Self| c.key().starts_with("ctrl+") && *c != Self::Quit;
        Self::ALL
            .into_iter()
            .filter(direct)
            .find(|c| c.key() == key)
    }
}

impl Screen {
    /// Whether a command can do anything now: what cannot is not offered.
    pub(super) fn offers(&self, command: Command) -> bool {
        let talk = self.talk();
        let kept = !talk.head.id.is_empty();
        match command {
            Command::Stop => talk.is_busy(),
            Command::Diff => self.last_changes().is_some(),
            Command::Access => !accesses(&talk.head.agent).is_empty(),
            Command::Worktree | Command::Commit | Command::Push | Command::PullRequest => {
                !talk.head.branch.is_empty()
            }
            Command::Pin | Command::Settle => kept,
            Command::Delete => kept && !talk.is_busy(),
            _ => true,
        }
    }

    pub(super) fn run(&mut self, command: Command) -> tea::Cmd<Message> {
        if !self.offers(command) {
            return tea::Cmd::none();
        }
        match command {
            Command::Quit => return self.quit(),
            Command::Commit | Command::Push | Command::PullRequest | Command::Native => {
                return self.hand_over(command);
            }
            Command::Pin | Command::Settle | Command::Delete => self.file_away(command),
            Command::Agent => self.menu = Some(self.agent_menu()),
            Command::Model => self.menu = Some(self.model_menu()),
            Command::Access => self.menu = Some(self.access_menu()),
            other => self.go(other),
        }
        tea::Cmd::none()
    }

    /// Goes to another thread or place, or changes what is shown.
    fn go(&mut self, command: Command) {
        match command {
            Command::New => self.show_new(None),
            Command::Worktree => self.make_worktree(),
            Command::Threads => self.focus_threads(),
            Command::Diff => self.open_diff(None),
            Command::Sidebar | Command::Panel => self.toggle(command),
            _ => self.stop(),
        }
    }

    fn toggle(&mut self, command: Command) {
        let pane = if command == Command::Sidebar {
            &mut self.panes.sidebar
        } else {
            &mut self.panes.panel
        };
        *pane = !*pane;
        self.redraw();
    }

    fn focus_threads(&mut self) {
        self.focus = Focus::Threads;
        self.panes.sidebar = true;
        self.search.clear();
        self.row = 0;
        self.composer.blur();
        self.redraw();
    }

    /// Leaves, at the second time when an agent works.
    pub(super) fn quit(&mut self) -> tea::Cmd<Message> {
        let busy = self.live.iter().filter(|l| l.talk.is_busy()).count();
        if busy == 0 || self.quitting {
            return tea::quit();
        }
        self.quitting = true;
        let word = if busy == 1 {
            "agent works"
        } else {
            "agents work"
        };
        self.notice = format!("{busy} {word} still. Ctrl+C again stops and leaves.");
        tea::Cmd::none()
    }

    pub(super) fn choose(&mut self, choice: Choice) -> tea::Cmd<Message> {
        let from_word = self.menu.take().is_some_and(|m| m.source != Source::Own);
        match choice {
            Choice::Command(command) => {
                if from_word {
                    self.composer.set_value("");
                }
                return self.run(command);
            }
            Choice::Insert(text) => self.insert(&text),
            Choice::Agent(agent) => {
                if self.may_change() {
                    let steps = self.live[self.at].talk.change_agent(&agent);
                    self.take(self.at, steps);
                    self.keep(self.at);
                }
            }
            Choice::Model(model) => {
                if self.may_change() {
                    self.live[self.at].talk.head.model = model;
                    self.renew();
                }
            }
            Choice::Access(access) => self.set_access(access),
        }
        tea::Cmd::none()
    }

    fn may_change(&mut self) -> bool {
        let busy = self.talk().is_busy();
        if busy {
            "The agent works: stop it first, or wait.".clone_into(&mut self.notice);
        }
        !busy
    }

    pub(super) fn set_access(&mut self, access: Access) {
        if self.may_change() {
            self.live[self.at].talk.head.access = access;
            self.renew();
        }
    }

    /// The next access after the one in use.
    pub(super) fn next_access(&mut self) {
        let all = accesses(&self.talk().head.agent);
        let now = all
            .iter()
            .position(|a| *a == self.talk().head.access)
            .unwrap_or(0);
        if let Some(next) = all.get((now + 1) % all.len().max(1)) {
            self.set_access(*next);
        }
    }

    /// Ends the process, so that the next message starts one with what was
    /// chosen; the session goes on.
    fn renew(&mut self) {
        let steps = self.live[self.at].talk.close();
        self.take(self.at, steps);
        self.keep(self.at);
    }

    pub(super) fn answer(&mut self, answer: Answer) {
        let lasting = self.talk().questions.front().is_some_and(|q| q.lasting);
        if answer == Answer::Session && !lasting {
            return;
        }
        // The next question may look the same, and is another one.
        self.asked.question = None;
        let steps = self.live[self.at].talk.answer(answer);
        self.take(self.at, steps);
        self.keep(self.at);
    }

    /// Pins, settles or removes the thread shown.
    fn file_away(&mut self, command: Command) {
        let head = &mut self.live[self.at].talk.head;
        match command {
            Command::Pin => head.pinned = !head.pinned,
            Command::Settle => head.settled = !head.settled,
            _ => return self.delete(),
        }
        self.keep(self.at);
    }

    /// Removes the thread shown, and begins a new one.
    fn delete(&mut self) {
        let id = self.talk().head.id.clone();
        if let Err(error) = self.world.store.remove(&id) {
            self.notice = format!("The thread cannot be deleted: {error}");
            return;
        }
        self.heads.retain(|h| h.id != id);
        let gone = self.at;
        self.composer.set_value("");
        self.show_new(None);
        self.live.remove(gone);
        self.at = self.live.len() - 1;
    }

    fn last_changes(&self) -> Option<usize> {
        self.talk()
            .items
            .iter()
            .rposition(|i| matches!(i, Item::Changes(..)))
    }

    /// Shows the changes at an item (the last ones without one), or those of
    /// one file.
    pub(super) fn open_diff(&mut self, which: Option<(usize, usize)>) {
        let last = || self.last_changes().map(|at| (at, None));
        let which = which.map(|(at, file)| (at, Some(file))).or_else(last);
        let item = which.and_then(|(at, file)| Some((self.talk().items.get(at)?, file)));
        let Some((Item::Changes(before, after, files), file)) = item else {
            return;
        };
        let path = file
            .filter(|f| *f > 0 || files.len() == 1)
            .and_then(|f| files.get(f));
        let path = path.map(|f| f.path.clone()).unwrap_or_default();
        let (before, after) = (before.clone(), after.clone());
        let folder = PathBuf::from(&self.talk().head.folder);
        let title = if path.is_empty() {
            "Changes".to_owned()
        } else {
            path.clone()
        };
        self.apart(move || News::Page(title, changes::patch(&folder, &before, &after, &path)));
    }

    /// Shows the whole of the question.
    pub(super) fn open_question(&mut self) {
        if let Some(question) = self.talk().questions.front() {
            let verb = if question.kind == Kind::Run {
                "Run"
            } else {
                "Allow"
            };
            let title = format!("{verb}: {}", marked(&question.title));
            let text = marked(&question.text());
            self.show_page(&title, &text);
            self.asked.opened = true;
        }
    }

    pub(super) fn show_page(&mut self, title: &str, text: &str) {
        let theme = &self.theme;
        let text = super::rich::shown(text);
        let mut lines: Vec<String> = text
            .lines()
            .map(|l| line_style(l, theme).paint(l))
            .collect();
        if lines.is_empty() {
            // Git may have cleared away trees that nothing holds.
            lines.push(
                theme
                    .muted
                    .paint("These changes are no longer in the repository."),
            );
        }
        let title = super::rich::shown_in_line(title);
        self.page = Some(Page {
            title,
            lines,
            from: 0,
        });
    }

    /// Gives the terminal to git, gh or the agent, which may ask for a
    /// message, a key or a password.
    fn hand_over(&self, command: Command) -> tea::Cmd<Message> {
        tea::exec(self.program_of(command), |_| Message::Back)
    }

    /// The program of a command that needs the terminal.
    pub(super) fn program_of(&self, command: Command) -> Program {
        let head = &self.talk().head;
        let own = [self.world.program.as_str(), "ai", "start", &head.agent];
        let words: &[&str] = match command {
            Command::Commit => &["sh", "-c", "git add --all && git commit"],
            Command::Push => &["git", "push", "--set-upstream", "origin", "HEAD"],
            Command::PullRequest => &["gh", "pr", "create"],
            _ => &own,
        };
        // What it says stays to be read before the screen covers it.
        let wait = "\"$@\"; printf '\\nPress Enter to go back. '; read -r _";
        let mut program = Program::new("sh");
        program.args(["-c", wait, "sh"]).args(words);
        program.current_dir(&head.folder);
        program
    }

    fn make_worktree(&mut self) {
        let folder = PathBuf::from(&self.talk().head.folder);
        let name = format!("{:x}", (self.world.now)());
        "Making a worktree…".clone_into(&mut self.notice);
        self.apart(move || News::Worktree(changes::add_worktree(&folder, &name)));
    }

    pub(super) fn worktree_made(&mut self, made: Result<PathBuf, String>) {
        match made {
            Ok(folder) => {
                self.notice.clear();
                self.show_new(Some(folder));
            }
            Err(why) => self.notice = format!("No worktree: {why}"),
        }
    }
}

/// How a line of a page is shown, which may be a patch.
fn line_style(line: &str, theme: &Theme) -> Style {
    if line.starts_with("+++") || line.starts_with("---") {
        return theme.muted;
    }
    if line.starts_with("diff ") {
        return theme.strong;
    }
    match line.as_bytes().first() {
        Some(b'+') => theme.good,
        Some(b'-') => theme.bad,
        Some(b'@') => theme.accent,
        _ => theme.text,
    }
}
