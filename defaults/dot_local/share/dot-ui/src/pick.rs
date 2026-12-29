// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A list to choose one line from: type to narrow it down, move, press Enter.

use crate::palette::{Background, Palette, Styles};
use crate::terminal::{self, Profile};
use crate::text::{cleaned, lines, painted};
use petitcarnets::{
    Backend, Cmd, ColorProfile, Environment, Error, Key, Model, Msg, Program, View, quit,
    request_background_color,
};
use std::io::Read;

/// The rows the list takes at least and at most.
const ROWS: (usize, usize) = (3, 20);

/// The rows around the list: header, prompt, help and the line below.
const OTHER_ROWS: usize = 4;

/// How a pick ended.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Outcome {
    /// With this line.
    Chosen(String),
    /// Without one.
    Cancelled,
}

/// The list, what was typed, and where the cursor is.
#[derive(Debug)]
pub struct Picker {
    header: String,
    prompt: String,
    choices: Vec<String>,
    /// The indexes of the choices that match the query.
    matching: Vec<usize>,
    query: String,
    /// Which of `matching` the cursor is on.
    cursor: usize,
    /// The first of `matching` that is shown.
    top: usize,
    height: usize,
    environment: Environment,
    styles: Styles,
    outcome: Option<Outcome>,
}

impl Picker {
    /// A list of `choices` below a header, "" for none, and a prompt, "" for
    /// the usual one.
    #[must_use]
    pub fn new(
        header: String,
        prompt: String,
        choices: Vec<String>,
        environment: Environment,
    ) -> Self {
        let background = terminal::stated_background(&environment);
        Self {
            header,
            prompt: if prompt.is_empty() {
                "›".to_owned()
            } else {
                prompt
            },
            matching: (0..choices.len()).collect(),
            choices,
            query: String::new(),
            cursor: 0,
            top: 0,
            height: 15,
            styles: styles(&environment, background),
            environment,
            outcome: None,
        }
    }

    /// Adds typed or pasted text to the query.
    fn type_text(&mut self, text: &str) {
        self.query += &cleaned(&text.replace(['\r', '\n'], ""));
        self.narrow();
    }

    /// Finds the choices that match, and starts at the first.
    fn narrow(&mut self) {
        self.matching = (0..self.choices.len())
            .filter(|i| matches(&self.choices[*i], &self.query))
            .collect();
        self.cursor = 0;
    }

    /// Does what `key` stands for.
    fn press(&mut self, key: &Key) {
        // Text comes first, however much of it arrives at once: it can look
        // like the name of a key ("up").
        if !key.text.is_empty() {
            self.type_text(&key.text);
        } else if key.matches_any(&["ctrl+c", "esc"]) {
            self.outcome = Some(Outcome::Cancelled);
        } else if key.matches("enter") {
            self.outcome = Some(self.chosen());
        } else if key.matches_any(&["up", "ctrl+p"]) {
            self.cursor = self.cursor.saturating_sub(1);
        } else if key.matches_any(&["down", "ctrl+n"]) {
            self.cursor = (self.cursor + 1).min(self.matching.len().saturating_sub(1));
        } else if key.matches("backspace") && self.query.pop().is_some() {
            self.narrow();
        }
    }

    /// The choice under the cursor; there is none when nothing matches.
    fn chosen(&self) -> Outcome {
        self.matching
            .get(self.cursor)
            .map_or(Outcome::Cancelled, |i| {
                Outcome::Chosen(self.choices[*i].clone())
            })
    }

    /// The rows of the list that fit.
    fn rows(&self) -> usize {
        self.height.saturating_sub(OTHER_ROWS).clamp(ROWS.0, ROWS.1)
    }

    /// Moves the part that is shown to where the cursor is.
    fn scroll(&mut self) {
        let first = (self.cursor + 1).saturating_sub(self.rows());
        self.top = self.top.clamp(first, self.cursor);
    }

    /// The rows of the list that are shown.
    fn list(&self) -> String {
        if self.matching.is_empty() {
            return format!("  {}\n", self.styles.detail.paint("no matches"));
        }
        let row = |(at, choice): (usize, &usize)| {
            let choice = self.choices[*choice].trim();
            if at == self.cursor {
                let marker = self.styles.success.paint("▸");
                format!("  {marker} {}\n", painted(self.styles.strong, choice))
            } else {
                format!("    {}\n", crate::text::without_tabs(choice))
            }
        };
        let shown = self.matching.iter().enumerate();
        shown.skip(self.top).take(self.rows()).map(row).collect()
    }

