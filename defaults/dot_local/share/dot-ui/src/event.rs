// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The events `run` reads: one JSON object a line.
//!
//! ```json
//! {"t":"header","title":"dot theme","subtitle":"pulse"}
//! {"t":"step","id":"ghostty","label":"Ghostty","state":"run","detail":"reloading"}
//! {"t":"step","id":"ghostty","state":"ok","detail":"reloaded"}
//! {"t":"progress","cur":3,"total":12}
//! {"t":"wait","label":"refreshing all Spaces"}
//! {"t":"done","elapsed_ms":1618,"summary":"reloaded the desktop"}
//! ```

use crate::json::Value;
use crate::text::cleaned;

/// Something that happened in the script.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Event {
    /// `header`: what runs.
    Header {
        /// The name of it.
        title: String,
        /// More about it, or "".
        subtitle: String,
    },
    /// `step`: a new step, or news of one with the same id.
    Step(StepNews),
    /// `progress`: how far it is.
    Progress {
        /// How many are done.
        current: i64,
        /// Of how many; 0 when that is not known.
        total: i64,
    },
    /// `wait`: something without an end in sight.
    Wait(String),
    /// `done`: the end.
    Done(Ending),
}

/// What a `step` event says; "" is nothing new.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct StepNews {
    /// Which step.
    pub id: String,
    /// What it is called.
    pub label: String,
    /// `run`, `ok`, `skip`, `fail`, `warn`, or `na` for one to hide.
    pub state: String,
    /// More about it.
    pub detail: String,
}

/// What a `done` event says.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Ending {
    /// What was done, or "".
    pub summary: String,
    /// How long it took; 0 when that is not known.
    pub milliseconds: i64,
}

impl Event {
    /// Reads one line. `None` for a blank one, one that is no such JSON, or an
    /// event of another kind.
    ///
    /// ```
    /// use dot_ui::event::Event;
    ///
    /// let event = Event::parse(r#"{"t":"wait","label":"reloading"}"#);
    /// assert_eq!(event, Some(Event::Wait("reloading".into())));
    /// ```
    #[must_use]
    pub fn parse(line: &str) -> Option<Self> {
        let Value::Object(members) = Value::parse(line.trim())? else {
            return None;
        };
        // Each field is read, whatever the kind: an event with a wrong one
        // comes from something other than `dot`.
        let text = |name| text(&members, name);
        let number = |name| number(&members, name);
        let (kind, title, subtitle) = (text("t")?, text("title")?, text("subtitle")?);
        let news = StepNews {
            id: text("id")?,
            label: text("label")?,
            state: text("state")?,
            detail: text("detail")?,
        };
        let (current, total) = (number("cur")?, number("total")?);
        let ending = Ending {
            summary: text("summary")?,
            milliseconds: number("elapsed_ms")?,
        };
        match kind.as_str() {
            "header" => Some(Self::Header { title, subtitle }),
            "step" => Some(Self::Step(news)),
            "progress" => Some(Self::Progress { current, total }),
            "wait" => Some(Self::Wait(news.label)),
            "done" => Some(Self::Done(ending)),
            _ => None,
        }
    }
}

type Members = [(String, Value)];

/// The values of the field `name` that are not `null`.
fn values<'a>(members: &'a Members, name: &str) -> impl Iterator<Item = &'a Value> {
    members
        .iter()
        .filter(move |(key, value)| key.eq_ignore_ascii_case(name) && *value != Value::Null)
        .map(|(_, value)| value)
}

/// The text of a field, harmless, "" when it is not there; `None` when it is
/// no text.
fn text(members: &Members, name: &str) -> Option<String> {
    values(members, name).try_fold(String::new(), |_, value| match value {
        Value::String(text) => Some(cleaned(text)),
        _ => None,
    })
}

/// The whole number of a field, 0 when it is not there; `None` when it is
/// none.
fn number(members: &Members, name: &str) -> Option<i64> {
    values(members, name).try_fold(0, |_, value| match value {
        Value::Number(digits) => digits.parse().ok(),
        _ => None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_step_event_holds_its_fields() {
        let line = r#" {"t":"step","id":"x","label":"X","state":"ok","detail":"done"} "#;
        let news = StepNews {
            id: "x".into(),
            label: "X".into(),
            state: "ok".into(),
            detail: "done".into(),
        };
        assert_eq!(Event::parse(line), Some(Event::Step(news)));
    }

    #[test]
    fn field_names_match_in_any_case_and_the_last_counts() {
        let line = r#"{"T":"progress","Cur":1,"CUR":2,"cur":null,"total":-3,"more":[1]}"#;
        let progress = Event::Progress {
            current: 2,
            total: -3,
        };
        assert_eq!(Event::parse(line), Some(progress));
    }

    #[test]
    fn a_line_that_is_no_event_is_left_out() {
        for line in [
            "",
            "   ",
            "{not json",
            "null",
            "[]",
            "{}",
            r#"{"t":"bogus"}"#,
            r#"{"t":1}"#,
            r#"{"t":"wait","label":["a"]}"#,
            r#"{"t":"wait","label":"a","cur":"1"}"#,
            r#"{"t":"progress","cur":1.0}"#,
            r#"{"t":"progress","cur":9223372036854775808}"#,
        ] {
            assert_eq!(Event::parse(line), None, "{line}");
        }
    }

    #[test]
    fn escape_sequences_in_an_event_are_made_harmless() {
        let line = r#"{"t":"header","title":"a\u001b[2Jb","subtitle":"\u202e"}"#;
        let header = Event::Header {
            title: "a\u{FFFD}[2Jb".into(),
            subtitle: "\u{FFFD}".into(),
        };
        assert_eq!(Event::parse(line), Some(header));
    }
}
