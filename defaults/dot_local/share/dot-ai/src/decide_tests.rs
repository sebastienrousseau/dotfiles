// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;

const FLAGS: [bool; 2] = [false, true];

/// Numbers at and around every limit.
const SOME: [usize; 18] = [
    0, 1, 9, 10, 15, 16, 23, 24, 59, 60, 79, 80, 100, 106, 107, 141, 142, 1000,
];

#[test]
fn nothing_passes_unasked_but_edits_in_the_project_and_full_access() {
    for (access, kind) in (0..=u8::MAX).flat_map(|a| (0..9).map(move |k| (a, k))) {
        let harmless = kind == READ || kind == EDIT;
        let (stays, leaves) = match access {
            EDITS => (harmless, false),
            FULL => (true, true),
            _ => (false, false),
        };
        assert_eq!(passes_unasked(access, kind, false), stays);
        assert_eq!(passes_unasked(access, kind, true), leaves);
    }
}

#[test]
fn full_access_does_not_come_from_a_file() {
    let kept = (0..=u8::MAX).filter(|a| access_from_disk(*a) == *a);
    assert_eq!(kept.collect::<Vec<_>>(), [SUPERVISED, EDITS, AUTO]);
    assert_eq!([FULL, 99].map(access_from_disk), [SUPERVISED; 2]);
}

#[test]
fn the_agent_is_never_told_more_than_the_person_said() {
    for (once, always, said) in [
        (true, true, [CANCEL, ALLOW_ONCE, ALLOW_ALWAYS, REJECT_ONCE]),
        (true, false, [CANCEL, ALLOW_ONCE, ALLOW_ONCE, REJECT_ONCE]),
        (false, true, [CANCEL, CANCEL, ALLOW_ALWAYS, REJECT_ALWAYS]),
        (false, false, [CANCEL; 4]),
    ] {
        let answers = [NO_ANSWER, ONCE, SESSION, DECLINE];
        assert_eq!(answers.map(|a| verdict(a, once, always)), said);
        assert_eq!(verdict(4, once, always), CANCEL, "there is no such answer");
    }
}

#[test]
fn a_letter_allows_only_what_was_there_to_read() {
    for (shown, quiet, is_late) in [
        (0, 0, false),
        (699, u32::MAX, false),
        (u32::MAX, 299, false),
        (700, 300, true),
        (u32::MAX, u32::MAX, true),
    ] {
        for bits in 0..8 {
            let [lasting, seen, ready] = [bits & 1 > 0, bits & 2 > 0, bits & 4 > 0];
            let of = |letter: char| answer(letter.into(), lasting, seen, ready, shown, quiet);
            let yes = seen && ready && is_late;
            assert_eq!(is_deliberate(seen, ready, shown, quiet), yes);
            assert_eq!(of('y'), if yes { ONCE } else { NO_ANSWER });
            assert_eq!(of('a'), if yes && lasting { SESSION } else { NO_ANSWER });
            assert_eq!(of('n'), if seen && ready { DECLINE } else { NO_ANSWER });
        }
    }
}

#[test]
fn no_other_letter_is_an_answer() {
    let is_answer = |c: &char| answer((*c).into(), true, true, true, 9999, 9999) != NO_ANSWER;
    let answers: String = ('\0'..=char::MAX).filter(is_answer).collect();
    assert_eq!(answers, "any");
}

#[test]
fn a_click_allows_only_what_was_there_to_read() {
    for answer in [NO_ANSWER, ONCE, SESSION, DECLINE] {
        let may = [0, 699, 700, u32::MAX].map(|shown| may_click(answer, shown));
        let is_no = answer == DECLINE;
        assert_eq!(may, [is_no, is_no, true, true]);
    }
}

#[test]
fn ticks_never_say_that_more_time_went_by_than_did() {
    assert_eq!([0, 1, 2, 8].map(milliseconds), [0, 0, 100, 700]);
    assert_eq!(milliseconds(u32::MAX), u32::MAX);
}

#[test]
fn a_turn_runs_while_the_agent_works_or_asks() {
    let busy = (0..=u8::MAX).filter(|s| is_busy(*s));
    assert_eq!(busy.collect::<Vec<_>>(), [WORKING, ASKING]);
    for state in 0..=u8::MAX {
        let [none, some] = [0, 3].map(|left| state_with_questions(state, left));
        let runs = is_busy(state);
        assert_eq!(none, if runs { WORKING } else { state });
        assert_eq!(some, if runs { ASKING } else { state });
    }
}

#[test]
fn what_waits_goes_out_only_after_a_turn_that_went_well() {
    for state in 0..=u8::MAX {
        assert!(!sends_the_next(state, true, 1) && !sends_the_next(state, false, 0));
        assert_eq!(sends_the_next(state, false, 1), state == IDLE);
    }
}

