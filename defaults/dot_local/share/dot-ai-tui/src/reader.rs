// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Reads JSON where it lies, without building a tree: a transcript has
//! hundreds of megabytes of prompts and replies around the few numbers that
//! are wanted, and those are stepped over, not copied.
//!
//! What is accepted is what Go's `encoding/json` accepts, which wrote and read
//! these files before: names match in any case, `null` leaves a value as it
//! was, and bytes that are no UTF-8 become U+FFFD. A value of another type
//! than the one asked for ends the reading.

use crate::sanitise::text_of;
use crate::search::{self, is};
use std::borrow::Cow;

/// Deeper nesting is refused, as Go refuses it.
const MAX_DEPTH: usize = 10_000;

/// A document, and how far it has been read.
#[derive(Debug, Clone)]
pub struct Reader<'a> {
    text: &'a [u8],
    at: usize,
    /// The arrays and objects being read, each by its closing bracket.
    open: Vec<u8>,
}

impl<'a> Reader<'a> {
    /// A reader at the start of `text`.
    #[must_use]
    pub fn new(text: &'a [u8]) -> Self {
        Self {
            text,
            at: 0,
            open: Vec::new(),
        }
    }

    /// Reads all of `text` as one object, each member by `visit`; whether it
    /// was an object, whole and with nothing behind it.
    pub fn document(text: &'a [u8], visit: impl FnMut(&mut Self, &str) -> Option<()>) -> bool {
        let mut r = Self::new(text);
        r.members(visit).is_some() && r.peek().is_none() && r.at == text.len()
    }

    /// The next byte that is no space.
    fn peek(&mut self) -> Option<u8> {
        while let Some(b' ' | b'\t' | b'\n' | b'\r') = self.text.get(self.at) {
            self.at += 1;
        }
        self.text.get(self.at).copied()
    }

    fn word(&mut self, word: &str) -> Option<()> {
        let there = self.text[self.at..].starts_with(word.as_bytes());
        there.then(|| self.at += word.len())
    }

    /// Steps over `null`, when that is what comes next.
    fn null(&mut self) -> bool {
        self.peek() == Some(b'n') && self.word("null").is_some()
    }

    fn enter(&mut self, close: u8) -> Option<()> {
        self.at += 1;
        self.open.push(close);
        (self.open.len() <= MAX_DEPTH).then_some(())
    }

    /// Ends the innermost array or object if its bracket comes next.
    fn leave(&mut self) -> bool {
        let ends = self.peek().is_some_and(|b| self.open.last() == Some(&b));
        if ends {
            self.at += 1;
            self.open.pop();
        }
        ends
    }

    /// After a value: `true` when the array or object ended, `false` when a
    /// comma says that more comes.
    fn ends(&mut self) -> Option<bool> {
        if self.leave() {
            return Some(true);
        }
        (self.peek() == Some(b',')).then(|| self.at += 1)?;
        Some(false)
    }

    fn colon(&mut self) -> Option<()> {
        (self.peek() == Some(b':')).then(|| self.at += 1)
    }

    /// Reads an object, each member by `visit`, which must read its value.
    /// `Some(false)` when it is `null`; `None` when it is something else.
    pub fn members(
        &mut self,
        mut visit: impl FnMut(&mut Self, &str) -> Option<()>,
    ) -> Option<bool> {
        if self.null() {
            return Some(false);
        }
        (self.peek() == Some(b'{')).then(|| self.enter(b'}'))??;
        if self.leave() {
            return Some(true);
        }
        loop {
            let name = self.quoted()?;
            self.colon()?;
            visit(self, &name)?;
            if self.ends()? {
                return Some(true);
            }
        }
    }

    /// Reads an array, each item by `visit`, which must read it.
    pub fn items(&mut self, mut visit: impl FnMut(&mut Self) -> Option<()>) -> Option<()> {
        if self.null() {
            return Some(());
        }
        (self.peek() == Some(b'[')).then(|| self.enter(b']'))??;
        if self.leave() {
            return Some(());
        }
        loop {
            visit(self)?;
            if self.ends()? {
                return Some(());
            }
        }
    }

