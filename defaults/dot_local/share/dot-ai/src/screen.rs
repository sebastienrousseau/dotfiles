// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the person sees and does: a list of threads, the conversation, and a
//! box to write in.
//!
//! [`Screen`] holds all of it. `work.rs` runs the threads, `keys.rs` hears the
//! person, `menu.rs` and `commands.rs` offer what can be done, and `frame.rs`
//! draws, from the state alone, so that a test can look at any of it.

mod act;
mod ask;
mod commands;
mod composer;
mod door;
mod elsewhere;
mod frame;
mod keys;
mod layout;
mod limits;
pub mod markdown;
mod menu;
mod news;
mod page;
mod question;
mod rewind;
pub mod rich;
mod roster;
mod sidebar;
mod tells;
pub mod theme;
pub mod timeline;
mod work;

pub use commands::Command;

use crate::conversation::{Conversation, State, Step};
use crate::decide;
use crate::process::Process;
use crate::provider::Access;
use crate::threads::{Head, Store};
use crate::watch::{Board, Event};
pub use keys::FOLLOW_NO_MORE;
use menu::Menu;
pub use news::News;
use news::Outlet;
use page::Page;
use petitcarnets as tea;
use petitcarnets::bubbles::textarea;
use question::Asked;
pub use rewind::What;
use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::Ordering;
use std::sync::mpsc::{Receiver, channel};
use std::sync::{Arc, OnceLock};
use std::time::Duration;
use theme::Theme;
use timeline::Timeline;

/// An agent that can be chosen.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Agent {
    /// Its name in the roster.
    pub name: String,
    /// What the person reads.
    pub title: String,
}

/// What the screen has from outside.
#[derive(Debug, Clone)]
pub struct World {
    /// The program that starts agents: `dot`.
    pub program: String,
    /// This program, which carries the talk to Beonux's own AI.
    pub itself: String,
    /// The home directory.
    pub home: PathBuf,
    /// Where the threads are.
    pub store: Store,
    /// The folder the person is in.
    pub folder: PathBuf,
    /// The agents that are installed.
    pub agents: Vec<Agent>,
    /// The skills there are, by name.
    pub skills: Vec<String>,
    /// The person's editor, which may have options of its own.
    pub editor: String,
    /// The text of `palette.env`.
    pub palette: String,
    /// Whether to do without colours.
    pub plain: bool,
    /// Nothing moves by itself: no sign, no count of seconds, no blinking.
    pub still: bool,
    /// The tmux the screen stays in when its window closes, if it does.
    pub stays_in: Option<String>,
    /// Where the rest of `dot` is told how the agents are.
    pub board: Board,
    /// The time, in seconds since 1970.
    pub now: fn() -> u64,
}

/// A message to the screen.
#[derive(Debug)]
pub enum Message {
    /// There is news.
    News,
    /// The moving sign moves on.
    Tick,
    /// The tmux has heard which ground the terminal has now.
    Ground,
    /// A program that had the terminal has ended.
    Back,
    /// The editor has: the message is in this file.
    Edited(PathBuf),
    /// The composer's own.
    Composer(textarea::Msg),
}

/// Where the keys go.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Focus {
    Composer,
    Threads,
}

/// A thread that is open.
struct Live {
    talk: Conversation,
    /// Its line when it was last read or written, here.
    saved: Head,
    process: Option<Process>,
    /// Names its runs, so that a late word of an old process is not heard.
    run: u64,
    /// What waits for the snapshot before the turn.
    held: Option<Vec<Step>>,
    before: Option<String>,
    began: u64,
    /// Since when it does what it does.
    since: u64,
    /// What that is, when it was last noted.
    was: State,
    /// Since when it is being stopped.
    halted: Option<u64>,
    /// The turn is over and its changes are being counted.
    counting: bool,
    /// It ended while the person looked elsewhere.
    unseen: bool,
    /// What the person has written and not sent.
    draft: String,
    /// What the others were last told of it.
    told: Option<Event>,
}

impl Live {
    fn new(talk: Conversation) -> Self {
        Self {
            saved: talk.head.clone(),
            talk,
            process: None,
            run: 0,
            held: None,
            before: None,
            began: 0,
            since: 0,
            was: State::Idle,
            halted: None,
            counting: false,
            unseen: false,
            draft: String::new(),
            told: None,
        }
    }

    /// Whether all of it is on disk and nothing here waits or runs: then it can
    /// be read again when it is shown.
    fn is_only_a_copy(&self) -> bool {
        let talk = &self.talk;
        let rests = talk.state == State::Idle && !self.counting && self.process.is_none();
        let is_empty = talk.queue.is_empty() && self.held.is_none() && self.draft.is_empty();
        let is_kept = talk.kept == talk.items.len() && talk.head == self.saved;
        rests && is_empty && is_kept && !self.unseen
    }

