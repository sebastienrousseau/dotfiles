// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! JSON as a tree: what the agents send and what the threads are kept in.
//!
//! ```
//! use dot_ai::json::Value;
//!
//! let v = Value::parse(r#"{"a":[1,{"b":"x"}]}"#).unwrap();
//! assert_eq!(v.at("a.1.b").as_str(), "x");
//! assert_eq!(v.at("not.there").as_str(), "");
//! assert_eq!(v.to_string(), r#"{"a":[1,{"b":"x"}]}"#);
//! ```

use std::fmt::{self, Write as _};

/// Nesting beyond this is refused: the parser calls itself.
pub const MAX_DEPTH: usize = 128;

/// One JSON value. A number keeps the text it was written with, so that none
/// loses a digit.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub enum Value {
    /// `null`, and the answer for what is not there.
    #[default]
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

static NULL: Value = Value::Null;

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

    /// An object of these members.
    #[must_use]
    pub fn object<const N: usize>(members: [(&str, Self); N]) -> Self {
        Self::Object(
            members
                .into_iter()
                .map(|(k, v)| (k.to_owned(), v))
                .collect(),
        )
    }

    /// The member `key`, or `Null`.
    #[must_use]
    pub fn get(&self, key: &str) -> &Self {
        match self {
            Self::Object(m) => m.iter().find(|(k, _)| k == key).map_or(&NULL, |(_, v)| v),
            Self::Array(a) => key
                .parse::<usize>()
                .ok()
                .and_then(|i| a.get(i))
                .unwrap_or(&NULL),
            _ => &NULL,
        }
    }

    /// The value at `path`, its keys and indexes with dots between; or `Null`.
    #[must_use]
    pub fn at(&self, path: &str) -> &Self {
        path.split('.').fold(self, Self::get)
    }

    /// The string, or "" when it is none.
    #[must_use]
    pub fn as_str(&self) -> &str {
        if let Self::String(s) = self { s } else { "" }
    }

    /// The number, or `None`.
    #[must_use]
    pub fn as_f64(&self) -> Option<f64> {
        if let Self::Number(n) = self {
            n.parse().ok()
        } else {
            None
        }
    }

    /// The number as a whole one that is not negative, or `None`.
    #[must_use]
    pub fn as_u64(&self) -> Option<u64> {
        if let Self::Number(n) = self {
            n.parse().ok()
        } else {
            None
        }
    }

    /// Whether it is `true`.
    #[must_use]
    pub fn is_true(&self) -> bool {
        *self == Self::Bool(true)
    }

    /// Whether it is `null` or not there.
    #[must_use]
    pub fn is_null(&self) -> bool {
        *self == Self::Null
    }

    /// The items of an array, or none.
    #[must_use]
    pub fn items(&self) -> &[Self] {
        if let Self::Array(a) = self { a } else { &[] }
    }

    /// The members of an object, or none.
    #[must_use]
    pub fn members(&self) -> &[(String, Self)] {
        if let Self::Object(m) = self { m } else { &[] }
    }
}

impl From<&str> for Value {
    fn from(s: &str) -> Self {
        Self::String(s.to_owned())
    }
}

impl From<String> for Value {
    fn from(s: String) -> Self {
        Self::String(s)
    }
}

impl From<bool> for Value {
    fn from(b: bool) -> Self {
        Self::Bool(b)
    }
}

impl From<u64> for Value {
    fn from(n: u64) -> Self {
        Self::Number(n.to_string())
    }
}

impl fmt::Display for Value {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Null => f.write_str("null"),
            Self::Bool(b) => write!(f, "{b}"),
            Self::Number(n) => f.write_str(n),
            Self::String(s) => write_string(f, s),
            Self::Array(a) => write_list(f, ['[', ']'], a, |f, v| write!(f, "{v}")),
            Self::Object(m) => write_list(f, ['{', '}'], m, |f, (k, v)| {
                write_string(f, k)?;
                write!(f, ":{v}")
            }),
        }
    }
}

