// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! How the person leaves the screen, and what it shows when they come back.

use super::{LEAVE, Message, News, Screen};
use crate::stay::{self, Ask};
use petitcarnets as tea;
use std::path::PathBuf;
use std::process::Stdio;

impl Screen {
    /// Leaves with `key`. Agents at work go on where the screen stays;
    /// elsewhere they end with it, so there the key has to come twice.
    pub(super) fn quit(&mut self, key: &str) -> tea::Cmd<Message> {
        let busy = self.live.iter().filter(|l| l.talk.is_busy()).count();
        if busy == 0 {
            return tea::quit();
        }
        if let Some(tmux) = &self.world.stays_in {
            let mut leave = stay::leave(tmux);
            leave.stdin(Stdio::null()).stdout(Stdio::null());
            std::thread::spawn(move || leave.stderr(Stdio::null()).status());
            self.again = "";
            self.notice.clear();
            return tea::Cmd::none();
        }
        if self.again == LEAVE {
            return tea::quit();
        }
        self.again = LEAVE;
        let word = if busy == 1 {
            "agent works"
        } else {
            "agents work"
        };
        self.notice = format!("{busy} {word} still. {key} again stops and leaves.");
        tea::Cmd::none()
    }

    /// Takes what is asked of the screen from other windows.
    pub fn ear(&self) -> impl Fn(Ask, PathBuf) + Send + 'static {
        let news = self.news.clone();
        move |ask, folder| news.send(News::Asked(ask, folder))
    }

    /// Shows what the person asked for who opened the screen in `folder`.
    pub fn show_what_is_asked(&mut self, ask: Ask, folder: PathBuf) {
        if ask == Ask::Any || !folder.is_dir() {
            return;
        }
        (self.menu, self.page) = (None, None);
        if ask == Ask::List {
            self.focus_threads();
            return;
        }
        let here = folder.to_string_lossy().into_owned();
        self.world.folder = folder;
        self.files.clear();
        let is_here = |h: &&crate::threads::Head| h.folder == here;
        let latest = self.heads.iter().filter(is_here).max_by_key(|h| h.updated);
        let latest = latest.filter(|_| ask == Ask::Latest).cloned();
        match latest {
            Some(head) => self.show(&head),
            None if self.talk().head.folder != here => self.show_new(None),
            None => {}
        }
        self.focus_composer();
    }
}
