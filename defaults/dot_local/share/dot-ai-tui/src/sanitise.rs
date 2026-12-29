// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Text from outside, made safe to print. Replies, transcripts and rows of
//! the run log come from other programs, so a crafted value could carry
//! escape sequences (clipboard writes, screen clears) or bidi overrides that
//! make text read differently from what it is (CWE-150, CWE-451).

use std::borrow::Cow;
use std::fmt::Write as _;

/// Whether `c` acts on a terminal, or turns the direction of the text.
fn is_active(c: char) -> bool {
    match c {
        '\t' | '\n' => false,
        '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}' => true,
        c => c.is_control(),
    }
}

/// `text` with each control character except tab and newline, and each bidi
/// embedding, override and isolate, as U+FFFD: they show instead of acting.
#[must_use]
pub fn clean(text: &str) -> Cow<'_, str> {
    if !text.contains(is_active) {
        return Cow::Borrowed(text);
    }
    Cow::Owned(text.replace(is_active, "\u{FFFD}"))
}

/// `text`, cleaned, on one line.
#[must_use]
pub fn one_line(text: &str) -> String {
    clean(text).replace(['\n', '\t'], " ")
}

/// Whether `c` shows nothing, or looks like a blank and is none: in a command
/// it would hide something from the person who reads it.
const fn is_hidden(c: char) -> bool {
    matches!(
        c,
        // Soft hyphen, joiners, fillers and the marks of old scripts.
        '\u{AD}' | '\u{34F}' | '\u{61C}' | '\u{115F}' | '\u{1160}' | '\u{17B4}' | '\u{17B5}'
            | '\u{180B}'..='\u{180F}' | '\u{3164}' | '\u{FFA0}' | '\u{2800}'
            // Zero width, the direction of the text, and invisible signs.
            | '\u{200B}'..='\u{200F}' | '\u{2028}'..='\u{202E}' | '\u{2060}'..='\u{206F}'
            | '\u{FE00}'..='\u{FE0F}' | '\u{FEFF}' | '\u{FFF0}'..='\u{FFFB}'
            | '\u{1D173}'..='\u{1D17A}' | '\u{E0000}'..='\u{E0FFF}'
            // Blanks that are not the blank.
            | '\u{A0}' | '\u{1680}' | '\u{2000}'..='\u{200A}' | '\u{202F}' | '\u{205F}'
            | '\u{3000}'
    )
}

/// `text` with each character that does not show, or that acts on the
/// terminal, by its number, as `<U+200B>`: for what a person has to judge.
#[must_use]
pub fn marked(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        if !matches!(c, '\t' | '\n') && (c.is_control() || is_hidden(c)) {
            let _ = write!(out, "<U+{:04X}>", u32::from(c));
        } else {
            out.push(c);
        }
    }
    out
}

/// `bytes` as text; each byte that is no UTF-8 becomes one U+FFFD.
#[must_use]
pub fn text_of(bytes: &[u8]) -> Cow<'_, str> {
    if let Ok(text) = std::str::from_utf8(bytes) {
        return Cow::Borrowed(text);
    }
    let mut out = String::with_capacity(bytes.len());
    for chunk in bytes.utf8_chunks() {
        out.push_str(chunk.valid());
        out.extend(chunk.invalid().iter().map(|_| char::REPLACEMENT_CHARACTER));
    }
    Cow::Owned(out)
}

/// The length of `bytes` without a character that a read cut in two at the
/// end. Bytes that can never become a character count as complete.
#[must_use]
pub fn complete_prefix(bytes: &[u8]) -> usize {
    let tail = bytes.len().saturating_sub(3);
    match std::str::from_utf8(&bytes[tail..]) {
        Ok(_) => bytes.len(),
        Err(_) => complete_tail(bytes, tail),
    }
}

/// Looks for the last byte that starts a character, from `tail` on.
fn complete_tail(bytes: &[u8], tail: usize) -> usize {
    let starts = |b: &u8| b & 0xC0 != 0x80;
    let Some(at) = bytes[tail..].iter().rposition(starts) else {
        return bytes.len();
    };
    match std::str::from_utf8(&bytes[tail + at..]) {
        Err(e) if e.error_len().is_none() => tail + at,
        _ => bytes.len(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn control_and_bidi_characters_are_replaced() {
        for (text, want) in [
            ("plain text", "plain text"),
            ("tab\tand\nnewline", "tab\tand\nnewline"),
            ("\x1b[2J", "\u{FFFD}[2J"),
            ("\0\x7f\u{85}\u{9b}", "\u{FFFD}\u{FFFD}\u{FFFD}\u{FFFD}"),
            ("a\u{202a}b\u{202e}c", "a\u{FFFD}b\u{FFFD}c"),
            ("\u{2066}\u{2069}", "\u{FFFD}\u{FFFD}"),
            ("\u{2029}\u{2065}\u{206a}", "\u{2029}\u{2065}\u{206a}"),
            ("héllo ✓ 日本", "héllo ✓ 日本"),
        ] {
            assert_eq!(clean(text), want);
        }
        assert_eq!(one_line("a\nb\tc\x07"), "a b c\u{FFFD}");
    }

    #[test]
    fn what_does_not_show_is_marked_by_its_number() {
        for (text, want) in [
            ("make\tall\nnow é 日本 ✓", "make\tall\nnow é 日本 ✓"),
            ("a\u{200b}b\u{202e}c", "a<U+200B>b<U+202E>c"),
            ("\x1b[2K\r\0", "<U+001B>[2K<U+000D><U+0000>"),
            ("rm\u{a0}x\u{3000}", "rm<U+00A0>x<U+3000>"),
            ("\u{e0041}\u{feff}\u{fe0f}", "<U+E0041><U+FEFF><U+FE0F>"),
        ] {
            assert_eq!(marked(text), want);
        }
    }

    #[test]
    fn each_byte_that_is_no_text_is_replaced_once() {
        assert_eq!(text_of(b"ab"), "ab");
        assert_eq!(text_of(b"a\xe6\x97b\xff"), "a\u{FFFD}\u{FFFD}b\u{FFFD}");
    }

    #[test]
    fn a_character_cut_in_two_waits_for_its_rest() {
        for (bytes, want) in [
            (b"".as_slice(), 0),
            (b"ab", 2),
            ("é".as_bytes(), 2),
            (b"ab\xe6\x97", 2),
            (b"ab\xf0\x9d\x84", 2),
            ("a𝄞".as_bytes(), 5),
            ("日本".as_bytes(), 6),
            (b"\xc3", 0),
            // These can never become a character.
            (b"ab\xff", 3),
            (b"\x80\x80\x80\x80", 4),
            (b"a\xe6x", 3),
            // Only the last character counts.
            (b"\xff\xf0\x9d\x84", 1),
        ] {
            assert_eq!(complete_prefix(bytes), want, "{bytes:x?}");
        }
    }

    #[test]
    fn a_reply_read_byte_by_byte_keeps_its_characters() {
        let want = "héllo ✓ 日本 𝄞 done";
        let (mut out, mut pending) = (String::new(), Vec::new());
        for b in want.bytes() {
            pending.push(b);
            let cut = complete_prefix(&pending);
            out.push_str(&text_of(&pending[..cut]));
            pending.drain(..cut);
        }
        assert_eq!((out.as_str(), pending.len()), (want, 0));
    }
}
