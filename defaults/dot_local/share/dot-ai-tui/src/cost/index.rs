// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The cost index: every file that can say what a session cost, brought up to
//! date. A run reads only what was added since the one before it.

use super::ledger::{Context, Ledger, Source};
use super::store::{self, Ledgers};
use crate::calendar::{DAY, day_of};
use crate::environment::{Environment, seconds_of};
use crate::lines::{Lines, each_line};
use crate::zone::Zone;
use std::fs::{self, DirEntry, File};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, PoisonError};
use std::thread;

/// Less than this is read by one thread.
const SHARE: u64 = 2 << 20;

/// A file outside the window keeps its place in the index when it has a
/// request of the last days: a report of one day must not make the next one,
/// of thirty, read everything again.
const KEPT_DAYS: i64 = 31;

/// The most threads that read files.
const MAX_THREADS: usize = 8;

/// Where the files are.
#[derive(Debug, Clone)]
pub struct Places {
    /// Claude Code's `projects`.
    pub claude: PathBuf,
    /// Codex's `sessions`.
    pub codex: PathBuf,
    /// The gateway's logs.
    pub gateway: PathBuf,
    /// The index.
    pub index: PathBuf,
    /// The run log.
    pub runs: PathBuf,
}

impl Places {
    /// Where this user has them.
    #[must_use]
    pub fn of(environment: &Environment) -> Self {
        Self {
            claude: environment
                .folder("CLAUDE_CONFIG_DIR", ".claude")
                .join("projects"),
            codex: environment.folder("CODEX_HOME", ".codex").join("sessions"),
            gateway: environment
                .folder("XDG_STATE_HOME", ".local/state")
                .join("dot/ai/serve"),
            index: environment
                .folder("XDG_CACHE_HOME", ".cache")
                .join("dot/ai/cost-index.json"),
            runs: crate::runlog::path(environment),
        }
    }
}

/// A file with usage in it.
#[derive(Debug)]
struct Found {
    source: Source,
    path: PathBuf,
    size: u64,
    /// When it was last written.
    written: i64,
}

/// The days a report looks at.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Window {
    pub now: i64,
    pub days: i64,
}

/// The index brought up to date with every file written in the window, and
/// saved if that changed it. A failure to save only costs the next run time.
pub(crate) fn update(places: &Places, window: Window, zone: &Zone) -> Ledgers {
    let old = fs::read(&places.index).ok();
    let old = old.and_then(|text| store::parse(&text));
    let mut is_changed = old.is_none();
    let mut old = old.unwrap_or_default();
    let found = found_files(places, window, zone).into_iter();
    let mut jobs: Vec<Job> = found.map(|found| Job::new(found, &mut old)).collect();
    is_changed |= jobs.iter().any(|job| job.is_new);
    read_all(&mut jobs, zone);
    is_changed |= jobs.iter().any(|job| job.ledger.offset != job.start);
    let mut ledgers: Ledgers = jobs.into_iter().map(Job::named).collect();
    let recent = zone.date(zone.days_after(window.now, -KEPT_DAYS));
    let is_kept = |ledger: &Ledger| ledger.rows.values().any(|row| row.day >= recent);
    is_changed |= !old.values().all(is_kept);
    old.retain(|_, ledger| is_kept(ledger));
    if is_changed {
        save_with(&places.index, &mut ledgers, old);
    }
    ledgers
}

/// Saves the ledgers and those of files outside the window, which the report
/// does not need.
fn save_with(index: &Path, ledgers: &mut Ledgers, mut others: Ledgers) {
    let names: Vec<String> = others.keys().cloned().collect();
    ledgers.append(&mut others);
    let _ = store::save(index, ledgers);
    for name in names {
        ledgers.remove(&name);
    }
}

/// A file to bring up to date.
struct Job {
    found: Found,
    ledger: Ledger,
    /// How much of it was read before.
    start: u64,
    /// The index does not know it.
    is_new: bool,
}

impl Job {
    /// Goes on from the ledger `old` has of the file, unless the file is
    /// shorter now: then it was written anew.
    fn new(found: Found, old: &mut Ledgers) -> Self {
        let known = found.path.to_str().and_then(|path| old.remove(path));
        let known = known.filter(|ledger| ledger.offset <= found.size);
        let is_new = known.is_none();
        let mut ledger = known.unwrap_or_else(|| Ledger::new(found.source));
        ledger.size = found.size;
        let start = ledger.offset;
        Self {
            found,
            ledger,
            start,
            is_new,
        }
    }

    /// How much there is to read.
    fn len(&self) -> u64 {
        self.found.size.saturating_sub(self.start)
    }

    fn named(self) -> (String, Ledger) {
        (self.found.path.to_string_lossy().into_owned(), self.ledger)
    }
}

/// Reads what is new in each file, several at a time when there is much.
fn read_all(jobs: &mut [Job], zone: &Zone) {
    jobs.sort_by_key(|job| std::cmp::Reverse(job.len()));
    let new: u64 = jobs.iter().map(Job::len).sum();
    let processors = thread::available_parallelism().map_or(1, std::num::NonZero::get);
    let queue = Mutex::new(jobs.iter_mut());
    let read = || {
        let mut lines = Lines::new();
        loop {
            let job = queue.lock().unwrap_or_else(PoisonError::into_inner).next();
            let Some(job) = job else {
                return;
            };
            read_new(&job.found, &mut job.ledger, &mut lines, zone);
        }
    };
    thread::scope(|scope| {
        for _ in 1..readers(new, processors) {
            scope.spawn(read);
        }
        read();
    });
}

