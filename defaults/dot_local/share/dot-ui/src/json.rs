// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! JSON as a tree, for the events of [`crate::event`].
//!
//! The same parser as in `dot-ai-tui`, without what only that one needs: each
//! program is compiled alone, from its own folder.
//!
//! ```
//! use dot_ui::json::Value;
//!
//! let read = Value::parse(r#"{"cur":3}"#).unwrap();
//! assert_eq!(read, Value::Object(vec![("cur".into(), Value::Number("3".into()))]));
//! ```

/// Nesting beyond this is refused: the parser calls itself.
pub const MAX_DEPTH: usize = 128;

/// One JSON value. A number keeps the text it was written with, so that none
/// loses a digit.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Value {
    /// `null`.
    Null,
    /// `true` or `false`.
    Bool(bool),
    /// A number, as written.
    Number(String),
    /// A string.
    String(String),
    /// An array.
    Array(Vec<Value>),
    /// An object, in the order it was written.
    Object(Vec<(String, Value)>),
}

impl Value {
    /// Reads one document; `None` when it is not JSON or nests too deep.
    #[must_use]
    pub fn parse(text: &str) -> Option<Self> {
        let mut p = Parser {
            s: text.as_bytes(),
            text,
            i: 0,
        };
        let v = p.value(0)?;
        p.space();
        (p.i == p.s.len()).then_some(v)
    }
}

struct Parser<'a> {
    s: &'a [u8],
    text: &'a str,
    i: usize,
}

