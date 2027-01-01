// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Any bytes as the cost index: what is taken for one is written, read back
//! and written again as the same text.

#![forbid(unsafe_code)]
#![warn(missing_docs)]
#![no_main]

use dot_ai::fuzzing::rewrite_index;
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    if let Some(text) = rewrite_index(data) {
        assert_eq!(rewrite_index(text.as_bytes()), Some(text));
    }
});