    /// Its line was written as `head`, with what another screen changed. What
    /// the agent here runs with stays; the rest is the person's own.
    fn is_saved_as(&mut self, head: &Head) {
        let own = &mut self.talk.head;
        own.title.clone_from(&head.title);
        (own.pinned, own.settled) = (head.pinned, head.settled);
        own.updated = head.updated;
        (own.limit, own.used) = (head.limit, head.used);
        self.saved = own.clone();
    }
}

/// Where a [`Screen`] is told how to be woken.
pub struct Link(Arc<OnceLock<tea::Sender<Message>>>);

/// Which parts beside the conversation are shown.
struct Panes {
    sidebar: bool,
    panel: bool,
}

/// The whole screen.
pub struct Screen {
    world: World,
    theme: Theme,
    size: tea::Size,
    heads: Vec<Head>,
    live: Vec<Live>,
    /// The place in `live` of the thread that is shown.
    at: usize,
    focus: Focus,
    composer: textarea::Model,
    menu: Option<Menu>,
    page: Option<Page>,
    timeline: Timeline,
    open: HashSet<usize>,
    /// Rows between the end of the conversation and the screen's last.
    up: usize,
    /// The person looks at a thread from the list, and goes back to it with
    /// an answer.
    looking: bool,
    /// The list: what is searched for, and the place in what is found.
    search: String,
    row: usize,
    panes: Panes,
    files: Vec<String>,
    /// One line to the person, until the next key.
    notice: String,
    /// What the last key does when it comes again, or "".
    again: &'static str,
    focused: bool,
    asked: Asked,
    ticks: usize,
    ticking: bool,
    /// When the terminal was last asked for its ground.
    ground_asked: u64,
    runs: u64,
    news: Outlet,
    heard: Receiver<News>,
}

/// The key again leaves, though agents work.
const LEAVE: &str = "leave";

/// Said for each thing that needs the `dot` of the dotfiles, where there is
/// none.
const NO_DOT: &str = "The program dot of the dotfiles is missing: it is not on PATH. \
    Graphviz has one of that name too, which cannot do this.";

/// The key again sends a command for a shell to the agent.
const SHELL: &str = "shell";

/// The key again empties the box.
const EMPTY: &str = "empty";

/// The key again goes back to an earlier point.
const BACK: &str = "back";

/// The sign of a turn that runs, where nothing may move.
const STILL: &str = "•";

const MOVING: [&str; 10] = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];

impl Screen {
    /// The screen with a new thread, and `text` written in it.
    #[must_use]
    pub fn new(world: World, text: &str) -> Self {
        let (to, heard) = channel();
        let news = Outlet {
            to,
            woken: Arc::default(),
            wake: Arc::default(),
        };
        let mut composer = textarea::Model::new();
        "Ask anything. @ files, $ skills, / commands".clone_into(&mut composer.placeholder);
        composer.prompt = String::new();
        composer.show_line_numbers = false;
        composer.dynamic_height = true;
        composer.min_height = 1;
        composer.max_height = 10;
        composer.set_virtual_cursor(false);
        composer.set_value(text);
        let theme = if world.plain {
            Theme::plain()
        } else {
            Theme::new(true, &world.palette)
        };
        let heads = world.store.heads();
        let mut screen = Self {
            world,
            theme,
            size: tea::Size::new(80, 24),
            heads,
            live: Vec::new(),
            at: 0,
            focus: Focus::Composer,
            composer,
            menu: None,
            page: None,
            timeline: Timeline::default(),
            open: HashSet::new(),
            up: 0,
            looking: false,
            search: String::new(),
            row: 0,
            panes: Panes {
                sidebar: true,
                panel: true,
            },
            files: Vec::new(),
            notice: String::new(),
            again: "",
            focused: true,
            asked: Asked::default(),
            ticks: 0,
            ticking: false,
            ground_asked: 0,
            runs: 0,
            news,
            heard,
        };
        let draft = Live::new(Conversation::new(screen.new_head(), Vec::new()));
        screen.live.push(draft);
        screen.wear(&theme);
        screen.refresh();
        screen
    }

    /// The head of a new thread: the agent, model and access used last, in the
    /// folder the person is in. Full access is chosen each time, never kept.
    fn new_head(&self) -> Head {
        let installed = |h: &&Head| self.world.agents.iter().any(|a| a.name == h.agent);
        let last = self
            .heads
            .iter()
            .filter(installed)
            .max_by_key(|h| h.updated);
        let first = self.world.agents.first().map_or("claude", |a| &a.name);
        let mut head = Head {
            agent: last.map_or(first, |h| &h.agent).to_owned(),
            model: last.map(|h| h.model.clone()).unwrap_or_default(),
            access: last.map(|h| h.access).unwrap_or_default(),
            folder: self.world.folder.to_string_lossy().into_owned(),
            branch: crate::changes::branch(&self.world.folder),
            ..Head::default()
        };
        if head.access == Access::Full {
            head.access = Access::Supervised;
        }
        head
    }

    fn talk(&self) -> &Conversation {
        &self.live[self.at].talk
    }

