// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! How a window of any size is shared: a whole screen, a half, a third or a
//! quarter of one. What matters most goes last: the box to write in, then the
//! question of the agent, then the conversation.

use super::{Focus, Screen};

/// The smallest window there is room in.
pub(super) const LEAST: (usize, usize) = (24, 10);

/// The list of threads stands beside the conversation from this width.
const WIDE: usize = 80;
/// The panel stands beside a conversation at least this wide.
const ROOMY: usize = 72;
const PANEL: usize = 34;
/// A line longer than this is hard to follow.
const TEXT: usize = 100;
/// Below these heights the blank lines go, then the line of keys.
const TALL: usize = 24;
const KEYS: usize = 16;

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
        let mut layout = Self {
            sidebar: 0,
            main: all,
            panel: 0,
            text: 0,
            rows: 0,
            head: if rows < TALL { 1 } else { 3 },
            foot: usize::from(rows >= KEYS || !screen.notice.is_empty()),
        };
        if screen.panes.sidebar && all >= WIDE {
            layout.sidebar = (all / 4).clamp(24, 34);
            layout.main = all - layout.sidebar - 1;
        } else if screen.focus == Focus::Threads {
            layout.sidebar = all;
            layout.main = 0;
        }
        if screen.panes.panel && layout.main > ROOMY + PANEL {
            layout.panel = PANEL;
            layout.main -= PANEL + 1;
        }
        let edge = if layout.main < 60 { 2 } else { 4 };
        layout.text = layout.main.saturating_sub(edge).clamp(1, TEXT);
        layout
    }

    pub const fn margin(self) -> usize {
        self.main.saturating_sub(self.text) / 2
    }

    /// Whether the window is too low for blank lines.
    pub const fn is_low(self) -> bool {
        self.head == 1
    }
}

/// The most rows the text in the box may have in a window this high.
pub(super) fn box_rows(height: u16) -> usize {
    (usize::from(height) / 5).clamp(1, 10)
}
