// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `dot ai`: threads with any coding agent, in the terminal; and the
//! commands without a screen that share its data (`cost`, `watch`,
//! `--log-event`).

#![forbid(unsafe_code)]
#![warn(missing_docs)]

pub mod beonux;
pub mod calendar;
pub mod changes;
pub mod cli;
pub mod conversation;
pub mod cost;
pub mod decide;
pub mod environment;
pub mod format;
#[cfg(any(test, fuzzing))]
pub mod fuzzing;
mod git;
pub mod json;
pub mod json_text;
pub mod limit;
mod lines;
pub mod prices;
pub mod process;
pub mod project;
pub mod provider;
pub mod reader;
pub mod roster;
pub mod runlog;
pub mod sanitise;
pub mod screen;
mod search;
pub mod seen;
pub mod state;
pub mod stay;
pub mod store;
#[cfg(test)]
mod test_folder;
pub mod threads;
pub mod undo;
mod view;
pub mod watch;
pub mod world;
pub mod zone;
