// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the screen is told by the threads that work for it.

use super::{Message, What};
use crate::changes::File;
use crate::process::Signal;
use crate::stay::Ask;
use crate::undo::Undone;
use petitcarnets as tea;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::Sender;
use std::sync::{Arc, OnceLock};

/// News from the threads that wait for something.
#[derive(Debug)]
pub enum News {
    /// A process of a run said something.
    Agent(u64, Signal),
    /// The project as it was before a turn.
    Before(u64, Option<String>),
    /// What the turn of a thread changed: the trees and the files.
    Changed(String, String, String, Vec<File>),
    /// The files of the project, for `@`.
    Files(Vec<String>),
    /// Text to read: its title and the text.
    Page(String, String),
    /// The branch of a folder, asked anew.
    Branch(String, String),
    /// A worktree is there, or why not.
    Worktree(Result<PathBuf, String>),
    /// The files of a thread went back to before an item of it, or not.
    Undone(String, usize, What, Result<Undone, String>),
    /// The person opened the screen again, in this folder.
    Asked(Ask, PathBuf),
}

/// Where threads leave their news. The screen is woken once for all there is:
/// an agent that writes fast costs one frame, not a hundred.
#[derive(Clone)]
pub struct Outlet {
    pub to: Sender<News>,
    pub woken: Arc<AtomicBool>,
    pub wake: Arc<OnceLock<tea::Sender<Message>>>,
}

impl Outlet {
    pub fn send(&self, news: News) {
        let _ = self.to.send(news);
        if self.woken.swap(true, Ordering::AcqRel) {
            return;
        }
        if let Some(wake) = self.wake.get() {
            wake.send(Message::News);
        }
    }
}
