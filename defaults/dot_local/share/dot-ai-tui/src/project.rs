// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Git in a project that an agent can write to.
//!
//! The agent works in a sandbox; git is run here, outside of it. So nothing in
//! the project may make git run a program, or read and write files that are
//! not the project's. The settings that could are turned off, and git is told
//! where the project is instead of being asked.

use crate::store;
use std::ffi::OsStr;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};

/// Settings that name a program to run.
const NO_PROGRAMS: [&str; 4] = ["-c", "core.fsmonitor=", "-c", "core.hooksPath=/dev/null"];

/// What git takes from the person's environment. The rest, such as `GIT_DIR`,
/// would lead it to another repository.
const KEPT: [&str; 4] = [
    "GIT_CONFIG_GLOBAL",
    "GIT_CONFIG_SYSTEM",
    "GIT_CONFIG_NOSYSTEM",
    "GIT_EXEC_PATH",
];

/// A git repository, and the folder it is of.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Project {
    /// The folder that holds `.git`.
    pub root: PathBuf,
    folder: PathBuf,
    git: PathBuf,
    common: PathBuf,
}

/// The first folder with an entry `.git`, from `folder` up.
fn root_of(folder: &Path) -> Option<PathBuf> {
    let mut above = folder.ancestors();
    let root = above.find(|at| fs::symlink_metadata(at.join(".git")).is_ok())?;
    Some(root.to_owned())
}

/// Whether git is told `name` of the person's environment.
fn is_kept(name: &OsStr) -> bool {
    let name = name.to_string_lossy();
    !name.starts_with("GIT_") || KEPT.contains(&name.as_ref())
}

fn command(folder: &Path) -> Command {
    let mut command = Command::new("git");
    for (name, _) in std::env::vars_os().filter(|(name, _)| !is_kept(name)) {
        command.env_remove(name);
    }
    command
        .args(NO_PROGRAMS)
        .current_dir(folder)
        .stdin(Stdio::null())
        .env("GIT_OPTIONAL_LOCKS", "0")
        // An object that is missing is not fetched: the project says how, and
        // that is a program too.
        .env("GIT_NO_LAZY_FETCH", "1")
        .env("GIT_ALLOW_PROTOCOL", "none");
    command
}

/// What it prints, or the last line of its complaint.
fn answer(command: &mut Command) -> Result<String, String> {
    fed(command, "")
}

/// The same, for a command that reads `text`.
fn fed(command: &mut Command, text: &str) -> Result<String, String> {
    let output = run(command, text).map_err(|error| error.to_string())?;
    if output.status.success() {
        return Ok(String::from_utf8_lossy(&output.stdout).into_owned());
    }
    let said = String::from_utf8_lossy(&output.stderr);
    Err(said.lines().last().unwrap_or("git failed").to_owned())
}

/// Runs it, and gives it `text` meanwhile: it may answer before it has read
/// all of it.
fn run(command: &mut Command, text: &str) -> std::io::Result<Output> {
    if text.is_empty() {
        return command.output();
    }
    command.stdin(Stdio::piped());
    let mut child = command
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    let stdin = child.stdin.take();
    std::thread::scope(|scope| {
        // One that fails says why itself.
        scope.spawn(|| stdin.map(|mut to| to.write_all(text.as_bytes())));
        child.wait_with_output()
    })
}

/// Whether the repository `git`, which a file `.git` in `root` points to, says
/// itself that it is of `root`. Another repository does not, and an agent
/// cannot write there.
fn points_back(git: &Path, common: &Path, root: &Path) -> bool {
    let leads_to = |path: &str, to: &Path| {
        fs::canonicalize(git.join(path.trim_end_matches('\n'))).is_ok_and(|at| at == to)
    };
    if git.parent() == Some(&common.join("worktrees")) {
        let back = fs::read_to_string(git.join("gitdir"));
        return back.is_ok_and(|path| leads_to(&path, &root.join(".git")));
    }
    // A submodule's.
    let mut words = command(root);
    words.args(["config", "--no-includes", "--get", "--file"]);
    let back = answer(words.arg(git.join("config")).arg("core.worktree"));
    git == common && back.is_ok_and(|path| leads_to(&path, root))
}

