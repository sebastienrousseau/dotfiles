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