    /// All of it as text.
    fn frame(&self) -> String {
        let Styles { detail, accent, .. } = self.styles;
        let header = if self.header.is_empty() {
            String::new()
        } else {
            format!("  {}\n", painted(detail, &self.header))
        };
        let help = format!(
            "{}/{} · ↑↓ move · enter select · esc cancel",
            self.matching.len(),
            self.choices.len()
        );
        format!(
            "{header}  {} {}{}\n{}  {}",
            painted(accent, &self.prompt),
            crate::text::without_tabs(&self.query),
            detail.paint("▏"),
            self.list(),
            detail.paint(&help),
        )
    }
}

impl Model for Picker {
    type Msg = ();

    fn init(&mut self) -> Cmd<()> {
        let on = |background| styles(&self.environment, background);
        let depends = on(Background::Dark) != on(Background::Light);
        if depends && terminal::can_answer(&self.environment) {
            request_background_color()
        } else {
            Cmd::none()
        }
    }

    fn update(&mut self, message: Msg<()>) -> Cmd<()> {
        match message {
            Msg::WindowSize(size) => self.height = usize::from(size.height),
            Msg::BackgroundColor(colour) => {
                self.styles = styles(&self.environment, Background::of(colour));
            }
            Msg::Paste(text) => self.type_text(&text),
            Msg::KeyPress(key) => self.press(&key),
            _ => {}
        }
        self.scroll();
        if self.outcome.is_some() {
            quit()
        } else {
            Cmd::none()
        }
    }

    fn view(&self) -> View {
        self.frame().into()
    }
}

/// The styles on this background. The list is always on a terminal.
fn styles(environment: &Environment, background: Background) -> Styles {
    let profile = Profile::detect(true, environment);
    Styles::new(&Palette::load(environment, background), profile)
}

/// Whether the characters of `query` are in `choice` in this order, others
/// between them or not, in any case.
///
/// ```
/// assert!(dot_ui::pick::matches("Épinal-dark", "éak"));
/// assert!(!dot_ui::pick::matches("altai-dark", "kdar"));
/// ```
#[must_use]
pub fn matches(choice: &str, query: &str) -> bool {
    let mut choice = choice.chars().flat_map(char::to_lowercase);
    query
        .chars()
        .flat_map(char::to_lowercase)
        .all(|wanted| choice.any(|c| c == wanted))
}

/// The header and the prompt that `arguments` set, "" for one that is not.
///
/// ```
/// let arguments = ["--header", "Pick a theme"].map(String::from);
/// let titles = dot_ui::pick::titles(&arguments);
/// assert_eq!(titles, ("Pick a theme".into(), String::new()));
/// ```
#[must_use]
pub fn titles(arguments: &[String]) -> (String, String) {
    let (mut header, mut prompt) = (String::new(), String::new());
    let mut arguments = arguments.iter();
    while let Some(argument) = arguments.next() {
        let title = match argument.as_str() {
            "--header" => &mut header,
            "--prompt" => &mut prompt,
            _ => continue,
        };
        if let Some(value) = arguments.next() {
            title.clone_from(value);
        }
    }
    (header, prompt)
}

/// The lines of `input` that are not blank.
pub fn choices(input: impl Read) -> Vec<String> {
    lines(input)
        .filter(|line| !line.trim().is_empty())
        .map(|line| cleaned(&line))
        .collect()
}

