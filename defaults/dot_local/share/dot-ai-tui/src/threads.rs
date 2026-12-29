// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The threads and where they are kept.
//!
//! A thread is two files in `$XDG_STATE_HOME/dot-ai/threads`: `ID.json`, the
//! line of the list (replaced whole), and `ID.jsonl`, what was said (only
//! ever added to). The list reads the first alone, so it opens as fast with
//! long threads; and a crash can cost the last line, never the thread.

use crate::changes::File;
use crate::decide::{access_from_disk, rank};
use crate::json::Value;
use crate::provider::{Access, Kind, Progress, Tool};
use crate::runlog::is_agent_name;
use std::fs::{self, OpenOptions, Permissions};
use std::io::{self, Write};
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
}

impl Head {
    /// The name of its project: the last part of its folder.
    #[must_use]
    pub fn project(&self) -> &str {
        self.folder.rsplit('/').next().unwrap_or_default()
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
        ])
    }

    fn from_value(id: &str, v: &Value) -> Option<Self> {
        let text = |key| v.get(key).as_str().to_owned();
        let head = Self {
            id: id.to_owned(),
            title: text("title"),
            agent: text("agent"),
            model: text("model"),
            access: access_from_disk(Access::from_word(v.get("access").as_str())),
            folder: text("folder"),
            branch: text("branch"),
            session: text("session"),
            pinned: v.get("pinned").is_true(),
            settled: v.get("settled").is_true(),
            updated: v.get("updated").as_u64().unwrap_or_default(),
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
        let read = |path: PathBuf| {
            let id = path
                .file_name()?
                .to_str()?
                .strip_suffix(".json")?
                .to_owned();
            Head::from_value(&id, &Value::parse(&fs::read_to_string(&path).ok()?)?)
        };
        let mut heads: Vec<Head> = entries.filter_map(|e| read(e.path())).collect();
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

    /// Keeps the line of the list, whole or not at all.
    ///
    /// # Errors
    ///
    /// What the system says when it cannot be written.
    pub fn save(&self, head: &Head) -> io::Result<()> {
        self.make_folder()?;
        let new = self.folder.join(format!("{}.new", head.id));
        let mut file = private()
            .write(true)
            .create(true)
            .truncate(true)
            .open(&new)?;
        writeln!(file, "{}", head.value())?;
        file.sync_all()?;
        fs::rename(&new, self.folder.join(format!("{}.json", head.id)))
    }

    /// Adds to what was said.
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
        private()
            .append(true)
            .create(true)
            .open(path)?
            .write_all(lines.as_bytes())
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
mod tests {
    use super::*;
    use crate::test_folder::Folder;

    fn head(id: &str, updated: u64) -> Head {
        let (id, agent, title) = (id.to_owned(), "claude".to_owned(), "a \"b\"\nc".to_owned());
        Head {
            id,
            agent,
            title,
            updated,
            access: Access::Edits,
            ..Head::default()
        }
    }

    fn all_kinds() -> Vec<Item> {
        let file = File {
            path: "a b".into(),
            added: 3,
            removed: 1,
        };
        let tool = |kind, progress| {
            Item::Tool(Tool {
                id: "t".into(),
                kind,
                title: "ls".into(),
                output: "x\ny".into(),
                progress,
            })
        };
        vec![
            Item::User("hi\n\u{1b}[31m".into()),
            Item::Thought("hm".into()),
            tool(Kind::Run, Progress::Done),
            tool(Kind::Edit, Progress::Failed),
            Item::Agent("**yes**".into()),
            Item::Changes("t1".into(), "t2".into(), vec![file]),
            Item::Worked(134),
            Item::Note("stopped".into()),
        ]
    }

    #[test]
    fn a_thread_is_read_back_as_it_was_kept() {
        let folder = Folder::new();
        let store = Store::new(folder.path.join("deep/er"));
        assert_eq!(store.heads(), []);
        store.save(&head("a", 1)).unwrap();
        let (first, rest) = (&all_kinds()[..3], &all_kinds()[3..]);
        store.append("a", first).unwrap();
        store.append("a", rest).unwrap();
        store.append("a", &[]).unwrap();
        assert_eq!(store.heads(), [head("a", 1)]);
        assert_eq!(store.items("a"), all_kinds());
        assert_eq!(store.items("not-there"), []);
    }

    #[test]
    fn a_line_cut_by_a_crash_costs_only_itself() {
        let folder = Folder::new();
        let store = Store::new(folder.path.clone());
        store.append("a", &all_kinds()[..2]).unwrap();
        let path = folder.path.join("a.jsonl");
        let bytes = fs::read(&path).unwrap();
        fs::write(&path, &bytes[..bytes.len() - 5]).unwrap();
        store.append("a", &all_kinds()[6..]).unwrap();
        let kept = [
            all_kinds().remove(0),
            Item::Worked(134),
            Item::Note("stopped".into()),
        ];
        assert_eq!(store.items("a"), kept);
    }

    #[test]
    fn pinned_threads_come_first_and_settled_ones_last() {
        let folder = Folder::new();
        let store = Store::new(folder.path.clone());
        store.save(&head("old", 1)).unwrap();
        store.save(&head("new", 9)).unwrap();
        store
            .save(&Head {
                pinned: true,
                ..head("pin", 0)
            })
            .unwrap();
        store
            .save(&Head {
                settled: true,
                ..head("away", 99)
            })
            .unwrap();
        fs::write(folder.path.join("broken.json"), "{").unwrap();
        fs::write(folder.path.join("other.json"), "{}").unwrap();
        let ids: Vec<String> = store.heads().into_iter().map(|h| h.id).collect();
        assert_eq!(ids, ["pin", "new", "old", "away"]);
    }

    #[test]
    fn only_the_person_can_read_their_threads() {
        let folder = Folder::new();
        let store = Store::new(folder.path.join("threads"));
        store.save(&head("a", 1)).unwrap();
        store.append("a", &all_kinds()).unwrap();
        let mode = |p: &str| {
            fs::metadata(folder.path.join(p))
                .unwrap()
                .permissions()
                .mode()
                & 0o777
        };
        assert_eq!(
            (
                mode("threads"),
                mode("threads/a.json"),
                mode("threads/a.jsonl")
            ),
            (0o700, 0o600, 0o600)
        );
    }

    #[test]
    fn a_folder_others_could_read_is_closed_to_them() {
        let folder = Folder::new();
        let store = Store::new(folder.path.clone());
        fs::set_permissions(&folder.path, fs::Permissions::from_mode(0o755)).unwrap();
        store.append("a", &all_kinds()).unwrap();
        let mode = fs::metadata(&folder.path).unwrap().permissions().mode();
        assert_eq!(mode & 0o777, 0o700);
    }

    #[test]
    fn a_thread_file_cannot_give_full_access_or_name_an_option_as_agent() {
        let folder = Folder::new();
        let write = |id: &str, agent: &str| {
            let text = format!(r#"{{"agent":"{agent}","access":"full"}}"#);
            folder.write(&format!("{id}.json"), text);
        };
        for (id, agent) in [
            ("a", "claude"),
            ("b", "--help"),
            ("c", "../x"),
            ("d", "a\\u001b[2J"),
        ] {
            write(id, agent);
        }
        let heads = Store::new(folder.path.clone()).heads();
        assert_eq!((heads.len(), heads[0].id.as_str()), (1, "a"));
        assert_eq!(heads[0].access, Access::Supervised);
    }

    #[test]
    fn a_removed_thread_is_gone_with_all_it_said() {
        let folder = Folder::new();
        let store = Store::new(folder.path.clone());
        store.save(&head("a", 1)).unwrap();
        store.append("a", &all_kinds()).unwrap();
        store.remove("a").unwrap();
        assert_eq!(fs::read_dir(&folder.path).unwrap().count(), 0);
        assert!(store.remove("a").is_err());
        store.save(&head("empty", 1)).unwrap();
        store.remove("empty").unwrap();
    }
}
