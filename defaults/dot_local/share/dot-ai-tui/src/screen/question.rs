// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Whether a letter answers the agent's question. What decides is in
//! `decide.rs`; here is what it is told.

use super::layout::Layout;
use super::{Focus, Screen, frame};
use crate::decide;
use crate::provider::{Answer, Question};

/// What tells a yes from a letter that was meant for something else.
#[derive(Default)]
pub(super) struct Asked {
    /// The question the thread shown waits on, with the thread's name.
    pub question: Option<(String, Question)>,
    /// The ticks since it came into sight.
    pub shown: u32,
    /// Whether all of it was opened.
    pub opened: bool,
    /// The ticks since a letter was typed.
    pub quiet: u32,
}

impl Screen {
    /// A question that is new here has not been in sight yet, nor has one in a
    /// window that the person has left.
    pub(super) fn notice_question(&mut self) {
        let talk = &self.live[self.at].talk;
        let front = talk.questions.front();
        let now = front.map(|q| (talk.head.id.clone(), q.clone()));
        let is_new = self.asked.question != now;
        self.asked.opened &= !is_new;
        if is_new || !self.focused {
            self.asked.shown = 0;
        }
        self.asked.question = now;
    }

    /// Whether the person sees the question of the thread shown.
    pub(super) fn sees_the_question(&self) -> bool {
        let is_covered = self.menu.is_some() || self.page.is_some();
        let is_drawn = !is_covered && frame::has_room(self) && self.shows_the_conversation();
        !self.talk().questions.is_empty() && is_drawn && self.focused
    }

    /// Whether a letter typed now would be the first of a message.
    fn box_is_ready(&self) -> bool {
        self.focus == Focus::Composer && self.composer.value().is_empty()
    }

    /// What the letter `key` says to the question, if it is meant for it.
    pub(super) fn answer_of(&self, key: char) -> Option<Answer> {
        let question = self.talk().questions.front()?;
        Answer::from_number(decide::answer(
            key.into(),
            question.lasting,
            self.sees_the_question(),
            self.box_is_ready(),
            decide::milliseconds(self.asked.shown),
            decide::milliseconds(self.asked.quiet),
        ))
    }

    /// The answer that stands alone in the box: its letter came too soon to
    /// count, and Enter after it says that it was meant.
    pub(super) fn answer_in_the_box(&self) -> Option<Answer> {
        let written = self.composer.value();
        let mut letters = written.trim().chars();
        let (Some(key), None) = (letters.next(), letters.next()) else {
            return None;
        };
        let question = self.talk().questions.front()?;
        Answer::from_number(decide::answer(
            key.into(),
            question.lasting,
            self.sees_the_question(),
            self.focus == Focus::Composer,
            u32::MAX,
            u32::MAX,
        ))
    }

    /// Enter with an answer in the box gives it, as soon as the question could
    /// be read; false when there is none.
    pub(super) fn answers_from_the_box(&mut self) -> bool {
        let Some(answer) = self.answer_in_the_box() else {
            return false;
        };
        if decide::may_click(answer as u8, decide::milliseconds(self.asked.shown)) {
            self.composer.set_value("");
            self.say(answer);
        }
        true
    }

    /// Whether a letter typed now is meant for the question.
    pub(super) fn is_deliberate(&self) -> bool {
        decide::is_deliberate(
            self.sees_the_question(),
            self.box_is_ready(),
            decide::milliseconds(self.asked.shown),
            decide::milliseconds(self.asked.quiet),
        )
    }

    /// Whether all of the question was before the person's eyes.
    fn has_read_it(&self) -> bool {
        let layout = Layout::columns(self);
        let (lines, room) = self.question_lines(layout.text, self.rows_above_the_box(layout));
        decide::is_read(self.asked.opened, lines.len(), room)
    }

    /// The person's answer; a yes to what was not all in sight shows it first.
    pub(super) fn say(&mut self, answer: Answer) {
        if decide::opens_first(answer as u8, self.has_read_it()) {
            self.open_question();
        } else {
            self.answer(answer);
            if self.looking && self.talk().questions.is_empty() {
                self.back_to_the_list();
            }
        }
    }

    fn shows_the_conversation(&self) -> bool {
        Layout::columns(self).main > 0
    }
}