impl Project {
    /// The project `folder` is in; `None` where there is no repository, or
    /// one that leads elsewhere.
    #[must_use]
    pub fn of(folder: &Path) -> Option<Self> {
        let folder = fs::canonicalize(folder).ok()?;
        let root = root_of(&folder)?;
        let entry = root.join(".git");
        let words = ["rev-parse", "--path-format=absolute", "--git-dir"];
        let said = answer(command(&root).args(words).arg("--git-common-dir")).ok()?;
        let (git, common) = said.trim_end_matches('\n').split_once('\n')?;
        let (git, common) = (fs::canonicalize(git).ok()?, fs::canonicalize(common).ok()?);
        let kind = fs::symlink_metadata(&entry).ok()?;
        let is_its_own = if kind.is_file() {
            points_back(&git, &common, &root)
        } else {
            git == entry && common == entry
        };
        let objects = fs::symlink_metadata(common.join("objects")).ok()?;
        (is_its_own && objects.is_dir()).then_some(Self {
            root,
            folder,
            git,
            common,
        })
    }

    /// Git here, with an index of our own if one is given.
    fn command(&self, index: Option<&Index>) -> Command {
        let mut command = command(&self.folder);
        command
            .env("GIT_DIR", &self.git)
            .env("GIT_COMMON_DIR", &self.common)
            .env("GIT_WORK_TREE", &self.root);
        // What is written goes to a store of our own; what is there is read.
        if let Some(store) = store::of(&self.common) {
            let theirs = self.common.join("objects").to_string_lossy().into_owned();
            let quoted = theirs.replace('\\', "\\\\").replace('"', "\\\"");
            command
                .env("GIT_OBJECT_DIRECTORY", store)
                .env("GIT_ALTERNATE_OBJECT_DIRECTORIES", format!("\"{quoted}\""));
        }
        if let Some(index) = index {
            command.env("GIT_INDEX_FILE", &index.path);
            set_all(&mut command, &index.settings);
        }
        command
    }

    /// What git prints for `words`, or `None` when it fails.
    #[must_use]
    pub fn ask(&self, words: &[&str]) -> Option<String> {
        answer(self.command(None).args(words)).ok()
    }

    /// The same, with an index of our own.
    #[must_use]
    pub fn ask_with(&self, index: &Index, words: &[&str]) -> Option<String> {
        answer(self.command(Some(index)).args(words)).ok()
    }

    /// What git prints for `words` at the top of the project.
    #[must_use]
    pub fn ask_from_the_top(&self, words: &[&str]) -> Option<String> {
        let mut command = self.command(None);
        answer(command.current_dir(&self.root).args(words)).ok()
    }

    /// Adds the files at `paths` to `index`, whether git ignores them or not.
    /// One that has gone meanwhile is left out.
    #[must_use]
    pub fn add_to(&self, index: &Index, paths: &[String]) -> Option<()> {
        if paths.is_empty() {
            return Some(());
        }
        let mut command = self.command(Some(index));
        command.current_dir(&self.root);
        command.args(["update-index", "--add", "--remove", "-z", "--stdin"]);
        fed(&mut command, &paths.join("\0")).ok().map(drop)
    }

    /// Notes `text` with a tree. The same two have the same name again.
    #[must_use]
    pub fn note(&self, tree: &str, text: &str) -> Option<String> {
        let mut command = self.command(None);
        for who in ["AUTHOR", "COMMITTER"] {
            for (what, is) in [("NAME", "dot ai"), ("EMAIL", "none"), ("DATE", "@0 +0000")] {
                command.env(format!("GIT_{who}_{what}"), is);
            }
        }
        let name = fed(command.args(["commit-tree", tree]), &format!("{text}\n")).ok()?;
        Some(name.trim_end().to_owned())
    }

    /// The text noted with a tree; "" when there is none.
    #[must_use]
    pub fn noted(&self, name: &str) -> String {
        let commit = self.ask(&["cat-file", "commit", name]).unwrap_or_default();
        let text = commit.split_once("\n\n").map(|(_, text)| text);
        text.unwrap_or_default().trim_end_matches('\n').to_owned()
    }

    /// Makes sure that there is a place for what is written.
    #[must_use]
    pub fn prepare(&self) -> Option<()> {
        store::prepare(&self.common)
    }

    /// Writes the files at `paths` as they are in `tree`; the index stays as
    /// it is. When they are `private`, only their owner can read them.
    ///
    /// # Errors
    ///
    /// What git says when it cannot.
    pub fn restore(&self, tree: &str, paths: &[String], private: bool) -> Result<(), String> {
        let mut command = self.command(None);
        if private {
            command = behind_a_mask(&command);
        }
        set_all(&mut command, &self.no_filters());
        let source = format!("--source={tree}");
        command.args(["restore", "--worktree", &source, "--"]);
        answer(command.args(paths)).map(drop)
    }

