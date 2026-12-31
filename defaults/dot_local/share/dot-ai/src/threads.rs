// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The threads and where they are kept.
//!
//! A thread is two files in `$XDG_STATE_HOME/dot/ai/threads`: `ID.json`, the
//! line of the list (replaced whole), and `ID.jsonl`, what was said (only
//! ever added to). The list reads the first alone, so it opens as fast with
//! long threads; and a crash can cost the last line, never the thread.

use crate::changes::File;
use crate::decide::{cut_back, joined, later, rank};
use crate::json::Value;
use crate::limit::Amounts;
use crate::provider::{Access, Kind, Progress, Tool};
use crate::runlog::is_agent_name;
use std::fs::{self, OpenOptions, Permissions};
use std::io::{self, Seek, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};

/// One thing in a thread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Item {
    /// The person's message.
    User(String),
    /// The agent's answer.
    Agent(String),
    /// The agent's thinking.
    Thought(String),
    /// A tool call.
    Tool(Tool),
    /// What the turn changed: the trees before and after, and the files.
    Changes(String, String, Vec<File>),
    /// The turn took this many seconds.
    Worked(u64),
    /// Something the person has to know: a failure, a change of agent.
    Note(String),
}

/// The line of a thread in the list.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Head {
    /// Its name on disk.
    pub id: String,
    /// The first message, short; or what the person called it.
    pub title: String,
    /// The agent, by its name in the roster.
    pub agent: String,
    /// The model, or "" for the agent's own choice.
    pub model: String,
    /// What the agent may do unasked.
    pub access: Access,
    /// The project.
    pub folder: String,
    /// The branch it was on.
    pub branch: String,
    /// The agent's name for the session, to go on with it.
    pub session: String,
    /// Kept at the top.
    pub pinned: bool,
    /// Put away as finished.
    pub settled: bool,
    /// When something last happened, in seconds since 1970.
    pub updated: u64,
    /// What it may use before its agent is stopped.
    pub limit: Amounts,
    /// What it has used since the limit was set, or since it began.
    pub used: Amounts,
}

impl Head {
    /// The name of its project: the last part of its folder.
    #[must_use]
    pub fn project(&self) -> &str {
        self.folder.rsplit('/').next().unwrap_or_default()
    }

    /// This line, but where nothing was changed since it was `was`, what
    /// `theirs` says.
    fn join(&self, was: &Self, theirs: Self) -> Self {
        let text = |ours: &String, was: &String, theirs: String| {
            if ours == was { theirs } else { ours.clone() }
        };
        // A session is of one agent and its model: they go together.
        let of = |head: &Self| {
            let words = [&head.agent, &head.model, &head.session];
            words.map(String::clone)
        };
        let agent = if of(self) == of(was) {
            of(&theirs)
        } else {
            of(self)
        };
        let [agent, model, session] = agent;
        Self {
            id: self.id.clone(),
            title: text(&self.title, &was.title, theirs.title),
            agent,
            model,
            access: if self.access == was.access {
                theirs.access
            } else {
                self.access
            },
            folder: text(&self.folder, &was.folder, theirs.folder),
            branch: text(&self.branch, &was.branch, theirs.branch),
            session,
            pinned: joined(was.pinned, self.pinned, theirs.pinned),
            settled: joined(was.settled, self.settled, theirs.settled),
            updated: later(self.updated, theirs.updated),
            limit: if self.limit == was.limit {
                theirs.limit
            } else {
                self.limit
            },
            used: if self.used == was.used {
                theirs.used
            } else {
                self.used
            },
        }
    }

    fn value(&self) -> Value {
        Value::object([
            ("title", self.title.as_str().into()),
            ("agent", self.agent.as_str().into()),
            ("model", self.model.as_str().into()),
            ("access", self.access.word().into()),
            ("folder", self.folder.as_str().into()),
            ("branch", self.branch.as_str().into()),
            ("session", self.session.as_str().into()),
            ("pinned", self.pinned.into()),
            ("settled", self.settled.into()),
            ("updated", self.updated.into()),
            ("limit", self.limit.value()),
            ("used", self.used.value()),
        ])
    }

