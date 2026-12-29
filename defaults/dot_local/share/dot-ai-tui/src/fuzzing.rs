// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The parsers of what other programs write, opened for the fuzz targets in
//! `fuzz/`. A build that does not fuzz has no such module.

use crate::cost::count_lines;
pub use crate::cost::rewrite_index;
use crate::transcripts::read_line;

/// Counts a transcript of an agent (0 is Claude, 1 Codex, 2 the gateway) that
/// is found again at each of `lengths`, and gives its ledger as text.
#[must_use]
pub fn count_transcript(kind: u8, text: &[u8], lengths: &[usize]) -> String {
    count_lines(kind, text, lengths)
}

/// Reads one line as each agent's, as the list of sessions does.
pub fn read_transcript_line(line: &[u8]) {
    read_line(line);
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Texts with a little of everything, cut and changed at every byte.
    const TEXTS: [&str; 4] = [
        include_str!("../fuzz/corpus/fuzz_transcript/claude"),
        include_str!("../fuzz/corpus/fuzz_transcript/codex"),
        include_str!("../fuzz/corpus/fuzz_transcript/gateway"),
        include_str!("../tests/data/cost/go-index.json"),
    ];

    #[test]
    fn a_transcript_that_grows_counts_as_one_that_is_whole() {
        for (kind, text) in (0..).zip(&TEXTS[..3]) {
            let text = &text.as_bytes()[1..];
            let whole = count_transcript(kind, text, &[text.len()]);
            assert!(whole.contains("\"requests\":"), "{whole}");
            for at in 0..text.len() {
                assert_eq!(
                    count_transcript(kind, text, &[at, text.len()]),
                    whole,
                    "{at}"
                );
            }
        }
    }

    #[test]
    fn a_damaged_text_stops_nothing() {
        for text in TEXTS {
            for (at, byte) in
                (0..text.len()).zip([0, b'"', b'{', b'}', b'9', b'\\', 0xFF].iter().cycle())
            {
                let mut text = text.as_bytes().to_vec();
                text[at] = *byte;
                text.split(|b| *b == b'\n').for_each(read_transcript_line);
                for kind in 0..3 {
                    let _ = count_transcript(kind, &text, &[text.len()]);
                }
                if let Some(index) = rewrite_index(&text) {
                    assert_eq!(rewrite_index(index.as_bytes()), Some(index));
                }
            }
        }
    }
}