    /// Makes a worktree at `path` on a new branch.
    ///
    /// # Errors
    ///
    /// What git says when it cannot be made.
    pub fn add_worktree(&self, path: &Path, branch: &str) -> Result<(), String> {
        let mut command = self.command(None);
        set_all(&mut command, &self.no_filters());
        command.args(["worktree", "add", "-b", branch]).arg(path);
        answer(&mut command).map(drop)
    }

    /// The settings that turn off each filter the project itself brings. Those
    /// of the person, such as git-lfs, stay.
    fn no_filters(&self) -> Vec<(String, &'static str)> {
        let names = r"^filter\..*\.(clean|smudge|process|required)$";
        let words = ["config", "--show-scope", "--name-only", "-z"];
        let words = [&words[..], &["--get-regexp", names]].concat();
        own_filters(&self.ask(&words).unwrap_or_default())
    }
}

/// The same command, whose files nobody else can read from the start.
fn behind_a_mask(git: &Command) -> Command {
    let mut command = Command::new("/bin/sh");
    command.args(["-c", r#"umask 077; exec git "$@""#, "git"]);
    command.args(git.get_args()).stdin(Stdio::null());
    if let Some(folder) = git.get_current_dir() {
        command.current_dir(folder);
    }
    for (name, value) in git.get_envs() {
        match value {
            Some(value) => command.env(name, value),
            None => command.env_remove(name),
        };
    }
    command
}

/// The project's own among `list`, a scope and a name in turn, each turned off.
fn own_filters(list: &str) -> Vec<(String, &'static str)> {
    let mut parts = list.split('\0');
    let mut settings = Vec::new();
    while let (Some(scope), Some(key)) = (parts.next(), parts.next()) {
        if matches!(scope, "local" | "worktree") {
            let is_flag = key.ends_with(".required");
            settings.push((key.to_owned(), if is_flag { "false" } else { "" }));
        }
    }
    settings
}

/// Gives git settings that win over all others.
fn set_all(command: &mut Command, settings: &[(String, &str)]) {
    command.env("GIT_CONFIG_COUNT", settings.len().to_string());
    for (i, (key, value)) in settings.iter().enumerate() {
        command.env(format!("GIT_CONFIG_KEY_{i}"), key);
        command.env(format!("GIT_CONFIG_VALUE_{i}"), value);
    }
}

/// An index of our own, gone when it is dropped, and the settings that turn
/// the project's filters off for it.
pub struct Index {
    path: PathBuf,
    settings: Vec<(String, &'static str)>,
}

impl Index {
    /// Beside the project's, and from a copy of it: git reads again only what
    /// has changed since. Without one, as in a new repository, it reads all.
    #[must_use]
    pub fn beside(project: &Project) -> Option<Self> {
        static COUNT: AtomicU64 = AtomicU64::new(0);
        let count = COUNT.fetch_add(1, Ordering::Relaxed);
        let name = format!("dot-ai-index-{}-{count}", std::process::id());
        let (real, path) = (project.git.join("index"), project.git.join(name));
        if let Ok(kind) = fs::symlink_metadata(&real) {
            // A link would be a copy of any file of the person's, put where
            // the agent can read it; and one laid at the new name would lead
            // the copy anywhere.
            let mut options = fs::OpenOptions::new();
            let options = options.write(true).create_new(true);
            let mut to = options.open(&path).ok().filter(|_| kind.is_file())?;
            let mut from = fs::File::open(&real).ok()?;
            let _ = std::io::copy(&mut from, &mut to);
        }
        let settings = project.no_filters();
        Some(Self { path, settings })
    }
}

impl Drop for Index {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

/// The branch `folder` is on, or "" where there is none. The file says it, so
/// that no program is started; only a store of another kind needs git.
#[must_use]
pub fn branch(folder: &Path) -> String {
    let Some(root) = fs::canonicalize(folder).ok().and_then(|f| root_of(&f)) else {
        return String::new();
    };
    let entry = root.join(".git");
    let git = fs::read_to_string(&entry).map_or(entry, |text| {
        root.join(text.trim_end().trim_start_matches("gitdir: "))
    });
    let head = fs::read_to_string(git.join("HEAD")).unwrap_or_default();
    match head.trim_end().strip_prefix("ref: refs/heads/") {
        Some(".invalid") => {
            let project = Project::of(folder);
            let name = project.and_then(|p| p.ask(&["branch", "--show-current"]));
            name.unwrap_or_default().trim_end().to_owned()
        }
        name => name.unwrap_or_default().to_owned(),
    }
}

#[cfg(test)]
#[path = "project_tests.rs"]
pub(crate) mod tests;
