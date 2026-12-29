// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the person sees and does: a list of threads, the conversation, and a
//! box to write in.
//!
//! [`Screen`] holds all of it. `work.rs` runs the threads, `keys.rs` hears the
//! person, `menu.rs` and `commands.rs` offer what can be done, and `frame.rs`
//! draws, from the state alone, so that a test can look at any of it.

mod commands;
mod composer;
mod frame;
mod keys;
mod layout;
pub mod markdown;
mod menu;
pub mod rich;
mod sidebar;
pub mod theme;
pub mod timeline;
mod work;

pub use commands::Command;

use crate::changes::File;
use crate::conversation::{Conversation, State, Step};
use crate::decide::{self, Moment};
use crate::process::{Process, Signal};
use crate::provider::{Access, Question};
use crate::threads::{Head, Store};
use menu::Menu;
use petitcarnets as tea;
use petitcarnets::bubbles::textarea;
use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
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
    /// Where the threads are.
    pub store: Store,
    /// The folder the person is in.
    pub folder: PathBuf,
    /// The agents that are installed.
    pub agents: Vec<Agent>,
    /// The skills there are, by name.
    pub skills: Vec<String>,
    /// The text of `palette.env`.
    pub palette: String,
    /// Whether to do without colours.
    pub plain: bool,
    /// The time, in seconds since 1970.
    pub now: fn() -> u64,
}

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
}

/// A message to the screen.
#[derive(Debug)]
pub enum Message {
    /// There is news.
    News,
    /// The moving sign moves on.
    Tick,
    /// A program that had the terminal has ended.
    Back,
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
    process: Option<Process>,
    /// Names its runs, so that a late word of an old process is not heard.
    run: u64,
    /// What waits for the snapshot before the turn.
    held: Option<Vec<Step>>,
    before: Option<String>,
    began: u64,
    /// The turn is over and its changes are being counted.
    counting: bool,
    /// It ended while the person looked elsewhere.
    unseen: bool,
    /// What the person has written and not sent.
    draft: String,
}

impl Live {
    fn new(talk: Conversation) -> Self {
        Self {
            talk,
            process: None,
            run: 0,
            held: None,
            before: None,
            began: 0,
            counting: false,
            unseen: false,
            draft: String::new(),
        }
    }
}

/// A long text over the conversation: a diff, or all of a question.
struct Page {
    title: String,
    lines: Vec<String>,
    from: usize,
}

/// What tells a yes from a letter that was meant for something else.
#[derive(Default)]
struct Asked {
    /// The question the thread shown waits on, with the thread's name.
    question: Option<(String, Question)>,
    /// The ticks since it came into sight.
    shown: u32,
    /// The ticks since a letter was typed.
    quiet: u32,
}

/// Where a [`Screen`] is told how to be woken.
pub struct Link(Arc<OnceLock<tea::Sender<Message>>>);

/// Which parts beside the conversation are shown.
struct Panes {
    sidebar: bool,
    panel: bool,
}

/// Where threads leave their news. The screen is woken once for all there is:
/// an agent that writes fast costs one frame, not a hundred.
#[derive(Clone)]
struct Outlet {
    to: Sender<News>,
    woken: Arc<AtomicBool>,
    wake: Arc<OnceLock<tea::Sender<Message>>>,
}

