// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Any bytes as a transcript of each kind: counted whole, or in two parts as
//! a file that grows, the sums are the same.

#![no_main]

use dot_ai::fuzzing::{count_transcript, read_transcript_line};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    let Some((first, text)) = data.split_first() else {
        return;
    };
    let (kind, at) = (first % 3, usize::from(first / 3) * text.len() / 86);
    assert_eq!(
        count_transcript(kind, text, &[text.len()]),
        count_transcript(kind, text, &[at, text.len()])
    );
    for line in text.split(|byte| *byte == b'\n') {
        read_transcript_line(line);
    }
});
