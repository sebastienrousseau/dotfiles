// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The person: keys, the mouse, and what is pasted.

use super::frame::{self, Click};
use super::menu::{Choice, Source};
use super::timeline::Action;
use super::{BACK, Command, EMPTY, Focus, LEAVE, Message, SHELL, Screen};
use crate::decide;
use crate::threads::Item;
use petitcarnets as tea;
use std::process::Command as Program;
use std::time::Duration;

/// How many rows the wheel turns.
const WHEEL: isize = 3;

/// Asks the terminal to say when the desktop turns light or dark (mode 2031).
pub(super) const FOLLOW: &str = "\x1b[?2031h";
/// The end of that: a program that did not ask would read it as keys.
pub const FOLLOW_NO_MORE: &str = "\x1b[?2031l";

/// Asks the terminal around the tmux for its background (OSC 11, passed
/// through). A tmux answers that question with what it heard at its start; the
/// terminal's new answer goes to the tmux, which then knows it too.
const ASK_AROUND: &str = "\x1bPtmux;\x1b\x1b]11;?\x1b\x1b\\\x1b\\";
/// How long that takes at most, before the tmux is asked again.
const AROUND: Duration = Duration::from_millis(300);

/// Lends the terminal to `program`, which gives it back with `then`.
pub(super) fn lend(program: Program, then: Message) -> tea::Cmd<Message> {
    let run = tea::exec(program, move |_| then);
    tea::sequence([tea::raw(FOLLOW_NO_MORE), run, tea::raw(FOLLOW)])
}

impl Screen {
    /// Asks which ground the terminal has now: not every terminal says when it
    /// turned light or dark.
    fn ask_ground(&mut self, is_echo: bool) -> tea::Cmd<Message> {
        if !is_echo {
            self.ground_asked = (self.world.now)();
        }
        let own = tea::request_background_color();
        if self.world.plain {
            return own;
        }
        // Once more a moment later: a tmux around may still have told the old
        // one, also where the person's own tmux is not ours.
        let mut asks = vec![own, tea::tick(AROUND, |_| Message::Ground)];
        if decide::asks_around(self.world.stays_in.is_some(), self.world.plain, is_echo) {
            asks.push(tea::raw(ASK_AROUND));
        }
        tea::batch(asks)
    }

    /// What the person or the terminal did.
    pub(super) fn person(&mut self, msg: tea::Msg<Message>) -> tea::Cmd<Message> {
        let by_hand = matches!(msg, tea::Msg::KeyPress(_) | tea::Msg::MouseClick(_));
        if by_hand && self.asked_long_ago() {
            return tea::batch([self.ask_ground(false), self.does(msg)]);
        }
        self.does(msg)
    }

    /// Whether the last question for the ground is not from just now.
    fn asked_long_ago(&self) -> bool {
        // Either way: the clock may have been set back.
        let since = (self.world.now)().abs_diff(self.ground_asked);
        decide::is_reached(since, decide::ASKED_LONG_AGO)
    }

    fn does(&mut self, msg: tea::Msg<Message>) -> tea::Cmd<Message> {
        match msg {
            tea::Msg::KeyPress(key) => {
                let is_letter = !key.text.is_empty();
                let cmd = self.key(key);
                if is_letter {
                    self.asked.quiet = 0;
                }
                return cmd;
            }
            tea::Msg::MouseClick(mouse) if mouse.button == tea::MouseButton::Left => {
                return self.click(mouse.x, mouse.y);
            }
            tea::Msg::MouseWheel(mouse) => {
                let up = mouse.button == tea::MouseButton::WheelUp;
                self.scroll(if up { WHEEL } else { -WHEEL });
            }
            tea::Msg::Paste(text) => {
                self.asked.quiet = 0;
                self.focus_composer();
                self.composer.insert_string(&text);
            }
            // The answer to the paste key; the box drops one nobody asked for.
            tea::Msg::Clipboard { content, selection } => {
                self.asked.quiet = 0;
                let copied = tea::Msg::Clipboard { content, selection };
                let _ = self.composer.update(&copied);
            }
            // The person is back, or the desktop has changed: a tmux or a
            // terminal may have another ground than at the start.
            msg @ (tea::Msg::Focus | tea::Msg::ColorScheme(_)) => {
                self.window(&msg);
                let is_echo = matches!(msg, tea::Msg::ColorScheme(_)) && !self.asked_long_ago();
                return self.ask_ground(is_echo);
            }
            other => self.window(&other),
        }
        tea::Cmd::none()
    }

