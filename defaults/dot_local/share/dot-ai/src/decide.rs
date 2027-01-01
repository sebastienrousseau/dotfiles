// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What is decided, apart from all that is drawn, read and sent: what an
//! agent may do unasked, what counts as the person's yes, what follows a
//! turn, and how a window is shared.
//!
//! This file stands on its own, to be proved: it uses nothing but numbers and
//! flags. A choice is a number with a name here, and its caller has a test
//! that each of its own variants gets the right one.

/// Access: the agent asks before each change and command.
pub const SUPERVISED: u8 = 0;
/// Access: it edits files, and asks before the rest.
pub const EDITS: u8 = 1;
/// Access: the agent's own reviewer decides what needs asking.
pub const AUTO: u8 = 2;
/// Access: it asks nothing.
pub const FULL: u8 = 3;

/// A call that reads or searches files.
pub const READ: u8 = 0;
/// A call that changes files.
pub const EDIT: u8 = 1;
/// A call that runs a command.
pub const RUN: u8 = 2;
/// A call that reaches the network.
pub const FETCH: u8 = 3;
/// Any other call.
pub const OTHER: u8 = 4;

/// Whether a call passes without a question, where dot answers for the
/// person. `leaves` is whether it may touch files that are not the project's.
#[must_use]
pub const fn passes_unasked(access: u8, kind: u8, leaves: bool) -> bool {
    if access == EDITS {
        !leaves && (kind == READ || kind == EDIT)
    } else {
        access == FULL
    }
}

/// The access of a thread that is read from disk. Full access is chosen each
/// time: a file must not be able to give it.
#[must_use]
pub const fn access_from_disk(kept: u8) -> u8 {
    if kept == EDITS || kept == AUTO {
        kept
    } else {
        SUPERVISED
    }
}

/// No answer: the letter is text.
pub const NO_ANSWER: u8 = 0;
/// The answer: allowed this time.
pub const ONCE: u8 = 1;
/// The answer: allowed for the rest of the session.
pub const SESSION: u8 = 2;
/// The answer: no.
pub const DECLINE: u8 = 3;

/// The agent is told none of its choices, which allows nothing.
pub const CANCEL: u8 = 0;
/// The agent is told: allowed this time.
pub const ALLOW_ONCE: u8 = 1;
/// The agent is told: allowed from now on.
pub const ALLOW_ALWAYS: u8 = 2;
/// The agent is told: refused this time.
pub const REJECT_ONCE: u8 = 3;
/// The agent is told: refused from now on.
pub const REJECT_ALWAYS: u8 = 4;

/// The choice that says what the person said, and never more than that: "this
/// time" is not "from now on". `once` and `always` are whether the agent
/// offers that choice, to refuse for a no and to allow for a yes.
#[must_use]
pub const fn verdict(answer: u8, once: bool, always: bool) -> u8 {
    if answer == DECLINE {
        if once {
            REJECT_ONCE
        } else if always {
            REJECT_ALWAYS
        } else {
            CANCEL
        }
    } else if answer == SESSION && always {
        ALLOW_ALWAYS
    } else if (answer == ONCE || answer == SESSION) && once {
        ALLOW_ONCE
    } else {
        CANCEL
    }
}

/// How often the screen's clock ticks, in milliseconds.
pub const TICK: u32 = 100;

/// The milliseconds that have gone by for certain when the clock has ticked
/// `ticks` times: the first tick may come at once.
#[must_use]
pub const fn milliseconds(ticks: u32) -> u32 {
    ticks.saturating_sub(1).saturating_mul(TICK)
}

/// How long a question has to be in sight before a letter allows it, in
/// milliseconds: a key that comes sooner was meant for something else, the
/// question before or a message about to be written.
pub const SEEN: u32 = 700;

/// How long no other letter may have come before one that allows, in
/// milliseconds: a letter among others is part of a word.
pub const QUIET: u32 = 300;

