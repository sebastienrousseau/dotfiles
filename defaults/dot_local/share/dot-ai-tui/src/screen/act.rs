// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the person can have done, from the menu, a key or a click.

use super::commands::Command;
use super::menu::Choice;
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

/// The key again deletes the thread.
pub(super) const DELETE: &str = "delete";

/// Opens the file `$2` in the editor `$1`, which may have options.
pub(super) const EDIT: &str = "exec $1 \"$2\"";

impl Screen {
    /// Whether a command can do anything now: what cannot is not offered.
    pub(super) fn offers(&self, command: Command) -> bool {
        let talk = self.talk();
        let kept = !talk.head.id.is_empty();
        let answered = || talk.items.iter().any(|i| matches!(i, Item::Agent(_)));
        match command {
            Command::Stop => talk.is_busy(),
            Command::Diff => self.last_changes().is_some(),
            Command::Access => !accesses(&talk.head.agent).is_empty(),
            Command::Worktree | Command::Commit | Command::Push | Command::PullRequest => {
                !talk.head.branch.is_empty()
            }
            Command::Pin | Command::Settle | Command::Rename => kept,
            Command::Delete => kept && !talk.is_busy(),
            Command::Copy => answered(),
            Command::Export | Command::Branch | Command::Compact | Command::Rewind => {
                !talk.items.is_empty()
            }
            Command::Skills => !self.world.skills.is_empty(),
            _ => true,
        }
    }

    pub(super) fn run(&mut self, command: Command) -> tea::Cmd<Message> {
        self.run_with(command, "")
    }

    /// Does what a message says that is a command. A command with words it
    /// has no use for is not done: they may have been meant for the agent.
    pub(super) fn run_text(&mut self, text: &str) -> Option<tea::Cmd<Message>> {
        let (command, words) = Command::of_text(text)?;
        if !words.is_empty() && !command.takes_words() {
            let name = command.row().name;
            self.notice = format!("/{name} takes no words, so nothing was done.");
            return Some(tea::Cmd::none());
        }
        self.composer.set_value("");
        Some(self.run_with(command, words))
    }

    /// Does `command`, with what was written after it.
    pub(super) fn run_with(&mut self, command: Command, words: &str) -> tea::Cmd<Message> {
        if !self.offers(command) {
            self.notice = format!("/{} has nothing to do here now.", command.row().name);
            return tea::Cmd::none();
        }
        if command.needs_words() && words.is_empty() {
            self.focus_composer();
            self.composer
                .set_value(&format!("/{} ", command.row().name));
            self.composer.move_to_end();
            return tea::Cmd::none();
        }
        match command {
            Command::Exit => return self.quit("Ctrl+D"),
            Command::Copy => return self.copy_answer(),
            Command::Editor => return self.edit_message(),
            Command::Commit
            | Command::Push
            | Command::PullRequest
            | Command::Native
            | Command::Login
            | Command::Memory => return self.hand_over(command),
            Command::Pin | Command::Settle | Command::Delete => self.file_away(command),
            Command::Agent | Command::Model | Command::Access => self.set(command, words),
            other => self.go(other, words),
        }
        tea::Cmd::none()
    }

    /// Chooses the agent, the model or the access: the one named, or from a
    /// menu.
    fn set(&mut self, command: Command, words: &str) {
        let (mut menu, choice) = match command {
            Command::Agent => {
                let is = |a: &&super::Agent| a.name == words;
                let named = self.world.agents.iter().find(is);
                let choice = named.map(|a| Choice::Agent(a.name.clone()));
                (self.agent_menu(), choice)
            }
            Command::Model => {
                let choice = (!words.is_empty()).then(|| Choice::Model(words.to_owned()));
                (self.model_menu(), choice)
            }
            _ => {
                let all = accesses(&self.talk().head.agent).iter();
                let named = all.copied().find(|a| a.word() == words);
                (self.access_menu(), named.map(Choice::Access))
            }
        };
        if let Some(choice) = choice {
            let _ = self.choose(choice);
        } else {
            menu.narrow(words);
            self.menu = Some(menu);
        }
    }

    /// Goes to another thread or place, or changes what is shown.
    fn go(&mut self, command: Command, words: &str) {
        match command {
            Command::Clear => self.show_new(None),
            Command::Worktree => self.make_worktree(),
            Command::Threads => self.focus_threads(),
            Command::Diff => self.open_diff(None),
            Command::Sidebar | Command::Panel => self.toggle(command),
            Command::Stop => self.stop(),
            Command::Limit => self.limit(words),
            Command::Phone => self.menu = Some(self.phone_menu()),
            Command::Rewind => self.menu = Some(self.rewind_menu()),
            Command::History => self.menu = Some(self.history_menu()),
            Command::Skills => {
                self.focus_composer();
                self.composer.set_value("$");
                self.composer.move_to_end();
                self.follow_word();
            }
            other => self.ask_for(other, words),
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

    pub(super) fn focus_threads(&mut self) {
        self.focus = Focus::Threads;
        self.looking = false;
        self.panes.sidebar = true;
        self.search.clear();
        self.row = 0;
        self.composer.blur();
        self.redraw();
    }

    pub(super) fn choose(&mut self, choice: Choice) -> tea::Cmd<Message> {
        self.menu = None;
        match choice {
            Choice::Command(command) => {
                // The word that found it.
                self.composer.set_value("");
                return self.run(command);
            }
            Choice::Insert(text) => self.insert(&text),
            Choice::Name(name) => self.rename(name),
            Choice::Phone(way) => self.go_to_the_phone(way),
            Choice::Limit(limit) => self.set_limit(limit),
            Choice::Rewind(at) => self.rewind_to(at),
            Choice::GoBack(at, what) => self.go_back_to(at, what),
            Choice::Write(text) => {
                self.focus_composer();
                self.composer.set_value(&text);
                self.composer.move_to_end();
            }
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

    pub(super) fn rename(&mut self, name: String) {
        self.live[self.at].talk.head.title = name;
        self.keep(self.at);
    }

    pub(super) fn may_change(&mut self) -> bool {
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
    pub(super) fn renew(&mut self) {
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
        let now = (self.world.now)();
        let live = &mut self.live[self.at];
        let steps = live.talk.answer(answer);
        live.clock(now);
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
        self.composer.set_value("");
        self.show_new(None);
        // Leaving it may have let go of it, and a new thread has no name.
        self.live.retain(|l| id.is_empty() || l.talk.head.id != id);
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

    /// Gives the terminal to git, gh, an editor or the agent, which may ask
    /// for a message, a key or a password.
    fn hand_over(&self, command: Command) -> tea::Cmd<Message> {
        tea::exec(self.program_of(command), |_| Message::Back)
    }

    /// The program of a command that needs the terminal.
    pub(super) fn program_of(&self, command: Command) -> Program {
        let head = &self.talk().head;
        let dot = self.world.program.as_str();
        // Where the agent looks for the project's instructions.
        let told_in = if head.agent == "claude" {
            "CLAUDE.md"
        } else {
            "AGENTS.md"
        };
        let words: &[&str] = match command {
            Command::Commit => &["sh", "-c", "git add --all && git commit"],
            Command::Push => &["git", "push", "--set-upstream", "origin", "HEAD"],
            Command::PullRequest => &["gh", "pr", "create"],
            Command::Login => &[dot, "ai", "login", &head.agent],
            Command::Memory => &["sh", "-c", EDIT, "sh", &self.world.editor, told_in],
            _ => &[dot, "ai", "start", &head.agent],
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
