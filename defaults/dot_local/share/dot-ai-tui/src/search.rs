// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Finding bytes in large buffers, 32 at a time: the compiler turns each
//! block into a few vector instructions, on every processor.

const BLOCK: usize = 32;

/// 1 when a byte is `wanted`, else 0.
#[inline]
pub(crate) fn is(byte: u8, wanted: u8) -> u8 {
    u8::from(byte == wanted)
}

/// The place of the first byte of `text` for which `wanted` is not 0.
///
/// `wanted` is asked of a whole block at once, so it must be cheap and free
/// of branches: numbers joined with `|`.
#[inline]
pub(crate) fn position(text: &[u8], wanted: impl Fn(u8) -> u8) -> Option<usize> {
    let mut from = 0;
    for block in text.chunks_exact(BLOCK) {
        if block.iter().fold(0, |any, b| any | wanted(*b)) != 0 {
            break;
        }
        from += BLOCK;
    }
    let rest = &text[from..];
    rest.iter()
        .position(|b| wanted(*b) != 0)
        .map(|at| from + at)
}

/// The place of the last newline of `text`.
pub(crate) fn last_newline(text: &[u8]) -> Option<usize> {
    let mut to = text.len();
    for block in text.rchunks_exact(BLOCK) {
        if block.iter().fold(0, |any, b| any | is(*b, b'\n')) != 0 {
            break;
        }
        to -= BLOCK;
    }
    text[..to].iter().rposition(|b| *b == b'\n')
}

/// Whether a mark may begin in `first`, a block: its first, middle and last
/// byte stand at their places in the blocks that far behind.
#[inline]
fn may_begin([first, middle, last]: [&[u8]; 3], wanted: [u8; 3]) -> bool {
    let bytes = first.iter().zip(middle).zip(last);
    let found = bytes.fold(0, |any, ((a, b), c)| {
        any | (is(*a, wanted[0]) & is(*b, wanted[1]) & is(*c, wanted[2]))
    });
    found != 0
}

/// The place of the first `mark` in `text`; a mark is not empty.
pub(crate) fn find(text: &[u8], mark: &[u8]) -> Option<usize> {
    let places = [0, mark.len() / 2, mark.len() - 1];
    let wanted = places.map(|at| mark[at]);
    let begins = |near: &[u8]| near.windows(mark.len()).position(|w| w == mark);
    let mut from = 0;
    while let Some(near) = text.get(from..from + BLOCK + mark.len()) {
        let is_near = may_begin(places.map(|at| &near[at..at + BLOCK]), wanted);
        // One that begins in the next block is found there.
        if let Some(at) = is_near.then(|| begins(near)).flatten() {
            return Some(from + at);
        }
        from += BLOCK;
    }
    begins(&text[from..]).map(|at| from + at)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every place, on both sides of a block's edge, gives what the plain
    /// search gives.
    #[test]
    fn a_byte_or_a_mark_is_found_wherever_it_stands() {
        for len in 0..100 {
            let blank = vec![b'.'; len];
            assert_eq!(position(&blank, |b| is(b, b'\n')), None);
            assert_eq!(
                (last_newline(&blank), find(&blank, b"\"ab\"")),
                (None, None)
            );
            for at in 0..len {
                let mut text = blank.clone();
                text[at] = b'\n';
                assert_eq!(position(&text, |b| is(b, b'\n')), Some(at));
                assert_eq!(last_newline(&text), Some(at));
                if at + 4 <= len {
                    text[at..at + 4].copy_from_slice(b"\"ab\"");
                    assert_eq!(find(&text, b"\"ab\""), Some(at), "{len} {at}");
                }
            }
        }
    }

    #[test]
    fn what_only_looks_like_a_mark_is_passed_over() {
        let text = [b"\"xb\" ".repeat(20), b"\"ab\"".to_vec(), b" ".repeat(40)].concat();
        assert_eq!(find(&text, b"\"ab\""), Some(100));
    }
}