/// Whether a letter is meant for the question and may allow it. `in_sight` is
/// whether the question is drawn, in the thread shown, in a window with the
/// focus; `box_is_ready`, whether the box has the keys and nothing is written
/// in it; `shown` and `quiet`, the milliseconds since the question came and
/// since another letter.
#[must_use]
pub const fn is_deliberate(in_sight: bool, box_is_ready: bool, shown: u32, quiet: u32) -> bool {
    in_sight && box_is_ready && shown >= SEEN && quiet >= QUIET
}

/// The number of the letter y.
const LETTER_Y: u32 = 121;
/// The number of the letter a.
const LETTER_A: u32 = 97;
/// The number of the letter n.
const LETTER_N: u32 = 110;

/// The answer that `letter`, a character's number, gives. A no may come at
/// once: it allows nothing. `lasting` is whether the agent offers to allow it
/// for the session; the others are those of [`is_deliberate`].
#[must_use]
pub const fn answer(
    letter: u32,
    lasting: bool,
    in_sight: bool,
    box_is_ready: bool,
    shown: u32,
    quiet: u32,
) -> u8 {
    let may_allow = is_deliberate(in_sight, box_is_ready, shown, quiet);
    if letter == LETTER_N && in_sight && box_is_ready {
        DECLINE
    } else if letter == LETTER_Y && may_allow {
        ONCE
    } else if letter == LETTER_A && may_allow && lasting {
        SESSION
    } else {
        NO_ANSWER
    }
}

/// Whether the whole question was before the person: opened, or all of its
/// `lines` in the `room` there is beside the answers.
#[must_use]
pub const fn is_read(was_opened: bool, lines: usize, room: usize) -> bool {
    was_opened || lines <= room
}

/// Whether an answer only opens the question: nobody allows what they could
/// not read. A no allows nothing, so it is taken as it is.
#[must_use]
pub const fn opens_first(answer: u8, is_read: bool) -> bool {
    answer != DECLINE && !is_read
}

/// Whether a click on an answer is meant: an answer that came under the
/// pointer only just now was not what the person clicked on. A no may come at
/// once.
#[must_use]
pub const fn may_click(answer: u8, shown: u32) -> bool {
    answer == DECLINE || shown >= SEEN
}

/// A thread's state: nothing happens.
pub const IDLE: u8 = 0;
/// A thread's state: the agent works.
pub const WORKING: u8 = 1;
/// A thread's state: the agent waits for an answer.
pub const ASKING: u8 = 2;
/// A thread's state: the last turn failed.
pub const FAILED: u8 = 3;

/// What the others are told: the agent is not here any more.
pub const GONE: u8 = 4;

/// What the others are told of a thread in `state`: its state while it means
/// something, and [`GONE`] once the agent of a thread at rest has left.
#[must_use]
pub const fn told(state: u8, is_loaded: bool) -> u8 {
    if state > FAILED || (state == IDLE && !is_loaded) {
        GONE
    } else {
        state
    }
}

/// After how many seconds a key asks the terminal anew which ground it has.
pub const ASKED_LONG_AGO: u64 = 2;

/// Whether the terminal around the tmux is asked too: only a screen that is
/// in one, and that has colours to choose. Not for an echo: tmux 3.6 reports a
/// change for each answer of the terminal, and to ask again would never end.
#[must_use]
pub const fn asks_around(is_in_tmux: bool, is_plain: bool, is_echo: bool) -> bool {
    is_in_tmux && !is_plain && !is_echo
}

/// Whether a turn is running.
#[must_use]
pub const fn is_busy(state: u8) -> bool {
    state == WORKING || state == ASKING
}

/// Whether a turn ended with the change of a thread's state.
#[must_use]
pub const fn is_over(before: u8, after: u8) -> bool {
    is_busy(before) && !is_busy(after)
}

/// Whether the bell calls the person, who looks elsewhere: for a question, or
/// at the end of a turn.
#[must_use]
pub const fn rings(before: u8, after: u8, is_seen: bool) -> bool {
    let asks = after == ASKING && before != ASKING;
    !is_seen && (asks || is_over(before, after))
}