    /// What the terminal says of itself.
    fn window(&mut self, msg: &tea::Msg<Message>) {
        match msg {
            tea::Msg::WindowSize(size) => {
                self.size = *size;
                self.redraw();
            }
            tea::Msg::BackgroundColor(ground) if !self.world.plain => {
                let light = u32::from(ground.r) * 299
                    + u32::from(ground.g) * 587
                    + u32::from(ground.b) * 114;
                let theme = super::Theme::new(light < 128_000, &self.world.palette);
                if theme != self.theme {
                    self.wear(&theme);
                    self.redraw();
                }
            }
            tea::Msg::Focus => {
                self.focused = true;
                self.live[self.at].unseen = false;
            }
            tea::Msg::Blur => self.focused = false,
            _ => {}
        }
    }

    fn key(&mut self, key: tea::Key) -> tea::Cmd<Message> {
        let name = key.keystroke();
        self.notice.clear();
        if name == "ctrl+c" {
            return self.cancel();
        }
        let sends_it = name == "enter" && self.again == SHELL;
        if !sends_it && !matches!(name.as_str(), "ctrl+d" | "ctrl+x" | "esc") {
            self.again = "";
        }
        if self.menu.is_some() {
            if let Some(cmd) = self.menu_key(&name, &key) {
                return cmd;
            }
        } else if let Some(command) = self.command_of(&name) {
            return self.run(command);
        }
        if self.page.is_some() {
            self.page_key(&name);
            return tea::Cmd::none();
        }
        if name == "ctrl+l" {
            self.redraw();
            return tea::clear_screen();
        }
        if self.general_key(&name) {
            return tea::Cmd::none();
        }
        match self.focus {
            Focus::Threads => self.threads_key(&name, &key),
            Focus::Composer => return self.composer_key(&name, key),
        }
        tea::Cmd::none()
    }

    /// The command of a key. Some are the box's own while something is
    /// written in it.
    fn command_of(&self, name: &str) -> Option<Command> {
        let empty = self.focus == Focus::Composer && self.composer.value().is_empty();
        let free = empty && self.page.is_none();
        match name {
            "?" if free => Some(Command::Help),
            "left" | "tab" if free => Some(Command::Threads),
            "?" | "left" | "tab" => None,
            // Of the thread chosen there.
            "ctrl+t" | "ctrl+r" if self.focus == Focus::Threads => None,
            // There it deletes a letter.
            "ctrl+d" if self.focus == Focus::Composer && !empty => None,
            _ => Command::of_key(name),
        }
    }

    /// Ctrl+C: closes what is open, empties the box, stops the agent, and
    /// then, at the second time, leaves.
    fn cancel(&mut self) -> tea::Cmd<Message> {
        if self.menu.take().is_some() || self.page.take().is_some() {
            return tea::Cmd::none();
        }
        if !self.composer.value().is_empty() {
            self.composer.set_value("");
            return tea::Cmd::none();
        }
        if self.again == LEAVE {
            return self.quit("Ctrl+C");
        }
        // An agent may not heed the stop: the second time leaves all the same.
        self.stop();
        self.again = LEAVE;
        "Ctrl+C again leaves.".clone_into(&mut self.notice);
        tea::Cmd::none()
    }

    /// Does what the entry of the open menu says.
    fn take_entry(&mut self) -> tea::Cmd<Message> {
        let choice = self.menu.as_ref().and_then(|menu| {
            // A model that is not on the list can be named.
            let typed = Some(menu.typed.clone()).filter(|t| !t.trim().is_empty());
            let named = match menu.title.as_ref() {
                "Model" => typed.map(Choice::Model),
                "Name" => typed.map(Choice::Name),
                _ => None,
            };
            menu.chosen().or(named)
        });
        let Some(choice) = choice else {
            self.menu = None;
            return tea::Cmd::none();
        };
        self.choose(choice)
    }