    fn from_value(id: &str, v: &Value) -> Option<Self> {
        let text = |key| v.get(key).as_str().to_owned();
        let head = Self {
            id: id.to_owned(),
            title: text("title"),
            agent: text("agent"),
            model: text("model"),
            access: Access::from_disk(v.get("access").as_str()),
            folder: text("folder"),
            branch: text("branch"),
            session: text("session"),
            pinned: v.get("pinned").is_true(),
            settled: v.get("settled").is_true(),
            updated: v.get("updated").as_u64().unwrap_or_default(),
            limit: Amounts::from_value(v.get("limit")),
            used: Amounts::from_value(v.get("used")),
        };
        // It becomes a word of a command, so it has to be a name.
        is_agent_name(&head.agent).then_some(head)
    }
}

/// The folder of the threads.
#[derive(Debug, Clone)]
pub struct Store {
    folder: PathBuf,
}

impl Store {
    /// The store in `folder`, made when something is first kept.
    #[must_use]
    pub fn new(folder: PathBuf) -> Self {
        Self { folder }
    }

    /// The threads: the pinned ones first, then the latest.
    #[must_use]
    pub fn heads(&self) -> Vec<Head> {
        let entries = fs::read_dir(&self.folder).into_iter().flatten().flatten();
        let read = |entry: fs::DirEntry| {
            let name = entry.file_name();
            self.head(name.to_str()?.strip_suffix(".json")?)
        };
        let mut heads: Vec<Head> = entries.filter_map(read).collect();
        sort(&mut heads);
        heads
    }

    /// What was said in a thread. A line that cannot be read is left out.
    #[must_use]
    pub fn items(&self, id: &str) -> Vec<Item> {
        let bytes = fs::read(self.folder.join(format!("{id}.jsonl"))).unwrap_or_default();
        let text = String::from_utf8_lossy(&bytes);
        text.lines()
            .filter_map(|line| item(&Value::parse(line)?))
            .collect()
    }

    /// The line of one thread, as it is on disk now.
    #[must_use]
    pub fn head(&self, id: &str) -> Option<Head> {
        let text = fs::read_to_string(self.folder.join(format!("{id}.json"))).ok()?;
        Head::from_value(id, &Value::parse(&text)?)
    }

    /// Keeps what was changed since the line was `was`. Another screen may
    /// show this thread as well: what that one changed stays. The answer is
    /// the line as it is on disk.
    ///
    /// # Errors
    ///
    /// What the system says when it cannot be written.
    pub fn update(&self, was: &Head, ours: &Head) -> io::Result<Head> {
        let theirs = self.head(&ours.id);
        let joined = theirs.map_or_else(|| ours.clone(), |theirs| ours.join(was, theirs));
        self.save(&joined)?;
        Ok(joined)
    }

    /// Keeps the line of the list, whole or not at all.
    ///
    /// # Errors
    ///
    /// What the system says when it cannot be written.
    pub fn save(&self, head: &Head) -> io::Result<()> {
        self.make_folder()?;
        // A name no other screen uses.
        let new = format!("{}.{}.new", head.id, std::process::id());
        let new = self.folder.join(new);
        let mut options = private();
        options.write(true).create(true).truncate(true);
        let written = options.open(&new).and_then(|mut file| {
            writeln!(file, "{}", head.value())?;
            file.sync_all()
        });
        written
            .and_then(|()| fs::rename(&new, self.folder.join(format!("{}.json", head.id))))
            .inspect_err(|_| _ = fs::remove_file(&new))
    }

    /// Adds to what was said: all of it, or nothing.
    ///
    /// # Errors
    ///
    /// What the system says when it cannot be written.
    pub fn append(&self, id: &str, items: &[Item]) -> io::Result<()> {
        if items.is_empty() {
            return Ok(());
        }
        self.make_folder()?;
        let path = self.folder.join(format!("{id}.jsonl"));
        // After a crash the last line may have no end: the next begins anew.
        let mut lines = if ends_in_a_line(&path) {
            String::new()
        } else {
            "\n".to_owned()
        };
        for item in items {
            lines.push_str(&line(item).to_string());
            lines.push('\n');
        }
        let file = private().append(true).create(true).open(path)?;
        let mut counted = Counted { file, written: 0 };
        let done = counted.write_all(lines.as_bytes());
        done.and_then(|()| counted.flush())
            .inspect_err(|_| _ = counted.take_back())
    }

    /// Removes a thread for good.
    ///
    /// # Errors
    ///
    /// What the system says when it cannot be removed.
    pub fn remove(&self, id: &str) -> io::Result<()> {
        fs::remove_file(self.folder.join(format!("{id}.json")))?;
        match fs::remove_file(self.folder.join(format!("{id}.jsonl"))) {
            Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
            _ => Ok(()),
        }
    }