/// The state once an answer was given or a question taken back, with so many
/// questions left.
#[must_use]
pub const fn state_with_questions(state: u8, left: usize) -> u8 {
    if is_busy(state) {
        if left == 0 { WORKING } else { ASKING }
    } else {
        state
    }
}

/// Whether the message that waits goes out by itself after a turn: only when
/// the turn went well. After a stop or a failure nothing runs that the person
/// has not sent again.
#[must_use]
pub const fn sends_the_next(state: u8, was_stopped: bool, waiting: usize) -> bool {
    state == IDLE && !was_stopped && waiting > 0
}

/// A thread wants nothing of the person.
pub const NOTHING: u8 = 0;
/// A thread wants an answer: this comes before all else.
pub const AN_ANSWER: u8 = 1;
/// A thread wants a look at what failed.
pub const A_FAILURE: u8 = 2;
/// A thread wants a look at what is done.
pub const A_RESULT: u8 = 3;
/// A thread wants patience.
pub const PATIENCE: u8 = 4;

/// What a thread wants of the person: the smaller, the more urgent, but for
/// [`NOTHING`].
#[must_use]
pub const fn urgency(state: u8, unseen: bool) -> u8 {
    if state == ASKING {
        AN_ANSWER
    } else if state == FAILED {
        A_FAILURE
    } else if state == WORKING {
        PATIENCE
    } else if unseen {
        A_RESULT
    } else {
        NOTHING
    }
}

/// How soon a thread stands in the list, whether pinned or not: first those
/// that wait for an answer, then what failed and then what is done, until the
/// person has seen it, then what works, and last (4) all the others.
#[must_use]
pub const fn turn_in_list(state: u8, unseen: bool) -> u8 {
    if state == ASKING {
        0
    } else if state == WORKING {
        3
    } else if !unseen {
        4
    } else if state == FAILED {
        1
    } else {
        2
    }
}

/// Where a thread stands in the list: the pinned ones first, the settled ones
/// last among their own.
#[must_use]
pub const fn rank(pinned: bool, settled: bool) -> u8 {
    if pinned {
        if settled { 1 } else { 0 }
    } else if settled {
        3
    } else {
        2
    }
}

/// How much of its room a conversation takes, in percent, at most 100.
#[must_use]
pub const fn percent(used: u64, size: u64) -> u64 {
    if used >= size {
        if size == 0 { 0 } else { 100 }
    } else if used <= u64::MAX / 100 {
        used * 100 / size
    } else {
        // So large that a hundredth of the size is exact enough.
        used / (size / 100)
    }
}

/// `value`, or the nearer end of `least` to `most`.
#[must_use]
pub const fn within(value: usize, least: usize, most: usize) -> usize {
    if value < least {
        least
    } else if value > most {
        most
    } else {
        value
    }
}

/// The least columns of a window there is room in.
pub const LEAST_COLUMNS: usize = 24;
/// The least rows of a window there is room in.
pub const LEAST_ROWS: usize = 10;
/// The list of threads stands beside the conversation from this width.
pub const WIDE: usize = 80;
/// The panel stands beside a conversation at least this wide.
pub const ROOMY: usize = 72;
/// The columns of the panel.
pub const PANEL: usize = 34;
/// The most columns of a line: a longer one is hard to follow.
pub const TEXT: usize = 100;
/// Below this height the blank lines go.
pub const TALL: usize = 24;
/// Below this height the line of keys goes.
pub const KEYS: usize = 16;

/// Whether the window is large enough to show anything.
#[must_use]
pub const fn has_room(columns: usize, rows: usize) -> bool {
    columns >= LEAST_COLUMNS && rows >= LEAST_ROWS
}

/// The columns of the list of threads, 0 for none. In a narrow window it takes
/// all while the person is in it.
#[must_use]
pub const fn sidebar(columns: usize, is_wanted: bool, has_keys: bool) -> usize {
    if is_wanted && columns >= WIDE {
        within(columns / 4, 24, 34)
    } else if has_keys {
        columns
    } else {
        0
    }
}

