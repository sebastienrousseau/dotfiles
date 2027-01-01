// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use petitcarnets::style::strip_ansi;

fn tool(title: &str, progress: Progress, output: &str) -> Item {
    let (id, title, output) = ("t".to_owned(), title.to_owned(), output.to_owned());
    Item::Tool(Tool {
        id,
        kind: Kind::Run,
        title,
        output,
        progress,
    })
}

fn items() -> Vec<Item> {
    let file = |path: &str, added, removed| File {
        path: path.into(),
        added,
        removed,
    };
    vec![
        Item::User("Fix it".into()),
        Item::Agent("Looking.".into()),
        tool("make test", Progress::Done, "ok\nall passed"),
        Item::Agent("It **works**.".into()),
        Item::Changes(
            "a".into(),
            "b".into(),
            vec![file("src/a.rs", 70, 1), file("b.md", 1, 1)],
        ),
        Item::Worked(134),
    ]
}

fn drawn(items: &[Item], open: &[usize], running: Option<(&str, Option<u64>)>) -> Vec<String> {
    let (theme, open) = (Theme::plain(), open.iter().copied().collect());
    let mut t = Timeline::default();
    t.draw(
        items,
        Look {
            columns: 40,
            theme: &theme,
            open: &open,
            running,
        },
    );
    t.rows()
        .iter()
        .map(|r| strip_ansi(&r.text).trim_end().to_owned())
        .collect()
}

#[test]
fn the_work_of_a_turn_that_is_over_is_one_line() {
    let shown = [
        "                                Fix it",
        "",
        "Worked for 2m 14s ›",
        "────────────────────────────────────────",
        "It works.",
        "",
        "2 changed files  +71 −2        Open diff",
        "  src/a.rs                        +70 −1",
        "  b.md                             +1 −1",
        "",
    ];
    assert_eq!(drawn(&items(), &[], None), shown);
}

#[test]
fn why_an_agent_was_stopped_is_never_folded_away() {
    let why = "The limit is reached.";
    // A last tool was under way when the agent was stopped.
    let items = [
        Item::User("go".into()),
        tool("make", Progress::Done, ""),
        Item::Note(why.into()),
        tool("make", Progress::Done, ""),
    ];
    for open in [&[][..], &[0]] {
        let rows = drawn(&items, open, None);
        let said = rows.iter().filter(|row| *row == why).count();
        assert_eq!(said, 1, "{rows:?}");
    }
}

#[test]
fn an_opened_fold_shows_the_work_and_the_output() {
    let rows = drawn(&items(), &[0, 2], None);
    assert_eq!(
        rows[4..9],
        ["Looking.", "", "✓ Run make test", "  ok", "  all passed"]
    );
}

#[test]
fn a_turn_that_runs_shows_each_step_as_it_comes() {
    let items = [Item::User("x".into()), tool("ls", Progress::Running, "")];
    let rows = drawn(&items, &[], Some(("*", Some(61))));
    assert_eq!(rows[2..], ["* Run ls", "", "* Working for 1m 1s", ""]);
}

#[test]
fn rows_say_what_a_click_on_them_does() {
    let (theme, open) = (Theme::plain(), HashSet::from([0]));
    let mut t = Timeline::default();
    t.draw(
        &items(),
        Look {
            columns: 40,
            theme: &theme,
            open: &open,
            running: None,
        },
    );
    let actions: Vec<Action> = t.rows().iter().filter_map(|r| r.action).collect();
    assert_eq!(
        actions,
        [
            Action::Fold(0),
            Action::Fold(2),
            Action::Diff(4, 0),
            Action::Diff(4, 0),
            Action::Diff(4, 1)
        ]
    );
}

#[test]
fn drawing_a_piece_at_a_time_gives_the_same_rows_as_all_at_once() {
    let all: Vec<Item> = [items(), items(), vec![Item::User("last".into())]].concat();
    let (theme, open) = (Theme::new(true, ""), HashSet::new());
    let look = Look {
        columns: 50,
        theme: &theme,
        open: &open,
        running: None,
    };
    let mut slowly = Timeline::default();
    for to in 0..=all.len() {
        slowly.draw(&all[..to], look);
    }
    let mut at_once = Timeline::default();
    at_once.draw(&all, look);
    assert_eq!(slowly.rows(), at_once.rows());
    assert_eq!(
        slowly.kept.0, 12,
        "the turns that are over are not drawn again"
    );
}