    /// Only the person may read what they told an agent.
    fn make_folder(&self) -> io::Result<()> {
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(&self.folder)?;
        fs::set_permissions(&self.folder, Permissions::from_mode(0o700))
    }
}

/// A file that is added to, and how much was.
struct Counted {
    file: fs::File,
    written: u64,
}

impl Counted {
    /// Takes back what a write that stopped halfway left.
    fn take_back(&mut self) -> io::Result<()> {
        let (length, end) = (self.file.metadata()?.len(), self.file.stream_position()?);
        cut_back(length, end, self.written).map_or(Ok(()), |length| self.file.set_len(length))
    }
}

impl Write for Counted {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        let written = self.file.write(bytes)?;
        self.written += crate::lines::length(written);
        Ok(written)
    }

    /// Nothing is held back: each write is one of the file's own.
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// The order of the list: the pinned ones first, then the latest.
pub fn sort(heads: &mut [Head]) {
    heads.sort_by(|a, b| {
        let key = |h: &Head| (rank(h.pinned, h.settled), std::cmp::Reverse(h.updated));
        key(a).cmp(&key(b)).then_with(|| a.id.cmp(&b.id))
    });
}

fn private() -> OpenOptions {
    let mut options = OpenOptions::new();
    options.mode(0o600);
    options
}

fn ends_in_a_line(path: &Path) -> bool {
    use std::io::{Read, Seek, SeekFrom};
    let Ok(mut file) = fs::File::open(path) else {
        return true;
    };
    let mut last = *b"\n";
    if file.seek(SeekFrom::End(-1)).is_ok() {
        let _ = file.read(&mut last);
    }
    last == *b"\n"
}

const KINDS: [(Kind, &str); 5] = [
    (Kind::Read, "read"),
    (Kind::Edit, "edit"),
    (Kind::Run, "run"),
    (Kind::Fetch, "fetch"),
    (Kind::Other, "other"),
];

fn line(item: &Item) -> Value {
    let text = |kind: &str, text: &str| Value::object([("is", kind.into()), ("text", text.into())]);
    match item {
        Item::User(t) => text("user", t),
        Item::Agent(t) => text("agent", t),
        Item::Thought(t) => text("thought", t),
        Item::Note(t) => text("note", t),
        Item::Worked(seconds) => {
            Value::object([("is", "worked".into()), ("seconds", (*seconds).into())])
        }
        Item::Tool(t) => Value::object([
            ("is", "tool".into()),
            ("id", t.id.as_str().into()),
            (
                "kind",
                KINDS
                    .iter()
                    .find(|k| k.0 == t.kind)
                    .map_or("other", |k| k.1)
                    .into(),
            ),
            ("title", t.title.as_str().into()),
            ("output", t.output.as_str().into()),
            ("failed", (t.progress != Progress::Done).into()),
        ]),
        Item::Changes(before, after, files) => {
            let file = |f: &File| {
                Value::object([
                    ("path", f.path.as_str().into()),
                    ("added", f.added.into()),
                    ("removed", f.removed.into()),
                ])
            };
            Value::object([
                ("is", "changes".into()),
                ("before", before.as_str().into()),
                ("after", after.as_str().into()),
                ("files", Value::Array(files.iter().map(file).collect())),
            ])
        }
    }
}

fn item(v: &Value) -> Option<Item> {
    let text = |key| v.get(key).as_str().to_owned();
    Some(match v.get("is").as_str() {
        "user" => Item::User(text("text")),
        "agent" => Item::Agent(text("text")),
        "thought" => Item::Thought(text("text")),
        "note" => Item::Note(text("text")),
        "worked" => Item::Worked(v.get("seconds").as_u64()?),
        "tool" => {
            let failed = v.get("failed").is_true();
            let kind = KINDS.iter().find(|k| k.1 == v.get("kind").as_str());
            Item::Tool(Tool {
                id: text("id"),
                kind: kind.map_or(Kind::Other, |k| k.0),
                title: text("title"),
                output: text("output"),
                progress: if failed {
                    Progress::Failed
                } else {
                    Progress::Done
                },
            })
        }
        "changes" => {
            let file = |f: &Value| File {
                path: f.get("path").as_str().to_owned(),
                added: f.get("added").as_u64().unwrap_or_default(),
                removed: f.get("removed").as_u64().unwrap_or_default(),
            };
            let files = v.get("files").items().iter().map(file).collect();
            Item::Changes(text("before"), text("after"), files)
        }
        _ => return None,
    })
}

#[cfg(test)]
mod tests;