impl Parser<'_> {
    fn space(&mut self) {
        while matches!(self.s.get(self.i), Some(b' ' | b'\t' | b'\n' | b'\r')) {
            self.i += 1;
        }
    }

    fn eat(&mut self, b: u8) -> Option<()> {
        self.space();
        (self.s.get(self.i) == Some(&b)).then(|| self.i += 1)
    }

    fn word(&mut self, w: &str, v: Value) -> Option<Value> {
        self.s[self.i..].starts_with(w.as_bytes()).then(|| {
            self.i += w.len();
            v
        })
    }

    fn value(&mut self, depth: usize) -> Option<Value> {
        self.space();
        if depth > MAX_DEPTH {
            return None;
        }
        match self.s.get(self.i)? {
            b'n' => self.word("null", Value::Null),
            b't' => self.word("true", Value::Bool(true)),
            b'f' => self.word("false", Value::Bool(false)),
            b'"' => self.string().map(Value::String),
            b'[' => self.array(depth),
            b'{' => self.object(depth),
            _ => self.number(),
        }
    }

    fn array(&mut self, depth: usize) -> Option<Value> {
        self.i += 1;
        let mut out = Vec::new();
        if self.eat(b']').is_some() {
            return Some(Value::Array(out));
        }
        loop {
            out.push(self.value(depth + 1)?);
            if self.eat(b']').is_some() {
                return Some(Value::Array(out));
            }
            self.eat(b',')?;
        }
    }

    fn object(&mut self, depth: usize) -> Option<Value> {
        self.i += 1;
        let mut out = Vec::new();
        if self.eat(b'}').is_some() {
            return Some(Value::Object(out));
        }
        loop {
            self.space();
            let key = self.string()?;
            self.eat(b':')?;
            out.push((key, self.value(depth + 1)?));
            if self.eat(b'}').is_some() {
                return Some(Value::Object(out));
            }
            self.eat(b',')?;
        }
    }

    fn digits(&mut self) -> Option<()> {
        let from = self.i;
        while matches!(self.s.get(self.i), Some(b'0'..=b'9')) {
            self.i += 1;
        }
        (self.i > from).then_some(())
    }

    fn number(&mut self) -> Option<Value> {
        let from = self.i;
        if self.s.get(self.i) == Some(&b'-') {
            self.i += 1;
        }
        if self.s.get(self.i) == Some(&b'0') {
            self.i += 1;
        } else {
            self.digits()?;
        }
        if self.s.get(self.i) == Some(&b'.') {
            self.i += 1;
            self.digits()?;
        }
        if matches!(self.s.get(self.i), Some(b'e' | b'E')) {
            self.i += 1;
            if matches!(self.s.get(self.i), Some(b'+' | b'-')) {
                self.i += 1;
            }
            self.digits()?;
        }
        Some(Value::Number(self.text[from..self.i].to_owned()))
    }

    fn string(&mut self) -> Option<String> {
        if self.s.get(self.i) != Some(&b'"') {
            return None;
        }
        self.i += 1;
        let mut out = String::new();
        loop {
            let from = self.i;
            while !matches!(self.s.get(self.i)?, b'"' | b'\\' | 0..=0x1f) {
                self.i += 1;
            }
            out.push_str(&self.text[from..self.i]);
            let stop = self.s[self.i];
            self.i += 1;
            match stop {
                b'"' => return Some(out),
                b'\\' => out.push(self.escape()?),
                _ => return None,
            }
        }
    }

    fn escape(&mut self) -> Option<char> {
        let c = *self.s.get(self.i)?;
        self.i += 1;
        Some(match c {
            b'"' | b'\\' | b'/' => char::from(c),
            b'b' => '\u{8}',
            b'f' => '\u{c}',
            b'n' => '\n',
            b'r' => '\r',
            b't' => '\t',
            b'u' => return self.unicode(),
            _ => return None,
        })
    }

    fn hex(&mut self) -> Option<u32> {
        let h = self.s.get(self.i..self.i + 4)?;
        self.i += 4;
        h.iter()
            .try_fold(0, |n, b| Some(n * 16 + char::from(*b).to_digit(16)?))
    }

    /// A `\u` escape. Half of a pair alone is no character: it is replaced.
    fn unicode(&mut self) -> Option<char> {
        let high = self.hex()?;
        if (0xD800..0xDC00).contains(&high) && self.s[self.i..].starts_with(b"\\u") {
            let back = self.i;
            self.i += 2;
            let low = self.hex()?;
            if (0xDC00..0xE000).contains(&low) {
                return char::from_u32(0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00));
            }
            self.i = back;
        }
        Some(char::from_u32(high).unwrap_or(char::REPLACEMENT_CHARACTER))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn string(text: &str) -> Value {
        Value::String(text.to_owned())
    }

    fn number(text: &str) -> Value {
        Value::Number(text.to_owned())
    }

    #[test]
    fn each_kind_of_json_value_is_read() {
        for (text, want) in [
            ("null", Value::Null),
            (" true ", Value::Bool(true)),
            ("false", Value::Bool(false)),
            ("-2.5e+3", number("-2.5e+3")),
            ("12345678901234567890", number("12345678901234567890")),
            ("[]", Value::Array(Vec::new())),
            ("{}", Value::Object(Vec::new())),
            (
                r#"[1 , {"a": [0], "a": null}]"#,
                Value::Array(vec![
                    number("1"),
                    Value::Object(vec![
                        ("a".into(), Value::Array(vec![number("0")])),
                        ("a".into(), Value::Null),
                    ]),
                ]),
            ),
        ] {
            assert_eq!(Value::parse(text), Some(want), "{text}");
        }
    }

    #[test]
    fn json_escapes_become_their_characters() {
        for (text, want) in [
            (
                r#""\u00e9\ud83d\ude00\b\f\/\r\t\n\"\\""#,
                "é😀\u{8}\u{c}/\r\t\n\"\\",
            ),
            (r#""\ud83dx""#, "\u{FFFD}x"),
            (r#""\ud83d\u0041""#, "\u{FFFD}A"),
        ] {
            assert_eq!(Value::parse(text), Some(string(want)), "{text}");
        }
    }

    #[test]
    fn broken_json_gives_no_value() {
        for text in [
            "",
            " ",
            "nul",
            "[1,]",
            "[1 2]",
            "{a:1}",
            r#"{"a" 1}"#,
            r#"{"a":1,}"#,
            "\"a",
            "\"\n\"",
            r#""\x""#,
            r#""\u12""#,
            r#""\u12"#,
            "01",
            "1.",
            "-",
            "1e",
            "[",
            "{",
            "1 1",
            r#"{"a":"#,
        ] {
            assert_eq!(Value::parse(text), None, "{text}");
        }
    }

    #[test]
    fn json_nested_too_deep_is_not_followed() {
        assert!(Value::parse(&("[".repeat(100) + &"]".repeat(100))).is_some());
        assert!(Value::parse(&"[".repeat(1_000_000)).is_none());
        for (open, close) in [("[", "]"), (r#"{"a":"#, "}")] {
            let nested = |n: usize| open.repeat(n) + "1" + &close.repeat(n);
            assert!(Value::parse(&nested(MAX_DEPTH)).is_some());
            assert!(Value::parse(&nested(MAX_DEPTH + 1)).is_none());
        }
    }
}
