// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What is decided, apart from all that is drawn, read and sent: what an
//! agent may do unasked, and what counts as the person's yes.
//!
//! Each function takes numbers, flags and plain enums and gives one back, so
//! that a test can try every input there is, and a proof can cover them.

use crate::provider::{Access, Answer, Kind};

/// Whether a call passes without a question, where dot answers for the
/// person. `leaves` is whether it names a file that is not the project's.
#[must_use]
pub const fn passes_unasked(access: Access, kind: Kind, leaves: bool) -> bool {
    match access {
        Access::Full => true,
        Access::Edits => !leaves && matches!(kind, Kind::Edit | Kind::Read),
        Access::Supervised | Access::Auto => false,
    }
}

/// The access of a thread that is read from disk. Full access is chosen each
/// time: a file must not be able to give it.
#[must_use]
pub const fn access_from_disk(kept: Access) -> Access {
    match kept {
        Access::Full => Access::Supervised,
        other => other,
    }
}

/// What an agent offers for its question, and what it is told: one of these.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Verdict {
    /// Allowed this time.
    AllowOnce,
    /// Allowed from now on.
    AllowAlways,
    /// Refused this time.
    RejectOnce,
    /// Refused from now on.
    RejectAlways,
    /// None of its choices, which allows nothing.
    Cancel,
}

/// The choice that says what the person said, and never more than that: "this
/// time" is not "from now on". `once` and `always` are whether the agent
/// offers that choice, to allow or to refuse as the answer does.
#[must_use]
pub const fn verdict(answer: Answer, once: bool, always: bool) -> Verdict {
    match (answer, once, always) {
        (Answer::Session, _, true) => Verdict::AllowAlways,
        (Answer::Once | Answer::Session, true, _) => Verdict::AllowOnce,
        (Answer::Decline, true, _) => Verdict::RejectOnce,
        (Answer::Decline, false, true) => Verdict::RejectAlways,
        _ => Verdict::Cancel,
    }
}

/// How often the screen's clock ticks, in milliseconds. Between `n` ticks lie
/// at least `n - 1` times as many.
pub const TICK: u32 = 100;

/// How long a question has to be in sight before a letter allows it, in
/// milliseconds: a key that comes sooner was meant for something else, the
/// question before or a message about to be written.
pub const SEEN: u32 = 700;

/// How long no other letter may have come before one that allows, in
/// milliseconds: a letter among others is part of a word.
pub const QUIET: u32 = 300;

/// What a letter meets on the screen.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Moment {
    /// A question is drawn, in the thread shown, in a window with the focus.
    pub in_sight: bool,
    /// The box has the keys, and nothing is written in it.
    pub box_is_ready: bool,
    /// The agent offers to allow it for the session.
    pub lasting: bool,
    /// The ticks since the question came into sight.
    pub shown: u32,
    /// The ticks since another letter was typed.
    pub quiet: u32,
}

/// Whether `ticks` ticks are more than `least` milliseconds.
const fn is_past(ticks: u32, least: u32) -> bool {
    ticks > least / TICK
}

/// Whether a letter is for the question at all, and not part of a message.
#[must_use]
pub const fn is_for_the_question(now: Moment) -> bool {
    now.in_sight && now.box_is_ready
}

/// Whether the question was there to be read, and the letter stands alone.
#[must_use]
pub const fn is_deliberate(now: Moment) -> bool {
    is_for_the_question(now) && is_past(now.shown, SEEN) && is_past(now.quiet, QUIET)
}

/// The answer the letter `key` gives at this moment, or `None` when it is text
/// for the box. A no may come at once: it allows nothing.
#[must_use]
pub const fn answer_of(key: char, now: Moment) -> Option<Answer> {
    match key {
        'n' if is_for_the_question(now) => Some(Answer::Decline),
        'y' if is_deliberate(now) => Some(Answer::Once),
        'a' if is_deliberate(now) && now.lasting => Some(Answer::Session),
        _ => None,
    }
}

/// Where a thread stands in the list: the pinned ones first, the settled ones
/// last among their own.
#[must_use]
pub const fn rank(pinned: bool, settled: bool) -> u8 {
    match (pinned, settled) {
        (true, false) => 0,
        (true, true) => 1,
        (false, false) => 2,
        (false, true) => 3,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const KINDS: [Kind; 5] = [Kind::Read, Kind::Edit, Kind::Run, Kind::Fetch, Kind::Other];

    #[test]
    fn nothing_passes_unasked_but_edits_in_the_project_and_full_access() {
        for (kind, leaves) in KINDS.into_iter().flat_map(|k| [(k, true), (k, false)]) {
            assert!(!passes_unasked(Access::Supervised, kind, leaves));
            assert!(!passes_unasked(Access::Auto, kind, leaves));
            assert!(passes_unasked(Access::Full, kind, leaves));
            let harmless = !leaves && matches!(kind, Kind::Edit | Kind::Read);
            assert_eq!(passes_unasked(Access::Edits, kind, leaves), harmless);
        }
    }

    #[test]
    fn full_access_does_not_come_from_a_file() {
        assert_eq!(access_from_disk(Access::Full), Access::Supervised);
        for access in [Access::Supervised, Access::Edits, Access::Auto] {
            assert_eq!(access_from_disk(access), access);
        }
    }

    #[test]
    fn the_agent_is_never_told_more_than_the_person_said() {
        use Verdict::{AllowAlways, AllowOnce, Cancel, RejectAlways, RejectOnce};
        for (once, always, said) in [
            (true, true, [AllowOnce, AllowAlways, RejectOnce]),
            (true, false, [AllowOnce, AllowOnce, RejectOnce]),
            (false, true, [Cancel, AllowAlways, RejectAlways]),
            (false, false, [Cancel; 3]),
        ] {
            let answers = [Answer::Once, Answer::Session, Answer::Decline];
            assert_eq!(answers.map(|a| verdict(a, once, always)), said);
        }
    }

    /// Every moment with these ticks: each flag there and not.
    fn moments(shown: u32, quiet: u32) -> impl Iterator<Item = Moment> {
        (0..8_u8).map(move |bits| Moment {
            in_sight: bits & 1 > 0,
            box_is_ready: bits & 2 > 0,
            lasting: bits & 4 > 0,
            shown,
            quiet,
        })
    }

    #[test]
    fn a_letter_allows_only_what_was_there_to_read() {
        for (shown, quiet, late) in [
            (0, 0, false),
            (7, u32::MAX, false),
            (u32::MAX, 3, false),
            (8, 4, true),
            (u32::MAX, u32::MAX, true),
        ] {
            for now in moments(shown, quiet) {
                let ours = now.in_sight && now.box_is_ready;
                let yes = ours && late;
                let is = |key, answer, holds: bool| {
                    assert_eq!(
                        answer_of(key, now),
                        holds.then_some(answer),
                        "{key} {now:?}"
                    );
                };
                is('y', Answer::Once, yes);
                is('a', Answer::Session, yes && now.lasting);
                is('n', Answer::Decline, ours);
            }
        }
    }

    #[test]
    fn no_other_letter_is_an_answer() {
        let now = moments(9, 9).last().unwrap();
        let answers = (0..=u32::from(char::MAX))
            .filter_map(char::from_u32)
            .filter(|key| answer_of(*key, now).is_some());
        assert_eq!(answers.collect::<String>(), "any");
    }

    #[test]
    fn pinned_ranks_before_all_and_settled_after() {
        let ranks = [(true, false), (true, true), (false, false), (false, true)];
        assert_eq!(ranks.map(|(p, s)| rank(p, s)), [0, 1, 2, 3]);
    }
}
