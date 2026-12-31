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

/// Whether `block` holds a byte that is `wanted`, asked of all at once.
#[inline]
fn holds(block: &[u8], wanted: impl Fn(u8) -> u8) -> bool {
    block.iter().fold(0, |any, b| any | wanted(*b)) != 0
}

/// The place of the first byte of `text` for which `wanted` is not 0.
///
/// `wanted` is asked of a whole block at once, so it must be cheap and free
/// of branches: numbers joined with `|`.
#[inline]
pub(crate) fn position(text: &[u8], wanted: impl Fn(u8) -> u8) -> Option<usize> {
    let mut from = 0;
    for block in text.chunks_exact(BLOCK) {
        if holds(block, &wanted) {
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
        if holds(block, |b| is(b, b'\n')) {
            break;
        }
        to -= BLOCK;
    }
    text[..to].iter().rposition(|b| *b == b'\n')
}

/// A mark to look for, and what stands at three of its places: its first,
/// its middle and its last byte.
struct Look<'a> {
    mark: &'a [u8],
    places: [(usize, u8); 3],
}

impl<'a> Look<'a> {
    fn new(mark: &'a [u8]) -> Self {
        let places = [0, mark.len() / 2, mark.len() - 1].map(|at| (at, mark[at]));
        Self { mark, places }
    }

    /// The block at `from` and what a mark that begins in it can reach.
    #[inline]
    fn near<'t>(&self, text: &'t [u8], from: usize) -> Option<&'t [u8]> {
        text.get(from..from + BLOCK + self.mark.len())
    }

    /// Whether the mark may begin in the first block of `near`: each byte
    /// stands at its place in the blocks that far behind.
    #[inline]
    fn may_begin(&self, near: &[u8]) -> bool {
        let [first, middle, last] = self.places.map(|(at, _)| &near[at..at + BLOCK]);
        let [a, b, c] = self.places.map(|(_, byte)| byte);
        let bytes = first.iter().zip(middle).zip(last);
        let found = bytes.fold(0, |any, ((x, y), z)| {
            any | (is(*x, a) & is(*y, b) & is(*z, c))
        });
        found != 0
    }

    fn begins(&self, near: &[u8]) -> Option<usize> {
        near.windows(self.mark.len()).position(|w| w == self.mark)
    }
}

/// The place of the first `mark` in `text`; a mark is not empty.
pub(crate) fn find(text: &[u8], mark: &[u8]) -> Option<usize> {
    let look = Look::new(mark);
    let mut from = 0;
    while let Some(near) = look.near(text, from) {
        // One that begins in the next block is found there.
        let at = look.may_begin(near).then(|| look.begins(near)).flatten();
        if at.is_some() {
            return at.map(|at| from + at);
        }
        from += BLOCK;
    }
    look.begins(&text[from..]).map(|at| from + at)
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

    /// The answer would be right without these too, but late.
    #[test]
    fn a_block_without_what_is_wanted_is_passed_over_at_once() {
        let newline = |b| is(b, b'\n');
        assert!(holds(b"ab\n", newline) && !holds(b"abc", newline));
        let asked = std::cell::Cell::new(0);
        let count = |b| {
            asked.set(asked.get() + 1);
            newline(b)
        };
        assert_eq!(position(&[b'.'; 320], count), None);
        assert_eq!(asked.get(), 320, "each byte is asked about once");
        let look = Look::new(b"abc");
        assert_eq!(look.near(&[b'.'; 80], 32).map(<[u8]>::len), Some(35));
        assert_eq!(look.near(&[b'.'; 80], 64), None);
        let near = |mark: &[u8]| [mark, &[b'.'; 35]].concat();
        assert!(look.may_begin(&near(b"abc")));
        for other in [b"abx", b"axc", b"xbc", b"axx", b"xxc"] {
            assert!(!look.may_begin(&near(other)), "{other:?}");
        }
    }
}