#[test]
fn long_output_shows_its_end_and_says_what_is_left_out() {
    let output = (1..=25)
        .map(|n| n.to_string())
        .collect::<Vec<_>>()
        .join("\n");
    let rows = drawn(&[tool("x", Progress::Failed, &output)], &[0], None);
    assert!(rows.contains(&"  … 5 lines before".to_owned()) && rows.contains(&"  25".to_owned()));
    assert!(rows.iter().any(|r| r.starts_with('✗')) && !rows.contains(&"  5".to_owned()));
}

#[test]
fn no_row_is_wider_than_asked() {
    let mut items = items();
    items.push(Item::User(
        "a long message with 日本語 and more of it".repeat(3),
    ));
    items.push(tool(
        &"long ".repeat(30),
        Progress::Done,
        &"wide ".repeat(30),
    ));
    items.push(Item::Thought("hm ".repeat(40)));
    items.push(Item::Note("no ".repeat(40)));
    let open: HashSet<usize> = (0..20).collect();
    for columns in 12..90 {
        let theme = Theme::new(true, "");
        let mut t = Timeline::default();
        t.draw(
            &items,
            Look {
                columns,
                theme: &theme,
                open: &open,
                running: None,
            },
        );
        for r in t.rows() {
            assert!(
                width(&r.text) <= columns,
                "{columns}: {:?}",
                strip_ansi(&r.text)
            );
        }
    }
}

#[test]
fn a_duration_reads_as_a_person_says_it() {
    assert_eq!([5, 134, 3720].map(duration), ["5s", "2m 14s", "1h 2m"]);
}

/// The rows a timeline has after `items` were drawn in it.
fn rows_after(t: &mut Timeline, items: &[Item], open: &HashSet<usize>) -> usize {
    let theme = Theme::plain();
    let look = Look {
        columns: 40,
        theme: &theme,
        open,
        running: None,
    };
    t.draw(items, look);
    t.rows().len()
}

#[test]
fn a_turn_before_the_last_is_unfolded_once_all_is_forgotten() {
    let two = [items(), vec![Item::User("again".into())]].concat();
    let mut t = Timeline::default();
    let folded = rows_after(&mut t, &two, &HashSet::new());
    let open = HashSet::from([0]);
    assert_eq!(rows_after(&mut t, &two, &open), folded, "it is kept");
    t.clear();
    assert!(rows_after(&mut t, &two, &open) > folded);
}

#[test]
fn only_the_last_turn_runs() {
    let two = [items(), items()].concat();
    let rows = drawn(&two, &[], Some(("*", None)));
    let count = |what: &str| rows.iter().filter(|r| r.contains(what)).count();
    assert_eq!((count("Worked for"), count("* Working")), (1, 1));
}

#[test]
fn a_turn_without_work_does_not_say_that_it_worked() {
    let talk = [Item::User("hi".into()), Item::Agent("hello".into())];
    let rows = drawn(&talk, &[], None);
    assert!(!rows.concat().contains("Worked"), "{rows:?}");
}

#[test]
fn a_long_message_takes_three_quarters_of_the_width() {
    let rows = drawn(&[Item::User("word ".repeat(40))], &[], None);
    let wide = rows.iter().map(|r| r.trim_start().len()).max();
    assert_eq!(wide, Some(24), "{rows:?}");
}

#[test]
fn files_are_counted_only_when_there_are_too_many_to_show() {
    let file = |n: usize| File {
        path: format!("f{n}"),
        added: 1,
        removed: 0,
    };
    for (count, is_counted) in [(SHOWN, false), (SHOWN + 1, true)] {
        let files = (0..count).map(file).collect();
        let rows = drawn(&[Item::Changes("a".into(), "b".into(), files)], &[], None);
        assert_eq!(rows.concat().contains("more"), is_counted, "{count}");
    }
}
