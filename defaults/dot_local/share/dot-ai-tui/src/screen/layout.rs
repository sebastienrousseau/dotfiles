// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! How a window of any size is shared: a whole screen, a half, a third or a
//! quarter of one. What matters most goes last: the box to write in, then the
//! question of the agent, then the conversation.

use super::{Focus, Screen};
use crate::decide;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct Layout {
    /// The list of threads, or 0.
    pub sidebar: usize,
    /// The conversation, or 0 when the list takes all.
    pub main: usize,
    /// The panel, or 0.
    pub panel: usize,
    /// The text in the conversation, in the middle of `main`.
    pub text: usize,
    /// The rows of the conversation.
    pub rows: usize,
    /// The rows above it.
    pub head: usize,
    /// The line of keys below the box.
    pub foot: usize,
}

impl Layout {
    pub fn of(screen: &Screen) -> Self {
        let mut layout = Self::columns(screen);
        if layout.main > 0 {
            let below = screen.lower_part(layout).0.lines.len();
            let rows = usize::from(screen.size.height);
            layout.rows = rows.saturating_sub(layout.head + below + layout.foot);
        }
        layout
    }

    /// All but the rows of the conversation.
    pub fn columns(screen: &Screen) -> Self {
        let (all, rows) = (
            usize::from(screen.size.width),
            usize::from(screen.size.height),
        );
        let sidebar = decide::sidebar(all, screen.panes.sidebar, screen.focus == Focus::Threads);
        let room = decide::beside(all, sidebar);
        let panel = decide::panel(room, screen.panes.panel);
        let main = decide::beside(room, panel);
        Self {
            sidebar,
            main,
            panel,
            text: decide::text(main),
            rows: 0,
            head: decide::head(rows),
            foot: decide::foot(rows, !screen.notice.is_empty()),
        }
    }

    pub const fn margin(self) -> usize {
        decide::margin(self.main, self.text)
    }

    /// Whether the window is too low for blank lines.
    pub const fn is_low(self) -> bool {
        self.head == 1
    }
}
