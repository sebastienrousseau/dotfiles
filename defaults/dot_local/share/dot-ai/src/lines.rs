// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The lines of files that grow: what was added since the last time, a block
//! at a time, so that a file of any size needs little memory.

use crate::search::{find, is, last_newline, position};
use std::fs::File;
use std::ops::Range;
use std::os::unix::fs::FileExt;

/// 512 KiB.
const BLOCK: usize = 524_288;

/// Room for the lines being read, used again for each file.
#[derive(Debug)]
pub(crate) struct Lines {
    room: Vec<u8>,
}

impl Lines {
    pub(crate) fn new() -> Self {
        Self {
            room: vec![0; BLOCK],
        }
    }

    /// Gives `visit` the whole lines of `file` between two places, many at a
    /// time. The answer is where the last of them ends: a line that is still
    /// being written is read when it is whole.
    pub(crate) fn read(
        &mut self,
        file: &File,
        from: u64,
        to: u64,
        mut visit: impl FnMut(&[u8]),
    ) -> u64 {
        let (mut at, mut held) = (from, 0);
        loop {
            let read = self.fill(file, held, at, to);
            if read == 0 {
                return at - length(held);
            }
            at += length(read);
            held = self.give(held, held + read, &mut visit);
        }
    }

    /// Gives `visit` the whole lines of the `held` bytes, of which those from
    /// `seen` on are new, and keeps the rest; its length.
    fn give(&mut self, seen: usize, held: usize, visit: &mut impl FnMut(&[u8])) -> usize {
        let Some(newline) = last_newline(&self.room[seen..held]) else {
            return held;
        };
        let whole = seen + newline + 1;
        visit(&self.room[..whole]);
        self.room.copy_within(whole..held, 0);
        held - whole
    }

    /// Reads on from `at`, behind the `held` bytes of a line; the number of
    /// bytes read, 0 when there are no more.
    fn fill(&mut self, file: &File, held: usize, at: u64, to: u64) -> usize {
        if held == self.room.len() {
            self.room.resize(held * 2, 0);
        }
        let room = &mut self.room[held..];
        let len =
            usize::try_from(to.saturating_sub(at)).map_or(room.len(), |left| left.min(room.len()));
        // Nothing here catches a signal, so none can interrupt this. What an
        // error leaves unread is read the next time.
        file.read_at(&mut room[..len], at).unwrap_or(0)
    }
}

/// A length in memory as a length in a file.
pub(crate) fn length(bytes: usize) -> u64 {
    u64::try_from(bytes).unwrap_or(u64::MAX)
}

/// Gives `visit` each line of `text` that holds one of `marks`, in order; or
/// each line, when there are no marks.
pub(crate) fn each_line(text: &[u8], marks: &[&[u8]], mut visit: impl FnMut(&[u8])) {
    if marks.is_empty() {
        let lines = text.strip_suffix(b"\n").unwrap_or(text);
        lines.split(|b| *b == b'\n').for_each(visit);
        return;
    }
    let mut marks: Vec<Mark<'_>> = marks.iter().map(|mark| Mark::new(mark, text)).collect();
    let mut from = 0;
    while let Some(hit) = first_of(&marks).filter(|hit| *hit < text.len()) {
        let line = line_around(hit, from, text);
        from = line.end;
        visit(&text[line]);
        for mark in &mut marks {
            mark.move_past(from, text);
        }
    }
}

fn first_of(marks: &[Mark<'_>]) -> Option<usize> {
    marks.iter().map(|mark| mark.at).min()
}

/// The line of `text` that holds the place `hit`; none begins before `from`.
fn line_around(hit: usize, from: usize, text: &[u8]) -> Range<usize> {
    let start = last_newline(&text[from..hit]).map_or(from, |at| from + at + 1);
    let end = position(&text[hit..], |b| is(b, b'\n')).map_or(text.len(), |at| hit + at);
    start..end
}

/// A mark and the next place it stands at; the end of the text when there is
/// none.
struct Mark<'a> {
    mark: &'a [u8],
    at: usize,
}

impl<'a> Mark<'a> {
    fn new(mark: &'a [u8], text: &[u8]) -> Self {
        let at = find(text, mark).unwrap_or(text.len());
        Self { mark, at }
    }

    /// Looks on from `from`, if the place is before it.
    fn move_past(&mut self, from: usize, text: &[u8]) {
        if self.at < from {
            self.at = find(&text[from..], self.mark).map_or(text.len(), |at| from + at);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;

    fn read(path: &std::path::Path, from: u64, to: u64, room: usize) -> (Vec<String>, u64) {
        let mut out = Vec::new();
        let mut lines = Lines {
            room: vec![0; room],
        };
        let end = lines.read(&File::open(path).unwrap(), from, to, |text| {
            each_line(text, &[], |line| {
                out.push(String::from_utf8(line.to_vec()).unwrap());
            });
        });
        (out, end)
    }

    #[test]
    fn lines_are_whole_whatever_the_size_of_a_block() {
        let folder = Folder::new();
        let path = folder.write("f", "one\n\nthree is longer than a block\nfour\nnot yet");
        for room in 1..60 {
            let (lines, end) = read(&path, 0, 1000, room);
            assert_eq!(
                lines,
                ["one", "", "three is longer than a block", "four"],
                "{room}"
            );
            assert_eq!(end, 39, "{room}");
        }
        assert_eq!(read(&path, 4, 7, 8), (vec![String::new()], 5));
        assert_eq!(read(&path, 39, 46, 8), (vec![], 39));
        // A folder opens as a file does, and cannot be read.
        assert_eq!(read(&folder.at(""), 0, 9, 8), (vec![], 0));
    }

    #[test]
    fn a_long_line_doubles_the_room_and_no_more() {
        let folder = Folder::new();
        let path = folder.write("f", "0123456789\n");
        let mut lines = Lines { room: vec![0; 5] };
        let file = File::open(path).unwrap();
        assert_eq!(lines.read(&file, 0, 11, |_| ()), 11);
        assert_eq!(lines.room.len(), 20);
        assert_eq!(Lines::new().room.len(), 512 * 1024);
    }

    #[test]
    fn only_marked_lines_are_given_each_once_and_in_order() {
        let text = b"x\n b a b\n\nnone\na\nb\nlast a\n";
        let mut seen = Vec::new();
        each_line(text, &[b"a", b"b"], |line| seen.push(line.to_vec()));
        assert_eq!(
            seen,
            [
                b" b a b".to_vec(),
                b"a".to_vec(),
                b"b".to_vec(),
                b"last a".to_vec()
            ]
        );
        each_line(b"open a", &[b"a"], |line| assert_eq!(line, b"open a"));
    }
}
