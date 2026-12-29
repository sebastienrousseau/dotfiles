// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What is decided, apart from what is read and drawn: which rows of a list
//! are shown, how far a bar is filled, and what a step's state means.
//!
//! This file stands on its own, to be proved: it uses nothing but numbers and
//! flags. A state is a number with a name here, and its caller has a test
//! that each of its own variants gets the right one.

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

/// The rows a list takes at least.
pub const LEAST_ROWS: usize = 3;
/// The rows a list takes at most.
pub const MOST_ROWS: usize = 20;
/// The rows around a list: header, prompt, help and the line below.
pub const OTHER_ROWS: usize = 4;

/// The rows of a list in a window `height` rows high.
#[must_use]
pub const fn list_rows(height: usize) -> usize {
    within(height.saturating_sub(OTHER_ROWS), LEAST_ROWS, MOST_ROWS)
}

/// Where the cursor is after one step in a list of `count` lines.
#[must_use]
pub const fn cursor_after(cursor: usize, count: usize, is_downward: bool) -> usize {
    if !is_downward {
        cursor.saturating_sub(1)
    } else if cursor.saturating_add(1) < count {
        cursor.saturating_add(1)
    } else {
        count.saturating_sub(1)
    }
}

/// The first line shown, so that the cursor is among the `rows` that are: as
/// near to the one before as it can be.
#[must_use]
pub const fn first_shown(top: usize, cursor: usize, rows: usize) -> usize {
    within(top, cursor.saturating_add(1).saturating_sub(rows), cursor)
}

/// The cells of a progress bar.
pub const BAR: u64 = 24;

/// The cells of the bar that are filled: all of them only when all is done.
#[must_use]
pub const fn filled(current: u64, total: u64) -> u64 {
    if current >= total {
        BAR
    } else if current <= u64::MAX / BAR {
        current * BAR / total
    } else {
        // So large that a part of the total is exact enough.
        let cells = current / (total / BAR);
        if cells < BAR { cells } else { BAR - 1 }
    }
}

/// A step that is running.
pub const RUNNING: u8 = 0;
/// A step that went well.
pub const SUCCEEDED: u8 = 1;
/// A step that was left out.
pub const SKIPPED: u8 = 2;
/// A step that failed.
pub const FAILED: u8 = 3;
/// A step that went well, with something to know.
pub const WARNED: u8 = 4;
/// A step that does not apply here.
pub const HIDDEN: u8 = 5;
/// A step in a state that is not known, drawn as if it ran.
pub const UNKNOWN: u8 = 6;

/// Whether a step is shown.
#[must_use]
pub const fn is_shown(state: u8) -> bool {
    state != HIDDEN
}

/// The state of a step once the command is over: what still ran by then was
/// not done, and is never shown as if it had been.
#[must_use]
pub const fn state_at_the_end(state: u8) -> u8 {
    if state == RUNNING { SKIPPED } else { state }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SOME: [usize; 11] = [0, 1, 2, 3, 6, 7, 8, 23, 24, 25, 1000];

    #[test]
    fn a_number_is_kept_within_its_limits() {
        assert_eq!([0, 3, 5, 7, 9].map(|n| within(n, 3, 7)), [3, 3, 5, 7, 7]);
    }

    #[test]
    fn a_list_takes_what_the_window_has_within_limits() {
        assert_eq!(SOME.map(list_rows), [3, 3, 3, 3, 3, 3, 4, 19, 20, 20, 20]);
    }

    #[test]
    fn the_cursor_stays_in_the_list() {
        for (cursor, count) in SOME.into_iter().flat_map(|a| SOME.map(|b| (a, b))) {
            let last = count.saturating_sub(1);
            assert_eq!(cursor_after(cursor, count, true), (cursor + 1).min(last));
            let up = cursor.saturating_sub(1);
            assert_eq!(cursor_after(cursor, count, false), up);
        }
        assert_eq!(cursor_after(usize::MAX, 5, true), 4);
    }

    #[test]
    fn the_cursor_is_among_the_lines_shown() {
        for (cursor, rows) in SOME.into_iter().flat_map(|a| SOME.map(|b| (a, b + 1))) {
            for top in SOME {
                let first = first_shown(top, cursor, rows);
                let is_in_sight = |first: usize| first <= cursor && cursor - first < rows;
                assert!(is_in_sight(first), "{top} {cursor} {rows}");
                assert!(!is_in_sight(top) || first == top, "it moves for nothing");
            }
        }
    }

    #[test]
    fn a_bar_is_full_only_when_all_is_done() {
        for (current, total, want) in [
            (0, 0, 24),
            (0, 1, 0),
            (1, 2, 12),
            (1, 24, 1),
            (1, 25, 0),
            (999, 1000, 23),
            (2, 2, 24),
            (3, 2, 24),
            (u64::MAX - 1, u64::MAX, 23),
            (u64::MAX / 2, u64::MAX, 12),
            (u64::MAX / 24, u64::MAX, 0),
            (u64::MAX / 24 + 1, u64::MAX, 1),
        ] {
            assert_eq!(filled(current, total), want, "{current} of {total}");
        }
    }

    #[test]
    fn what_ran_at_the_end_is_not_shown_as_done() {
        let states = [RUNNING, SUCCEEDED, SKIPPED, FAILED, WARNED, HIDDEN, UNKNOWN];
        let ends = [SKIPPED, SUCCEEDED, SKIPPED, FAILED, WARNED, HIDDEN, UNKNOWN];
        assert_eq!(states, [0, 1, 2, 3, 4, 5, 6]);
        assert_eq!(states.map(state_at_the_end), ends);
        let hidden: Vec<u8> = states.into_iter().filter(|s| !is_shown(*s)).collect();
        assert_eq!(hidden, [HIDDEN]);
    }
}
