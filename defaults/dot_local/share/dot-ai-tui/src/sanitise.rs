// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Text from outside, made safe to print. Replies, transcripts and rows of
//! the run log come from other programs, so a crafted value could carry
//! escape sequences (clipboard writes, screen clears) or bidi overrides that
//! make text read differently from what it is (CWE-150, CWE-451).

use std::borrow::Cow;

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
