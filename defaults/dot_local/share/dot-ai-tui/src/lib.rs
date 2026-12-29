// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `dot ai`: threads with any coding agent, in the terminal; and the
//! commands without a screen that share its data (`cost`, `watch`,
//! `--log-event`).

pub mod changes;
pub mod conversation;
pub mod json;
pub mod process;
pub mod provider;
pub mod screen;
#[cfg(test)]
mod testing;
pub mod threads;
pub mod world;

/// The version of the release this was built for.
pub const VERSION: &str = match option_env!("DOT_VERSION") {
    Some(version) => version,
    None => "dev",
};