impl Outlet {
    fn send(&self, news: News) {
        let _ = self.to.send(news);
        if !self.woken.swap(true, Ordering::AcqRel)
            && let Some(wake) = self.wake.get()
        {
            wake.send(Message::News);
        }
    }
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
    /// The list: what is searched for, and the place in what is found.
    search: String,
    row: usize,
    panes: Panes,
    files: Vec<String>,
    /// One line to the person, until the next key.
    notice: String,
    /// Another Ctrl+C now quits.
    quitting: bool,
    focused: bool,
    asked: Asked,
    ticks: usize,
    ticking: bool,
    runs: u64,
    news: Outlet,
    heard: Receiver<News>,
}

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
            search: String::new(),
            row: 0,
            panes: Panes {
                sidebar: true,
                panel: true,
            },
            files: Vec::new(),
            notice: String::new(),
            quitting: false,
            focused: true,
            asked: Asked::default(),
            ticks: 0,
            ticking: false,
            runs: 0,
            news,
            heard,
        };
        let draft = Live::new(Conversation::new(screen.new_head(), Vec::new()));
        screen.live.push(draft);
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
            let seconds = (self.world.now)().saturating_sub(live.began);
            (MOVING[self.ticks % MOVING.len()], seconds)
        });
        let look = timeline::Look {
            columns: layout::Layout::columns(self).text,
            theme: &self.theme,
            open: &self.open,
            running,
        };
        self.timeline.draw(&live.talk.items, look);
        if self.up > 0 && before > 0 {
            self.up = (self.up + self.timeline.rows().len()).saturating_sub(before);
        }
        let rows = layout::Layout::of(self).rows;
        self.up = self.up.min(self.timeline.rows().len().saturating_sub(rows));
    }

    /// A question that is new here has not been in sight yet, nor has one in a
    /// window that the person has left.
    fn notice_question(&mut self) {
        let talk = &self.live[self.at].talk;
        let old = self.asked.question.as_ref();
        let old = old.map(|(thread, question)| (thread, question));
        let now = talk.questions.front().map(|q| (&talk.head.id, q));
        if !self.focused || old != now {
            self.asked.question = now.map(|(thread, q)| (thread.clone(), q.clone()));
            self.asked.shown = 0;
        }
    }

    /// What a letter typed now meets.
    fn moment(&self) -> Moment {
        let question = self.talk().questions.front();
        let is_covered = self.menu.is_some() || self.page.is_some();
        let is_drawn = !is_covered && frame::has_room(self) && self.shows_the_conversation();
        Moment {
            in_sight: question.is_some() && is_drawn && self.focused,
            box_is_ready: self.focus == Focus::Composer && self.composer.value().is_empty(),
            lasting: question.is_some_and(|q| q.lasting),
            shown: self.asked.shown,
            quiet: self.asked.quiet,
        }
    }

    fn shows_the_conversation(&self) -> bool {
        layout::Layout::columns(self).main > 0
    }

    /// The clock has ticked: the moving sign moves, and time has gone by.
    fn ticked(&mut self) {
        self.ticking = false;
        self.ticks += 1;
        self.asked.quiet = self.asked.quiet.saturating_add(1);
        if self.moment().in_sight {
            self.asked.shown = self.asked.shown.saturating_add(1);
        }
    }

    /// Gives the box its size, when the window has another one.
    fn fit_composer(&mut self) {
        let rows = layout::box_rows(self.size.height);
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

impl tea::Model for Screen {
    type Msg = Message;

    fn init(&mut self) -> tea::Cmd<Message> {
        let focus = self.composer.focus().map(Message::Composer);
        tea::batch([focus, tea::request_background_color()])
    }

    fn update(&mut self, msg: tea::Msg<Message>) -> tea::Cmd<Message> {
        let cmd = match msg {
            tea::Msg::App(Message::News) => {
                // First the sign, then the news: what comes between wakes again.
                self.news.woken.store(false, Ordering::Release);
                let news = self.heard.try_iter().collect();
                self.hear(news)
            }
            tea::Msg::App(Message::Tick) => {
                self.ticked();
                tea::Cmd::none()
            }
            other => self.person(other),
        };
        self.refresh();
        tea::batch([cmd, self.tick()])
    }

    fn view(&self) -> tea::View {
        let frame = frame::draw(self);
        let title = match self.talk().head.title.as_str() {
            "" => "dot ai".to_owned(),
            title => format!("{} · dot ai", rich::shown(title).replace('\n', " ")),
        };
        let mut view = tea::View::new(frame.lines.join("\n"))
            .with_alt_screen(true)
            .with_report_focus(true)
            .with_mouse_mode(tea::MouseMode::CellMotion)
            .with_window_title(title);
        if let Some((x, y)) = frame.cursor {
            view = view.with_cursor(tea::Cursor::new(x, y));
        }
        view
    }
}

/// What a thread's line says at its end, and whether it asks for the person.
fn status(state: State, unseen: bool) -> Option<&'static str> {
    match state {
        State::Asking => Some("Approval"),
        State::Working => Some("Working"),
        State::Failed => Some("Failed"),
        State::Idle => unseen.then_some("Done"),
    }
}

#[cfg(test)]
mod tests;