/// The columns beside a part that takes `part` of them and a line; all of
/// them when there is no such part.
#[must_use]
pub const fn beside(columns: usize, part: usize) -> usize {
    if part == 0 {
        columns
    } else {
        columns.saturating_sub(part).saturating_sub(1)
    }
}

/// The columns of the panel, 0 for none, where `room` columns are left.
#[must_use]
pub const fn panel(room: usize, is_wanted: bool) -> usize {
    if is_wanted && room > ROOMY + PANEL {
        PANEL
    } else {
        0
    }
}

/// The columns of the text in a conversation `main` columns wide.
#[must_use]
pub const fn text(main: usize) -> usize {
    let edge = if main < 60 { 2 } else { 4 };
    within(main.saturating_sub(edge), 1, TEXT)
}

/// The columns left of the text, which stands in the middle.
#[must_use]
pub const fn margin(main: usize, text: usize) -> usize {
    main.saturating_sub(text) / 2
}

/// The rows above the conversation.
#[must_use]
pub const fn head(rows: usize) -> usize {
    if rows < TALL { 1 } else { 3 }
}

/// The rows of the line of keys, which also says what the person has to know.
#[must_use]
pub const fn foot(rows: usize, has_notice: bool) -> usize {
    if rows >= KEYS || has_notice { 1 } else { 0 }
}

/// The most rows the text in the box may have.
#[must_use]
pub const fn box_rows(rows: usize) -> usize {
    within(rows / 5, 1, 10)
}

/// The most the conversation can be scrolled up: `all` rows, `shown` of them
/// in sight.
#[must_use]
pub const fn most_up(all: usize, shown: usize) -> usize {
    all.saturating_sub(shown)
}

/// How far up it is after a move by `by` rows.
#[must_use]
pub const fn scrolled(up: usize, by: usize, is_upward: bool, most: usize) -> usize {
    let to = if is_upward {
        up.saturating_add(by)
    } else {
        up.saturating_sub(by)
    };
    within(to, 0, most)
}

/// How far up it is once `before` rows have become `now`: a person who has
/// scrolled up keeps their place, and one at the end stays there.
#[must_use]
pub const fn kept_in_place(up: usize, before: usize, now: usize) -> usize {
    if up == 0 || before == 0 {
        up
    } else {
        up.saturating_add(now).saturating_sub(before)
    }
}

/// The first of the rows shown, so that `chosen` is among them.
#[must_use]
pub const fn first_shown(chosen: usize, shown: usize) -> usize {
    chosen.saturating_sub(shown.saturating_sub(1))
}

#[cfg(test)]
#[path = "decide_tests.rs"]
mod tests;

/// How many items of a thread are on disk, after `more` were to be added to
/// the `kept` that were there.
#[must_use]
pub const fn kept_after(kept: usize, more: usize, is_written: bool) -> usize {
    if is_written {
        kept.saturating_add(more)
    } else {
        kept
    }
}

/// The length to cut a file back to, after a write that stopped halfway:
/// `written` of its bytes went in, up to `end`. `None` when there is nothing
/// to take back, or somebody has written after it since.
#[must_use]
pub const fn cut_back(length: u64, end: u64, written: u64) -> Option<u64> {
    if written == 0 || length != end {
        return None;
    }
    end.checked_sub(written)
}

/// Whether so much used has reached a limit; a limit of 0 is none.
#[must_use]
pub const fn is_reached(used: u64, limit: u64) -> bool {
    limit > 0 && used >= limit
}

/// A flag of a thread that two screens may show: `was` when this one read it,
/// `ours` as it is here, `theirs` as it is on disk now. Only what was changed
/// here is written over.
#[must_use]
pub const fn joined(was: bool, ours: bool, theirs: bool) -> bool {
    if was == ours { theirs } else { ours }
}

/// The time to keep for a thread: the later one, whoever wrote it.
#[must_use]
pub const fn later(ours: u64, theirs: u64) -> u64 {
    if ours > theirs { ours } else { theirs }
}
