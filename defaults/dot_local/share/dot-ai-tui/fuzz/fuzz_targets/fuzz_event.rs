// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Any bytes as a record of a hook: what is taken for one has plain names,
//! which never leave the folder of the state files.

#![forbid(unsafe_code)]
#![warn(missing_docs)]
#![no_main]

use dot_ai::watch::Event;
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    if let Some(event) = Event::parse(data) {
        assert_eq!(event.key().split('/').count(), 2);
        assert!(!event.session.starts_with('.') && !event.project().is_empty());
    }
});