    /// The menu's key, or `None` when it is for the composer behind it.
    fn menu_key(&mut self, name: &str, key: &tea::Key) -> Option<tea::Cmd<Message>> {
        let menu = self.menu.as_mut()?;
        match name {
            "esc" => self.menu = None,
            "up" | "ctrl+p" => menu.move_by(-1),
            "down" | "ctrl+n" => menu.move_by(1),
            "tab" if menu.source == Source::Word('/') => {
                let found = menu.found();
                let label = found.get(menu.row).map(|e| e.label.clone());
                self.menu = None;
                self.insert(&label.unwrap_or_default());
            }
            "enter" | "tab" => return Some(self.take_entry()),
            _ if menu.source != Source::Own => return None,
            "backspace" => {
                let mut typed = menu.typed.clone();
                typed.pop();
                menu.narrow(&typed);
            }
            _ => {
                let typed = format!("{}{}", menu.typed, key.text);
                menu.narrow(&typed);
            }
        }
        Some(tea::Cmd::none())
    }

    /// Keys that mean the same wherever the person is. Whether it was one.
    fn general_key(&mut self, name: &str) -> bool {
        let rows = isize::try_from(self.size.height / 2).unwrap_or(1).max(1);
        match name {
            "pgup" => self.scroll(rows),
            "pgdown" => self.scroll(-rows),
            "shift+tab" => self.next_access(),
            "alt+up" => self.neighbour(-1),
            "alt+down" => self.neighbour(1),
            "ctrl+o" => self.fold_last(),
            "esc" => self.go_back(),
            _ => {
                if let Some(digit) = name.strip_prefix("alt+") {
                    return self.open_place(digit);
                }
                return self.answer_key(name);
            }
        }
        true
    }

    /// Leaves the list or goes back to it, stops the turn, or, at the second
    /// time, empties the box or goes back to an earlier point.
    fn go_back(&mut self) {
        if self.focus == Focus::Threads {
            self.focus_composer();
        } else if self.looking {
            self.back_to_the_list();
        } else if self.talk().is_busy() {
            self.stop();
        } else if self.again == EMPTY {
            self.again = "";
            self.composer.set_value("");
        } else if !self.composer.value().is_empty() {
            self.again = EMPTY;
            "Esc again empties the box.".clone_into(&mut self.notice);
        } else if self.again == BACK {
            self.again = "";
            self.menu = Some(self.rewind_menu());
        } else if self.offers(Command::Rewind) {
            self.again = BACK;
            "Esc again goes back to an earlier point.".clone_into(&mut self.notice);
        }
    }

    /// Opens the thread at this place of the list, from 1.
    fn open_place(&mut self, digit: &str) -> bool {
        let place = digit.parse::<usize>().ok().and_then(|n| n.checked_sub(1));
        let Some(place) = place else { return false };
        if let Some(head) = self.found().get(place).map(|h| (*h).clone()) {
            self.show(&head);
            self.focus_composer();
        }
        true
    }

    /// Answers the question, or shows all of it, when the letter is meant for
    /// it: a letter of a message must never be a yes.
    fn answer_key(&mut self, name: &str) -> bool {
        let mut letters = name.chars();
        let (Some(letter), None) = (letters.next(), letters.next()) else {
            return false;
        };
        if let Some(answer) = self.answer_of(letter) {
            self.say(answer);
        } else if letter == 'v' && self.is_deliberate() {
            self.open_question();
        } else {
            return false;
        }
        true
    }