    /// Steps over one value, whatever it is, and gives its text.
    pub fn skip(&mut self) -> Option<&'a [u8]> {
        self.peek()?;
        let (from, floor) = (self.at, self.open.len());
        loop {
            let more = match self.peek()? {
                b'{' => self.step_in(b'}')?,
                b'[' => self.step_in(b']')?,
                _ => self.skip_plain().map(|()| false)?,
            };
            if !more && !self.follow(floor)? {
                return Some(&self.text[from..self.at]);
            }
        }
    }

    /// Goes into an array or object; `true` when a value comes next.
    fn step_in(&mut self, close: u8) -> Option<bool> {
        self.enter(close)?;
        if self.leave() {
            return Some(false);
        }
        if close == b'}' {
            self.skip_name()?;
        }
        Some(true)
    }

    fn skip_name(&mut self) -> Option<()> {
        self.skip_string()?;
        self.colon()
    }

    /// After a value: closes what ends here, down to `floor`; `true` when
    /// another value comes.
    fn follow(&mut self, floor: usize) -> Option<bool> {
        while self.open.len() > floor {
            if !self.ends()? {
                if self.open.last() == Some(&b'}') {
                    self.skip_name()?;
                }
                return Some(true);
            }
        }
        Some(false)
    }

    /// Steps over a value that holds no other.
    fn skip_plain(&mut self) -> Option<()> {
        match self.peek()? {
            b'"' => self.skip_string().map(|_| ()),
            b't' => self.word("true"),
            b'f' => self.word("false"),
            b'n' => self.word("null"),
            _ => self.number().map(|_| ()),
        }
    }

    fn digits(&mut self) -> Option<()> {
        let rest = &self.text[self.at..];
        let n = rest.iter().take_while(|b| b.is_ascii_digit()).count();
        self.at += n;
        (n > 0).then_some(())
    }

    /// Whether the next byte is one of `these`, which is then read.
    fn take(&mut self, these: &[u8]) -> bool {
        let is_one = self.text.get(self.at).is_some_and(|b| these.contains(b));
        self.at += usize::from(is_one);
        is_one
    }

    fn number(&mut self) -> Option<&'a [u8]> {
        self.peek()?;
        let from = self.at;
        self.take(b"-");
        if !self.take(b"0") {
            self.digits()?;
        }
        if self.take(b".") {
            self.digits()?;
        }
        if self.take(b"eE") {
            self.take(b"+-");
            self.digits()?;
        }
        Some(&self.text[from..self.at])
    }

    /// A number, parsed.
    fn parsed<N: std::str::FromStr>(&mut self) -> Option<N> {
        std::str::from_utf8(self.number()?).ok()?.parse().ok()
    }

    /// A whole number, if it is not `null`; one with a fraction, an exponent
    /// or too many digits is of another type.
    pub fn integer_into(&mut self, to: &mut i64) -> Option<()> {
        if !self.null() {
            *to = self.parsed()?;
        }
        Some(())
    }

    /// A number, if it is not `null`, and whether there was one; one too large
    /// to hold is refused.
    pub fn float_into(&mut self, to: &mut f64) -> Option<bool> {
        if self.null() {
            return Some(false);
        }
        *to = self.parsed().filter(|n: &f64| n.is_finite())?;
        Some(true)
    }

    /// `true` or `false`, if it is not `null`.
    pub fn bool_into(&mut self, to: &mut bool) -> Option<()> {
        match self.peek()? {
            b't' => self.word("true").map(|()| *to = true),
            b'f' => self.word("false").map(|()| *to = false),
            _ => self.word("null"),
        }
    }

    /// A string; "" for `null`.
    pub fn string(&mut self) -> Option<Cow<'a, str>> {
        if self.null() {
            return Some(Cow::Borrowed(""));
        }
        self.quoted()
    }

    /// A string, if it is not `null`.
    pub fn string_into(&mut self, to: &mut String) -> Option<()> {
        if !self.null() {
            let s = self.quoted()?;
            to.clear();
            to.push_str(&s);
        }
        Some(())
    }

    /// The text between the quotes, and whether it has an escape.
    fn skip_string(&mut self) -> Option<(&'a [u8], bool)> {
        (self.peek() == Some(b'"')).then(|| self.at += 1)?;
        let (from, mut escaped) = (self.at, false);
        loop {
            self.at += search::position(&self.text[self.at..], ends_plain_text)? + 1;
            match self.text[self.at - 1] {
                b'"' => return Some((&self.text[from..self.at - 1], escaped)),
                b'\\' => self.skip_escape()?,
                _ => return None,
            }
            escaped = true;
        }
    }

    fn skip_escape(&mut self) -> Option<()> {
        if self.take(b"\"\\/bfnrt") {
            return Some(());
        }
        self.take(b"u").then_some(())?;
        let hex = self.text.get(self.at..self.at + 4)?;
        self.at += 4;
        hex.iter().all(u8::is_ascii_hexdigit).then_some(())
    }

    fn quoted(&mut self) -> Option<Cow<'a, str>> {
        let (raw, escaped) = self.skip_string()?;
        Some(if escaped {
            Cow::Owned(unescaped(raw))
        } else {
            text_of(raw)
        })
    }
}

/// 1 for a byte that ends the plain part of a string: a quote, a `\` or a
/// control character, which must not be there.
#[inline]
fn ends_plain_text(byte: u8) -> u8 {
    is(byte, b'"') | is(byte, b'\\') | u8::from(byte < 0x20)
}

/// `raw` with its escapes, which have been checked, read.
fn unescaped(raw: &[u8]) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut rest = raw;
    while let Some(at) = search::position(rest, |b| is(b, b'\\')) {
        out.push_str(&text_of(&rest[..at]));
        let (c, used) = escape(&rest[at + 1..]);
        out.push(c);
        rest = &rest[at + 1 + used..];
    }
    out.push_str(&text_of(rest));
    out
}

/// The character an escape stands for, and its length without the `\`.
fn escape(e: &[u8]) -> (char, usize) {
    match e[0] {
        b'b' => ('\u{8}', 1),
        b'f' => ('\u{c}', 1),
        b'n' => ('\n', 1),
        b'r' => ('\r', 1),
        b't' => ('\t', 1),
        b'u' => unicode(e),
        other => (char::from(other), 1),
    }
}

fn hex(digits: &[u8]) -> u32 {
    let digit = |b: &u8| char::from(*b).to_digit(16).unwrap_or(0);
    digits.iter().fold(0, |n, b| n * 16 + digit(b))
}

/// A `\u` escape, or a pair of them; half a pair alone is replaced.
fn unicode(e: &[u8]) -> (char, usize) {
    let high = hex(&e[1..5]);
    if (0xD800..0xDC00).contains(&high) && e[5..].starts_with(b"\\u") {
        let low = hex(&e[7..11]);
        if (0xDC00..0xE000).contains(&low) {
            let c = 0x1_0000 + ((high - 0xD800) << 10) + (low - 0xDC00);
            return (char::from_u32(c).unwrap_or(char::REPLACEMENT_CHARACTER), 11);
        }
    }
    (
        char::from_u32(high).unwrap_or(char::REPLACEMENT_CHARACTER),
        5,
    )
}

#[cfg(test)]
#[path = "reader_tests.rs"]
mod tests;
