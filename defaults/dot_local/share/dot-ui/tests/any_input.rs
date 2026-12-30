// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! No input may stop the program, or reach the terminal as more than text.
//! The inputs are random, and the same every time: a failure names its seed.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use dot_ui::palette::{Background, Palette, Styles};
use dot_ui::terminal::Profile;
use dot_ui::{Session, dispatch, pick, text};
use petitcarnets::Environment;
use std::io::Cursor;

/// How many inputs each test makes.
const INPUTS: u64 = 3_000;

/// A small generator (splitmix64): the same numbers for the same seed.
struct Random(u64);

impl Random {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn below(&mut self, end: usize) -> usize {
        usize::try_from(self.next() % end as u64).expect("a small number")
    }

    /// Up to `most` of these pieces, one after the other.
    fn pieces(&mut self, pieces: &[&[u8]], most: usize) -> Vec<u8> {
        let count = self.below(most + 1);
        (0..count)
            .flat_map(|_| pieces[self.below(pieces.len())].to_vec())
            .collect()
    }
}

/// What makes a text difficult.
const TEXTS: [&[u8]; 16] = [
    b"a",
    b"\n",
    b"\r",
    b"\t",
    b" ",
    b"\x1b[2J",
    b"\x1b]52;c;x\x07",
    b"\0",
    b"\xff",
    b"\xe2\x82",
    "日本".as_bytes(),
    "é".as_bytes(),
    "\u{202E}".as_bytes(),
    "\u{9B}".as_bytes(),
    b"\x1f",
    "👩‍👧".as_bytes(),
];

/// Pieces of events, some of which fit together.
const EVENTS: [&[u8]; 22] = [
    b"{",
    b"}",
    b"\n",
    b",",
    b"\"t\":\"step\"",
    b"\"t\":\"progress\"",
    b"\"t\":\"wait\"",
    b"\"id\":\"a\"",
    b"\"state\":\"na\"",
    b"\"state\":\"ok\"",
    b"\"cur\":-1",
    b"\"total\":3",
    b"\"cur\":9223372036854775807",
    b"\"label\":\"a\\nb\\u001b\"",
    b"\"detail\":\"\\ud83d\"",
    b"{\"t\":\"step\",\"id\":\"b\",\"label\":\"Bee\"}\n",
    b"[",
    b"]",
    b"\\",
    b"{\"t\":\"progress\",\"cur\":-5,\"total\":2}\n",
    b"\xff",
    b"{\"t\":\"done\",\"summary\":\"s\",\"elapsed_ms\":-1}\n",
];

/// Runs `command` on `input` and returns the text it draws.
fn drawn(command: &str, input: Vec<u8>, seed: u64) -> String {
    let (mut output, mut errors) = (Vec::new(), Vec::new());
    let status = dispatch(
        &[command.to_owned()],
        Session {
            environment: Environment::default(),
            input: Box::new(Cursor::new(input)),
            output: &mut output,
            output_is_terminal: false,
            errors: &mut errors,
            errors_are_terminal: false,
        },
    );
    assert_eq!((status, errors.len()), (0, 0), "seed {seed}");
    String::from_utf8(output).expect("text")
}

/// Whether every character is one that only shows.
fn is_harmless(text: &str) -> bool {
    text.split('\n')
        .all(|line| !line.contains('\t') && text::cleaned(line) == line)
}

#[test]
fn any_table_is_a_rectangle_of_harmless_text() {
    for seed in 0..INPUTS {
        let input = Random(seed).pieces(&TEXTS, 40);
        let table = drawn("table", input, seed);
        assert!(is_harmless(&table), "seed {seed}: {table:?}");
        let mut widths = table.lines().map(text::width);
        let first = widths.next().unwrap_or_default();
        assert!(widths.all(|w| w == first), "seed {seed}:\n{table}");
    }
}

#[test]
fn any_events_end_in_a_harmless_frame() {
    for seed in 0..INPUTS {
        let pieces = if seed % 2 == 0 {
            &EVENTS[..]
        } else {
            &TEXTS[..]
        };
        let input = Random(seed).pieces(pieces, 60);
        let frame = drawn("run", input, seed);
        assert!(is_harmless(&frame), "seed {seed}: {frame:?}");
        assert!(frame.contains("  Done"), "seed {seed}: {frame:?}");
    }
}

#[test]
fn any_choice_is_harmless_and_matches_itself() {
    for seed in 0..INPUTS {
        let input = Random(seed).pieces(&TEXTS, 40);
        for choice in pick::choices(Cursor::new(input)) {
            assert!(!choice.trim().is_empty(), "seed {seed}");
            assert_eq!(text::cleaned(&choice), choice, "seed {seed}");
            assert!(pick::matches(&choice, &choice), "seed {seed}: {choice:?}");
        }
    }
}

#[test]
fn any_colour_variable_gives_a_usable_palette() {
    let digits: [&[u8]; 8] = [b"#", b"0", b"f", b"A8", b"g", b"-", b" ", "é".as_bytes()];
    for seed in 0..INPUTS {
        let value = String::from_utf8(Random(seed).pieces(&digits, 7)).expect("text");
        let variables = [("DOT_UI_ACCENT", value.as_str()), ("DOT_UI_BG", &value)];
        let environment = variables.into_iter().collect();
        for profile in [Profile::Ansi, Profile::Ansi256, Profile::TrueColour] {
            for background in [Background::Dark, Background::Light] {
                let styles = Styles::new(&Palette::load(&environment, background), profile);
                let painted = styles.accent.paint("x");
                assert!(painted.ends_with("mx\x1b[0m"), "seed {seed}: {painted:?}");
            }
        }
    }
}