#[test]
fn an_answer_is_wanted_before_all_else() {
    let states = [ASKING, FAILED, IDLE, WORKING];
    assert_eq!(states.map(|s| urgency(s, true)), [1, 2, 3, 4]);
    assert_eq!(states.map(|s| urgency(s, false)), [1, 2, 0, 4]);
}

#[test]
fn what_needs_the_person_stands_first_until_it_was_seen() {
    let states = [ASKING, FAILED, IDLE, WORKING];
    assert_eq!(states.map(|s| turn_in_list(s, true)), [0, 1, 2, 3]);
    assert_eq!(states.map(|s| turn_in_list(s, false)), [0, 4, 4, 3]);
}

#[test]
fn pinned_ranks_before_all_and_settled_after() {
    let ranks = [(true, false), (true, true), (false, false), (false, true)];
    assert_eq!(ranks.map(|(p, s)| rank(p, s)), [0, 1, 2, 3]);
}

#[test]
fn a_percentage_is_never_over_a_hundred_and_never_overflows() {
    for (used, size, want) in [
        (0, 0, 0),
        (5, 0, 0),
        (0, 9, 0),
        (1, 3, 33),
        (199, 200, 99),
        (200, 200, 100),
        (u64::MAX, 1, 100),
        (u64::MAX - 1, u64::MAX, 100),
        (u64::MAX / 2, u64::MAX, 50),
        (u64::MAX / 100, u64::MAX, 0),
        (u64::MAX / 100 + 1, u64::MAX, 1),
        (u64::MAX / 100 + 1, u64::MAX / 100 + 2, 100),
    ] {
        assert_eq!(percent(used, size), want, "{used} of {size}");
    }
}

#[test]
fn the_parts_of_a_window_fill_it_and_no_more() {
    for columns in 0..400 {
        for (wanted, keys) in FLAGS.into_iter().flat_map(|a| FLAGS.map(|b| (a, b))) {
            let list = sidebar(columns, wanted, keys);
            let room = beside(columns, list);
            let side = panel(room, wanted);
            let main = beside(room, side);
            let lines = usize::from(list > 0 && room > 0) + usize::from(side > 0);
            assert_eq!(list + side + main + lines, columns);
            assert!(side == 0 || main >= ROOMY, "the text keeps its room");
            assert!(room == 0 || list == 0 || columns >= WIDE);
            let words = text(main);
            assert!((1..=TEXT).contains(&words) && (main == 0 || words <= main));
            assert!(margin(main, words) * 2 + words <= main.max(words));
        }
    }
}

#[test]
fn the_list_and_the_panel_come_with_the_width() {
    let list = [79, 80, 96, 100, 136, 140, 400].map(|c| sidebar(c, true, false));
    assert_eq!(list, [0, 24, 24, 25, 34, 34, 34]);
    assert_eq!([79, 80].map(|c| sidebar(c, true, true)), [79, 24]);
    assert_eq!([79, 80].map(|c| sidebar(c, false, true)), [79, 80]);
    assert_eq!([79, 80].map(|c| sidebar(c, false, false)), [0, 0]);
    assert_eq!([106, 107].map(|c| panel(c, true)), [0, 34]);
    assert_eq!(panel(400, false), 0);
    let words = [0, 3, 59, 60, 103, 104, 105].map(text);
    assert_eq!(words, [1, 1, 57, 56, 99, 100, 100]);
    let left = [(105, 100), (106, 100), (1, 9)].map(|(m, t)| margin(m, t));
    assert_eq!(left, [2, 3, 0]);
}

#[test]
fn what_matters_least_goes_first_in_a_low_window() {
    assert_eq!([0, 23, 24, 60].map(head), [1, 1, 3, 3]);
    assert_eq!([0, 15, 16].map(|r| foot(r, false)), [0, 0, 1]);
    assert_eq!([0, 15, 16].map(|r| foot(r, true)), [1, 1, 1]);
    assert_eq!([0, 9, 10, 49, 50, 200].map(box_rows), [1, 1, 2, 9, 10, 10]);
    let room = [(24, 10), (23, 10), (24, 9)].map(|(c, r)| has_room(c, r));
    assert_eq!(room, [true, false, false]);
}

#[test]
fn scrolling_ends_at_both_ends() {
    let pairs = SOME.into_iter().flat_map(|a| SOME.map(|b| (a, b)));
    for (up, by, most) in pairs.flat_map(|(a, b)| SOME.map(|c| (a, b, c))) {
        assert_eq!(scrolled(up, by, true, most), (up + by).min(most));
        let down = up.saturating_sub(by).min(most);
        assert_eq!(scrolled(up, by, false, most), down);
    }
    assert_eq!(scrolled(usize::MAX, 1, true, usize::MAX), usize::MAX);
    assert_eq!([most_up(9, 4), most_up(4, 9)], [5, 0]);
}