    fn composer_key(&mut self, name: &str, key: tea::Key) -> tea::Cmd<Message> {
        let empty = self.composer.value().trim().is_empty();
        match name {
            "enter" if self.answers_from_the_box() => {}
            "enter" if !empty => {
                let text = self.composer.value();
                if let Some(cmd) = self.run_text(&text) {
                    return cmd;
                }
                if self.is_elsewhere(&text) || self.is_for_a_shell(&text) {
                    return tea::Cmd::none();
                }
                self.composer.set_value("");
                self.send(text.trim());
                if self.looking {
                    self.back_to_the_list();
                }
            }
            "enter" => {}
            "shift+enter" | "alt+enter" | "ctrl+j" => self.composer.insert_string("\n"),
            "up" | "ctrl+p" if empty => self.recall(),
            _ => {
                let cmd = self.composer.update(&tea::Msg::KeyPress(key));
                self.follow_word();
                return cmd.map(Message::Composer);
            }
        }
        tea::Cmd::none()
    }

    /// The last message again, to change and send once more.
    fn recall(&mut self) {
        let last = self.talk().items.iter().rev().find_map(|item| match item {
            Item::User(text) => Some(text),
            _ => None,
        });
        if let Some(text) = last.cloned() {
            self.composer.set_value(&text);
        }
    }

    pub(super) fn focus_composer(&mut self) {
        self.focus = Focus::Composer;
        self.search.clear();
        // Its cursor is the terminal's own: there is no blinking to start.
        let _ = self.composer.focus();
        self.redraw();
    }

    /// Moves the conversation; up is positive.
    fn scroll(&mut self, by: isize) {
        if self.page.is_some() {
            for _ in 0..by.unsigned_abs() {
                self.page_key(if by.is_positive() { "up" } else { "down" });
            }
            return;
        }
        self.up = decide::scrolled(self.up, by.unsigned_abs(), by.is_positive(), self.most_up());
    }

    /// Shows the thread above or below in the list.
    fn neighbour(&mut self, by: isize) {
        let id = &self.talk().head.id;
        let at = self.heads.iter().position(|h| h.id == *id);
        let next = at.map_or(0, |at| at.saturating_add_signed(by));
        if let Some(head) = self.heads.get(next).cloned() {
            self.show(&head);
        }
    }

    /// Opens or closes the last fold: the work of the last turn.
    fn fold_last(&mut self) {
        let folds = self
            .timeline
            .rows()
            .iter()
            .rev()
            .filter_map(|r| match r.action {
                Some(Action::Fold(at)) => Some(at),
                _ => None,
            });
        let user = |at: &usize| matches!(self.talk().items.get(*at), Some(Item::User(_)));
        let all: Vec<usize> = folds.collect();
        if let Some(at) = all.iter().find(|at| user(at)).or(all.first()) {
            self.fold(*at);
        }
    }

    fn fold(&mut self, at: usize) {
        if !self.open.remove(&at) {
            self.open.insert(at);
        }
        self.redraw();
    }

    /// Shows a thread of the list, to write in it.
    pub(super) fn open_thread(&mut self, id: &str) {
        if let Some(head) = self.heads.iter().find(|h| h.id == id).cloned() {
            self.show(&head);
        }
        self.focus_composer();
    }

    fn click(&mut self, x: u16, y: u16) -> tea::Cmd<Message> {
        self.notice.clear();
        let frame = frame::draw(self);
        let Some(click) = frame.click_at(usize::from(x), usize::from(y)) else {
            self.menu = None;
            return tea::Cmd::none();
        };
        match click {
            Click::Thread(id) => self.open_thread(&id),
            Click::Row(Action::Fold(at)) => self.fold(at),
            Click::Row(Action::Diff(at, file)) => self.open_diff(Some((at, file))),
            Click::Answer(answer) => {
                let shown = decide::milliseconds(self.asked.shown);
                if decide::may_click(answer as u8, shown) {
                    self.say(answer);
                }
            }
            Click::Question => self.open_question(),
            Click::Command(command) => return self.run(command),
            Click::Entry(row) => {
                self.menu.iter_mut().for_each(|menu| menu.row = row);
                let choice = self.menu.as_ref().and_then(super::menu::Menu::chosen);
                return choice.map_or_else(tea::Cmd::none, |choice| self.choose(choice));
            }
            Click::Composer => self.focus_composer(),
        }
        tea::Cmd::none()
    }
}