/// Shows `picker` on `terminal` and waits for the answer; `None` when there is
/// no terminal, or it fails.
pub fn ask(picker: Picker, terminal: impl Backend) -> Option<Outcome> {
    let program = Program::new(picker)
        // The styles hold no colour that the terminal does not have.
        .with_color_profile(ColorProfile::TrueColor)
        // The script that waits for the answer cannot be continued with it.
        .with_suspend(false);
    match program.run_with(terminal) {
        Ok(picker) => Some(picker.outcome.unwrap_or(Outcome::Cancelled)),
        Err(Error::Interrupted) => Some(Outcome::Cancelled),
        Err(_) => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use petitcarnets::testing::{TestBackend, TestProgram, TestTerminal};
    use petitcarnets::{Input, KeyCode, Rgb};

    fn picker(choices: &[&str]) -> Picker {
        let choices = choices.iter().map(|c| (*c).to_owned()).collect();
        Picker::new(
            String::new(),
            String::new(),
            choices,
            Environment::default(),
        )
    }

    fn shown(choices: &[&str], rows: u16) -> TestProgram<Picker> {
        TestProgram::new(picker(choices), 60, rows)
    }

    const UP: Key = Key::new(KeyCode::Up);
    const DOWN: Key = Key::new(KeyCode::Down);
    const ENTER: Key = Key::new(KeyCode::Enter);
    const BACKSPACE: Key = Key::new(KeyCode::Backspace);

    #[test]
    fn a_query_matches_its_characters_in_order() {
        for (choice, query, want) in [
            ("altai-dark", "", true),
            ("altai-dark", "adk", true),
            ("altai-dark", "ALT", true),
            ("altai-dark", "zzz", false),
            ("altai-dark", "kdar", false),
            ("altai-dark", "aaaa", false),
            ("Épinal", "é", true),
            ("日本語", "本", true),
            ("日本語", "語本", false),
            ("Straße", "straße", true),
            ("İzmir", "İ", true),
        ] {
            assert_eq!(matches(choice, query), want, "{query} in {choice}");
        }
    }

    #[test]
    fn the_list_shows_header_prompt_rows_and_help() {
        let choices = ["one", "  two  "].map(String::from).to_vec();
        let picker = Picker::new(
            "Pick one".into(),
            "N >".into(),
            choices,
            Environment::default(),
        );
        let list = TestProgram::new(picker, 60, 20);
        assert_eq!(
            list.screen().text(),
            "  Pick one\n  N > ▏\n  ▸ one\n    two\n  2/2 · ↑↓ move · enter select · esc cancel"
        );
    }

    #[test]
    fn a_list_without_titles_has_the_usual_prompt() {
        let mut list = shown(&["one"], 20);
        assert!(list.screen().text().starts_with("  › ▏\n  ▸ one\n  1/1"));
        list.type_text("zz");
        assert!(
            list.screen()
                .text()
                .starts_with("  › zz▏\n  no matches\n  0/1")
        );
    }

    /// What each key leaves behind in the list a, ab, b: the query, the row of
    /// the cursor, and the outcome.
    #[test]
    fn each_key_does_what_it_stands_for() {
        let chosen = |line: &str| Some(Outcome::Chosen(line.to_owned()));
        let cancelled = || Some(Outcome::Cancelled);
        for (query, row, key, want) in [
            ("", 1, UP, ("", 0, None)),
            ("", 0, UP, ("", 0, None)),
            ("", 1, Key::ctrl('p'), ("", 0, None)),
            ("", 1, DOWN, ("", 2, None)),
            ("", 2, DOWN, ("", 2, None)),
            ("", 1, Key::ctrl('n'), ("", 2, None)),
            ("z", 0, DOWN, ("z", 0, None)),
            ("", 1, ENTER, ("", 1, chosen("ab"))),
            ("b", 1, ENTER, ("b", 1, chosen("b"))),
            ("z", 0, ENTER, ("z", 0, cancelled())),
            ("a", 1, Key::new(KeyCode::Esc), ("a", 1, cancelled())),
            ("", 2, Key::ctrl('c'), ("", 2, cancelled())),
            ("a", 1, Key::char('b'), ("ab", 0, None)),
            ("a", 1, Key::char(' '), ("a ", 0, None)),
            ("", 1, Key::char('u').with_text("up"), ("up", 0, None)),
            ("a", 1, Key::new(KeyCode::Home), ("a", 1, None)),
            ("ab", 0, BACKSPACE, ("a", 0, None)),
            ("aé", 0, BACKSPACE, ("a", 0, None)),
            ("", 2, BACKSPACE, ("", 2, None)),
        ] {
            let mut picker = picker(&["a", "ab", "b"]);
            picker.type_text(query);
            picker.cursor = row;
            let ends = !picker.update(Msg::KeyPress(key.clone())).is_none();
            let got = (picker.query.as_str(), picker.cursor, picker.outcome.clone());
            assert_eq!(got, want, "{key} after {query:?} on row {row}");
            assert_eq!(ends, picker.outcome.is_some(), "{key}");
        }
    }

    #[test]
    fn a_shorter_query_brings_every_choice_back() {
        let all = ["altai-dark", "berlin-dark", "bloom-dark", "canary-light"];
        let mut list = shown(&all, 20);
        let first = list.screen().text();
        list.type_text("bl");
        assert!(list.screen().text().contains("2/4"));
        list.press(BACKSPACE);
        list.press(BACKSPACE);
        assert_eq!(list.screen().text(), first);
    }

    #[test]
    fn pasted_text_is_one_harmless_line() {
        let mut list = shown(&["ab"], 20);
        list.input(Input::Paste("a\r\nb\u{202E}".into()));
        assert_eq!(list.model().query, "ab\u{FFFD}");
    }

    #[test]
    fn a_long_list_follows_the_cursor() {
        let mut list = shown(&["a", "b", "c", "d", "e", "f"], 7);
        let rows = |list: &TestProgram<Picker>| {
            let text = list.screen().text();
            let rows: Vec<&str> = text.lines().skip(1).map(str::trim).collect();
            rows[..rows.len() - 1].join(" ")
        };
        assert_eq!(rows(&list), "▸ a b c");
        for _ in 0..4 {
            list.press(DOWN);
        }
        assert_eq!(rows(&list), "c d ▸ e");
        for _ in 0..3 {
            list.press(UP);
        }
        assert_eq!(rows(&list), "▸ b c d");
        list.resize(60, 24);
        assert_eq!(rows(&list), "▸ b c d e f");
    }

    #[test]
    fn a_window_of_any_height_shows_3_to_20_rows() {
        for (height, want) in [(0, 3), (7, 3), (8, 4), (15, 11), (24, 20), (100, 20)] {
            let mut picker = picker(&["a"]);
            picker.height = height;
            assert_eq!(picker.rows(), want, "{height}");
        }
    }

    #[test]
    fn a_light_terminal_gets_the_light_colours() {
        let environment: Environment = [("TERM", "xterm-kitty")].into_iter().collect();
        let picker = Picker::new(String::new(), String::new(), vec!["a".into()], environment);
        let dark = picker.styles;
        let program = Program::new(picker).with_color_profile(ColorProfile::TrueColor);
        let mut list = TestProgram::with_terminal(program, TestTerminal::new(60, 9));
        assert!(list.output().windows(5).any(|w| w == b"]11;?"), "it asks");
        list.input(Input::BackgroundColor(Rgb::new(255, 255, 255)));
        let light = list.model().styles;
        assert_ne!(light, dark);
        assert!(String::from_utf8_lossy(list.output()).contains(&light.success.paint("▸")[..12]));
    }

    #[test]
    fn a_terminal_without_colours_is_not_asked_for_them() {
        let list = shown(&["a"], 9);
        assert!(!list.output().windows(5).any(|w| w == b"]11;?"));
    }

    #[test]
    fn blank_lines_are_no_choices() {
        let read = choices(&b"a\n\n  \n b \nc\x1b[2J\n"[..]);
        assert_eq!(read, ["a", " b ", "c\u{FFFD}[2J"]);
    }

    #[test]
    fn unknown_and_unfinished_flags_are_ignored() {
        let titles = |arguments: &[&str]| {
            let arguments: Vec<String> = arguments.iter().map(|a| (*a).to_owned()).collect();
            let (header, prompt) = titles(&arguments);
            format!("{header}|{prompt}")
        };
        assert_eq!(titles(&["--header", "H", "--prompt", "P"]), "H|P");
        assert_eq!(titles(&["--header", "H", "x", "--header", "I"]), "I|");
        assert_eq!(titles(&["--bogus", "--prompt", "--header"]), "|--header");
        assert_eq!(titles(&["--prompt"]), "|");
    }

    #[test]
    fn the_answer_is_what_the_user_did() {
        let answer = |terminal| ask(picker(&["altai-dark", "berlin-dark", "light"]), terminal);
        let terminal = || TestBackend::new(60, 20);
        let chosen = Some(Outcome::Chosen("berlin-dark".into()));
        assert_eq!(answer(terminal().bytes(b"dark\x0e\r")), chosen);
        assert_eq!(answer(terminal().bytes(b"\x03")), Some(Outcome::Cancelled));
        for signal in [Input::Interrupt, Input::Terminate] {
            assert_eq!(
                answer(terminal().inputs([signal])),
                Some(Outcome::Cancelled)
            );
        }
    }
}