#[test]
fn a_person_who_scrolled_up_keeps_their_place() {
    assert_eq!(kept_in_place(0, 10, 20), 0, "at the end, one stays there");
    assert_eq!(kept_in_place(3, 0, 20), 3, "there was nothing before");
    assert_eq!(kept_in_place(3, 10, 20), 13);
    assert_eq!(kept_in_place(3, 10, 8), 1);
    assert_eq!(kept_in_place(3, 10, 0), 0);
}

#[test]
fn the_chosen_row_is_among_those_shown() {
    for (chosen, shown) in SOME.into_iter().flat_map(|a| SOME.map(|b| (a, b))) {
        let first = first_shown(chosen, shown);
        assert!(first <= chosen && chosen - first < shown.max(1));
        assert_eq!(first == 0, chosen < shown.max(1));
    }
}

#[test]
fn a_number_is_kept_within_its_limits() {
    assert_eq!([0, 3, 5, 7, 9].map(|n| within(n, 3, 7)), [3, 3, 5, 7, 7]);
}

#[test]
fn only_what_was_written_counts_as_kept() {
    for (kept, more) in SOME.iter().flat_map(|k| SOME.map(|m| (*k, m))) {
        assert_eq!(kept_after(kept, more, true), kept + more);
        assert_eq!(kept_after(kept, more, false), kept);
    }
    assert_eq!(kept_after(usize::MAX, 1, true), usize::MAX);
}

#[test]
fn half_a_write_is_taken_back_and_nothing_else() {
    assert_eq!(cut_back(100, 100, 30), Some(70));
    assert_eq!(cut_back(100, 100, 100), Some(0));
    assert_eq!(cut_back(100, 100, 0), None, "nothing went in");
    assert_eq!(cut_back(120, 100, 30), None, "somebody wrote after it");
    assert_eq!(cut_back(80, 100, 30), None, "somebody cut it already");
    assert_eq!(cut_back(10, 10, 30), None);
}

#[test]
fn a_flag_is_ours_only_where_we_changed_it() {
    for was in FLAGS {
        for theirs in FLAGS {
            assert_eq!(joined(was, was, theirs), theirs);
            assert_eq!(joined(was, !was, theirs), !was);
        }
    }
    assert_eq!([later(1, 2), later(2, 1), later(3, 3)], [2, 2, 3]);
}

#[test]
fn nothing_is_allowed_before_it_was_read() {
    for (lines, room) in SOME.iter().flat_map(|l| SOME.map(|r| (*l, r))) {
        assert!(is_read(true, lines, room));
        assert_eq!(is_read(false, lines, room), lines <= room);
    }
    for answer in 0..=u8::MAX {
        assert!(!opens_first(answer, true));
        assert_eq!(opens_first(answer, false), answer != DECLINE);
    }
}

#[test]
fn the_bell_rings_for_a_question_or_an_end_nobody_saw() {
    for (before, after, over, rings_unseen) in [
        (WORKING, ASKING, false, true),
        (ASKING, ASKING, false, false),
        (ASKING, WORKING, false, false),
        (WORKING, WORKING, false, false),
        (WORKING, IDLE, true, true),
        (ASKING, FAILED, true, true),
        (IDLE, IDLE, false, false),
        (IDLE, WORKING, false, false),
        (IDLE, ASKING, false, true),
    ] {
        assert_eq!(is_over(before, after), over, "{before} {after}");
        assert_eq!(
            rings(before, after, false),
            rings_unseen,
            "{before} {after}"
        );
        assert!(!rings(before, after, true), "{before} {after}");
    }
}

#[test]
fn the_others_are_told_of_a_question_and_of_an_agent_that_left() {
    for is_loaded in [true, false] {
        for state in [WORKING, ASKING, FAILED] {
            assert_eq!(told(state, is_loaded), state);
        }
        for state in GONE..=u8::MAX {
            assert_eq!(told(state, is_loaded), GONE);
        }
    }
    assert_eq!((told(IDLE, true), told(IDLE, false)), (IDLE, GONE));
}

#[test]
fn the_ground_is_asked_through_a_tmux_by_a_screen_with_colours() {
    for bits in 0..8 {
        let (is_in_tmux, is_plain, is_echo) = (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0);
        let asks = asks_around(is_in_tmux, is_plain, is_echo);
        assert_eq!(asks, bits == 1, "{is_in_tmux} {is_plain} {is_echo}");
    }
}