/// How many threads read `new` bytes on so many processors.
fn readers(new: u64, processors: usize) -> usize {
    let wanted = usize::try_from(new / SHARE).map_or(MAX_THREADS, |n| n.saturating_add(1));
    wanted.min(processors).min(MAX_THREADS)
}

fn read_new(found: &Found, ledger: &mut Ledger, lines: &mut Lines, zone: &Zone) {
    if found.size <= ledger.offset {
        return;
    }
    let Ok(file) = File::open(&found.path) else {
        return;
    };
    let name = found.path.file_stem().unwrap_or_default().to_string_lossy();
    let context = Context {
        zone,
        written: found.written,
        name: &name,
    };
    ledger.offset = lines.read(&file, ledger.offset, found.size, |text| {
        each_line(text, found.source.marks(), |line| {
            ledger.read_line(line, &context);
        });
    });
}

/// The files written in the window. Claude keeps a session's subagents in
/// `<project>/<session>/subagents/`; Codex keeps rollouts by the day they
/// began.
fn found_files(places: &Places, window: Window, zone: &Zone) -> Vec<Found> {
    let since = zone.days_after(window.now, -window.days);
    let mut out = Vec::new();
    let mut keep = |source: Source, folder: &Path, depth: usize| {
        each_transcript(folder, depth, &mut |entry| {
            out.extend(found_file(source, entry).filter(|found| found.written >= since));
        });
    };
    keep(Source::Claude, &places.claude, 3);
    // One that began up to two days earlier may go on in the window.
    let first = zone.day(zone.days_after(since, -2));
    let last = zone.day(zone.days_after(window.now, 1));
    for folder in folders_by_day(&places.codex, first..=last) {
        keep(Source::Codex, &folder, 0);
    }
    // The gateway's log, and those it set aside.
    each_transcript(&places.gateway, 0, &mut |entry| {
        if entry.file_name().as_encoded_bytes().starts_with(b"usage") {
            out.extend(found_file(Source::Gateway, entry).filter(|f| f.written >= since));
        }
    });
    out
}

fn found_file(source: Source, entry: &DirEntry) -> Option<Found> {
    let about = entry.metadata().ok().filter(fs::Metadata::is_file)?;
    let written = about.modified().map_or(0, seconds_of);
    Some(Found {
        source,
        path: entry.path(),
        size: about.len(),
        written,
    })
}

/// Gives `visit` each `.jsonl` in `folder`, down to `depth` levels below it.
pub(crate) fn each_transcript(folder: &Path, depth: usize, visit: &mut dyn FnMut(&DirEntry)) {
    for entry in fs::read_dir(folder).into_iter().flatten().flatten() {
        if entry.file_name().as_encoded_bytes().ends_with(b".jsonl") {
            visit(&entry);
        } else if depth > 0 && entry.file_type().is_ok_and(|kind| kind.is_dir()) {
            each_transcript(&entry.path(), depth - 1, visit);
        }
    }
}

/// The folders `<year>/<month>/<day>` below `root` that are in `days`. The
/// folders that are there are looked through, not the days: a report over a
/// century takes no longer.
pub(crate) fn folders_by_day(root: &Path, days: std::ops::RangeInclusive<i64>) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for (year, folder) in numbered_folders(root, 4) {
        for (month, folder) in numbered_folders(&folder, 2) {
            for (day, folder) in numbered_folders(&folder, 2) {
                if days.contains(&day_of(year, month, day)) {
                    out.push(folder);
                }
            }
        }
    }
    out
}

fn numbered_folders(folder: &Path, digits: usize) -> Vec<(i64, PathBuf)> {
    let numbered = |entry: DirEntry| {
        let name = entry.file_name().into_string().ok()?;
        let is_number = name.len() == digits && name.bytes().all(|b| b.is_ascii_digit());
        Some((name.parse().ok().filter(|_| is_number)?, entry.path()))
    };
    fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(numbered)
        .collect()
}

/// The longest window, in days: it begins before every file there is, and is
/// short enough to count its seconds.
pub(crate) const MAX_DAYS: i64 = 4_000_000;

const _: () = assert!(MAX_DAYS < i64::MAX / DAY);

/// The ledger, as text, of a file that is found again at each of `lengths`.
#[cfg(any(test, fuzzing))]
pub(crate) fn count_lines(kind: u8, text: &[u8], lengths: &[usize]) -> String {
    let source = [Source::Claude, Source::Codex, Source::Gateway][usize::from(kind % 3)];
    let (zone, mut ledger) = (Zone::default(), Ledger::new(source));
    let context = Context {
        zone: &zone,
        written: 0,
        name: "file",
    };
    let mut start = 0;
    for length in lengths {
        let new = &text[start..*length];
        let whole = crate::search::last_newline(new).map_or(0, |at| at + 1);
        each_line(&new[..whole], source.marks(), |line| {
            ledger.read_line(line, &context);
        });
        start += whole;
    }
    store::text_of(&Ledgers::from([("file".to_owned(), ledger)])).unwrap_or_default()
}

#[cfg(test)]
#[path = "index_tests.rs"]
mod tests;