/// Writes each of `list` with `write_one`, between `ends` and with commas.
fn write_list<T>(
    f: &mut fmt::Formatter<'_>,
    ends: [char; 2],
    list: &[T],
    write_one: impl Fn(&mut fmt::Formatter<'_>, &T) -> fmt::Result,
) -> fmt::Result {
    f.write_char(ends[0])?;
    for (i, one) in list.iter().enumerate() {
        if i > 0 {
            f.write_char(',')?;
        }
        write_one(f, one)?;
    }
    f.write_char(ends[1])
}

fn write_string(f: &mut fmt::Formatter<'_>, s: &str) -> fmt::Result {
    f.write_str("\"")?;
    for c in s.chars() {
        match c {
            '"' => f.write_str("\\\"")?,
            '\\' => f.write_str("\\\\")?,
            '\n' => f.write_str("\\n")?,
            '\r' => f.write_str("\\r")?,
            '\t' => f.write_str("\\t")?,
            c if u32::from(c) < 0x20 => write!(f, "\\u{:04x}", u32::from(c))?,
            c => write!(f, "{c}")?,
        }
    }
    f.write_str("\"")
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

    /// A `\u` escape. Half of a pair alone is no character: it is replaced, as
    /// agents do send one when they cut a text.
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

    #[test]
    fn what_is_read_is_written() {
        for s in [
            "null",
            "true",
            "[]",
            "{}",
            "[1,-2.5e+3,0]",
            r#"{"a":{"b":[false,"é\n\t\"\\"]}}"#,
            r#""\u0001""#,
            "12345678901234567890",
        ] {
            assert_eq!(Value::parse(s).unwrap().to_string(), s);
        }
    }

    #[test]
    fn what_is_no_json_is_refused() {
        for s in [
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
            "01",
            "1.",
            "-",
            "1e",
            "[",
            "{",
            "1 1",
            r#"{"a":"#,
        ] {
            assert_eq!(Value::parse(s), None, "{s}");
        }
    }

    #[test]
    fn deep_nesting_is_refused_and_not_followed() {
        let nested = |depth: usize| "[".repeat(depth) + "1" + &"]".repeat(depth);
        assert!(Value::parse(&nested(MAX_DEPTH)).is_some());
        assert!(Value::parse(&nested(MAX_DEPTH + 1)).is_none());
        let objects = |depth: usize| r#"{"a":"#.repeat(depth) + "1" + &"}".repeat(depth);
        assert!(Value::parse(&objects(MAX_DEPTH)).is_some());
        assert!(Value::parse(&objects(MAX_DEPTH + 1)).is_none());
        assert!(Value::parse(&("[".repeat(100) + &"]".repeat(100))).is_some());
        assert!(Value::parse(&"[".repeat(1_000_000)).is_none());
    }

    #[test]
    fn escapes_are_read_as_the_characters_they_mean() {
        let read = |s| Value::parse(s).unwrap().as_str().to_owned();
        assert_eq!(
            read(r#""\u00e9\ud83d\ude00\b\f\/\r\t""#),
            "é😀\u{8}\u{c}/\r\t"
        );
        assert_eq!(read(r#""\ud83dx""#), "\u{FFFD}x");
        assert_eq!(read(r#""\ud83d\u0041""#), "\u{FFFD}A");
    }

    #[test]
    fn what_is_not_there_is_null() {
        let v = Value::parse(r#"{"a":[10,true,"s"],"n":-1}"#).unwrap();
        assert_eq!(v.at("a.0").as_u64(), Some(10));
        assert_eq!(v.at("n").as_u64(), None);
        assert_eq!(v.at("n").as_f64(), Some(-1.0));
        assert!(v.at("a.1").is_true());
        assert!(v.at("a.9").is_null() && v.at("a.x").is_null() && v.at("a.2.b").is_null());
        assert_eq!((v.get("a").items().len(), v.members().len()), (3, 2));
        assert!(v.items().is_empty() && v.get("a").members().is_empty());
        assert_eq!((v.at("a.1").as_f64(), v.at("a.2").as_u64()), (None, None));
    }

    #[test]
    fn made_by_hand() {
        let v = Value::object([
            ("s", "x".into()),
            ("o", String::from("y").into()),
            ("b", true.into()),
            ("n", 7_u64.into()),
        ]);
        assert_eq!(v.to_string(), r#"{"s":"x","o":"y","b":true,"n":7}"#);
    }
}