    /// Draws the conversation anew, and keeps the place of a person who has
    /// scrolled up.
    fn refresh(&mut self) {
        self.fit_composer();
        self.notice_question();
        let before = self.timeline.rows().len();
        let live = &self.live[self.at];
        let running = live.talk.is_busy().then(|| {
            if self.world.still {
                return (STILL, None);
            }
            let seconds = (self.world.now)().saturating_sub(live.began);
            (MOVING[self.ticks % MOVING.len()], Some(seconds))
        });
        let look = timeline::Look {
            columns: layout::Layout::columns(self).text,
            theme: &self.theme,
            open: &self.open,
            running,
        };
        self.timeline.draw(&live.talk.items, look);
        if let Some(words) = live.words_of_the_silent((self.world.now)()) {
            self.timeline.tell(&words, look);
        }
        let now = self.timeline.rows().len();
        self.up = decide::kept_in_place(self.up, before, now);
        self.up = self.up.min(self.most_up());
    }

    /// The most the conversation can be scrolled up.
    fn most_up(&self) -> usize {
        let shown = layout::Layout::of(self).rows;
        decide::most_up(self.timeline.rows().len(), shown)
    }

    /// The clock has ticked: the moving sign moves, and time has gone by.
    fn ticked(&mut self) {
        self.ticking = false;
        self.ticks += 1;
        self.asked.quiet = self.asked.quiet.saturating_add(1);
        if self.sees_the_question() {
            self.asked.shown = self.asked.shown.saturating_add(1);
        }
        for at in 0..self.live.len() {
            self.keep_the_limit(at);
        }
    }

    /// Gives the box its size, when the window has another one.
    fn fit_composer(&mut self) {
        let rows = decide::box_rows(self.size.height.into());
        let columns = layout::Layout::columns(self).text;
        let columns = columns.saturating_sub(4).max(1);
        if self.composer.max_height != rows || self.composer.width() != columns {
            self.composer.max_height = rows;
            self.composer.set_width(columns);
        }
    }

    /// Draws all of it anew: after a new width, theme, thread or fold.
    fn redraw(&mut self) {
        self.timeline.clear();
        self.fold_page();
        self.refresh();
    }

    /// Gives it the way to be woken: the program that shows it.
    pub fn wake_with(link: &Link, program: tea::Sender<Message>) {
        let _ = link.0.set(program);
    }

    /// Where the program that shows it goes, once there is one.
    #[must_use]
    pub fn link(&self) -> Link {
        Link(Arc::clone(&self.news.wake))
    }

    /// Does `work` on a thread of its own; what it gives is news.
    fn apart(&self, work: impl FnOnce() -> News + Send + 'static) {
        let news = self.news.clone();
        std::thread::spawn(move || {
            news.send(work());
        });
    }

    fn tick(&mut self) -> tea::Cmd<Message> {
        let busy = self.live.iter().any(|l| l.talk.is_busy());
        if !busy || self.ticking {
            return tea::Cmd::none();
        }
        self.ticking = true;
        let every = Duration::from_millis(decide::TICK.into());
        tea::tick(every, |_| Message::Tick)
    }
}

/// However the screen ends, but by a kill: what the agents had said so far is
/// kept.
impl Drop for Screen {
    fn drop(&mut self) {
        for at in 0..self.live.len() {
            // Its process ends with it.
            let _ = self.live[at].talk.close();
            self.keep(at);
            self.tell_gone(at);
        }
    }
}

impl tea::Model for Screen {
    type Msg = Message;

    fn init(&mut self) -> tea::Cmd<Message> {
        let focus = self.composer.focus().map(Message::Composer);
        let ground = tea::request_background_color();
        tea::batch([focus, tea::raw(keys::FOLLOW), ground])
    }

    fn update(&mut self, msg: tea::Msg<Message>) -> tea::Cmd<Message> {
        let cmd = match msg {
            tea::Msg::App(Message::News) => {
                // First the sign, then the news: what comes between wakes again.
                self.news.woken.store(false, Ordering::Release);
                let news = self.heard.try_iter().collect();
                let chosen = self.chosen_in_list();
                let cmd = self.hear(news);
                self.choose_in_list(chosen.as_deref());
                cmd
            }
            tea::Msg::App(Message::Tick) => {
                self.ticked();
                tea::Cmd::none()
            }
            tea::Msg::App(Message::Ground) => tea::request_background_color(),
            tea::Msg::App(Message::Edited(path)) => {
                self.edited(&path);
                tea::Cmd::none()
            }
            other => self.person(other),
        };
        self.tell();
        self.refresh();
        tea::batch([cmd, self.tick()])
    }

    fn view(&self) -> tea::View {
        let frame = frame::draw(self);
        let mut view = tea::View::new(frame.lines.join("\n"))
            .with_alt_screen(true)
            .with_report_focus(true)
            .with_mouse_mode(tea::MouseMode::CellMotion)
            .with_window_title(self.window_title());
        if let Some((x, y)) = frame.cursor {
            view = view.with_cursor(tea::Cursor::new(x, y).with_blink(!self.world.still));
        }
        view
    }
}

#[cfg(test)]
mod tests;
