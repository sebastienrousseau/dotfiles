// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A home of its own for each test, with transcripts as the agents write them.

use super::index::{Places, Window, update};
use super::ledger::Row;
use super::session::{Session, sessions_of};
use super::store::Ledgers;
use crate::environment::Environment;
use crate::test_folder::Folder;
use std::fs::File;
use std::io::Write;
use std::path::PathBuf;
use std::time::{Duration, UNIX_EPOCH};

/// 2026-11-09T12:00:00Z.
pub(super) const NOW: u64 = 1_794_225_600;

pub(super) struct Home(pub Folder);

impl Home {
    pub(super) fn new() -> Self {
        Self(Folder::new())
    }

    pub(super) fn environment(&self) -> Environment {
        let home = self.0.path("");
        let variables = [
            ("HOME", home.as_str()),
            ("PATH", "/usr/bin:/bin"),
            ("TZ", "UTC"),
        ];
        Environment::fixed(&variables, "box", UNIX_EPOCH + Duration::from_secs(NOW))
    }

    pub(super) fn places(&self) -> Places {
        Places::of(&self.environment())
    }

    /// Writes lines to a file in Claude Code's `projects`.
    pub(super) fn claude(&self, name: &str, lines: &[String]) -> PathBuf {
        self.0
            .write(&format!(".claude/projects/{name}.jsonl"), whole(lines))
    }

    /// Writes lines to a rollout of a day, such as `2026/11/09`.
    pub(super) fn codex(&self, day: &str, name: &str, lines: &[String]) -> PathBuf {
        self.0
            .write(&format!(".codex/sessions/{day}/{name}.jsonl"), whole(lines))
    }

    pub(super) fn gateway(&self, name: &str, lines: &[String]) -> PathBuf {
        self.0.write(
            &format!(".local/state/dot/ai/serve/{name}.jsonl"),
            whole(lines),
        )
    }

    /// Makes the run log with `sql`.
    pub(super) fn runs(&self, sql: &str) {
        let log = self.0.write(".local/share/dotfiles-ai.db", "");
        let mut sqlite = self.environment().program("sqlite3").unwrap();
        let made = sqlite
            .args(["-batch", "-init", "/dev/null"])
            .arg(log)
            .arg(sql)
            .output();
        assert!(made.unwrap().status.success(), "{sql}");
    }

    /// The index over thirty days.
    pub(super) fn index(&self) -> Ledgers {
        self.index_of(30)
    }

    pub(super) fn index_of(&self, days: i64) -> Ledgers {
        let environment = self.environment();
        let window = Window {
            now: environment.now_seconds(),
            days,
        };
        update(&self.places(), window, &environment.zone())
    }

    pub(super) fn session(&self, key: &str) -> Session {
        let sessions = sessions_of(&self.index());
        sessions
            .into_iter()
            .find(|s| s.key() == key)
            .unwrap_or_else(|| panic!("no session {key}"))
    }

    /// What `cost` prints.
    pub(super) fn report(&self, words: &str) -> Result<String, String> {
        let words: Vec<String> = words.split_whitespace().map(str::to_owned).collect();
        let mut out = Vec::new();
        super::run(&words, &self.environment(), &mut out)?;
        Ok(String::from_utf8(out).unwrap())
    }
}

fn whole(lines: &[String]) -> String {
    lines.iter().flat_map(|line| [line, "\n"]).collect()
}

pub(super) fn append(path: &PathBuf, text: &str) {
    File::options()
        .append(true)
        .open(path)
        .unwrap()
        .write_all(text.as_bytes())
        .unwrap();
}

/// One row of a session, by its day and model.
pub(super) fn row(session: &Session, day: &str, model: &str) -> Row {
    let key = (day.to_owned(), model.to_owned());
    session
        .rows
        .get(&key)
        .cloned()
        .unwrap_or_else(|| panic!("no row {key:?} in {session:?}"))
}

/// The cost and the requests of a session.
pub(super) fn total(session: &Session) -> (f64, i64) {
    let rows = session.rows.values();
    rows.fold((0.0, 0), |(usd, requests), row| {
        (usd + row.usd, requests + row.requests)
    })
}

pub(super) fn assert_near(want: f64, got: f64) {
    assert!((want - got).abs() < 1e-9, "want {want}, got {got}");
}

/// An answer of Claude, with these tokens: input, written for five minutes
/// and for an hour, read, output.
pub(super) fn answer(session: &str, id: &str, model: &str, time: &str, tokens: [i64; 5]) -> String {
    let [input, short, long, read, output] = tokens;
    let written = short + long;
    format!(
        r#"{{"type":"assistant","sessionId":"{session}","timestamp":"{time}","message":{{"id":"{id}","model":"{model}","content":[{{"type":"text","text":"never read"}}],"usage":{{"input_tokens":{input},"cache_creation_input_tokens":{written},"cache_read_input_tokens":{read},"output_tokens":{output},"cache_creation":{{"ephemeral_5m_input_tokens":{short},"ephemeral_1h_input_tokens":{long}}},"speed":"standard"}}}}}}"#
    )
}

/// What Claude Code says its run cost, per model, since 10:00 on November 9.
pub(super) fn run_state(models: &str) -> String {
    let start = 1_794_218_400_000_i64;
    format!(
        r#"{{"type":"cost-state","sessionId":"s1","startTime":{start},"modelUsage":{{{models}}}}}"#
    )
}

/// Codex's count of the session: all input, the cached part, output.
pub(super) fn count(time: &str, [input, cached, output]: [i64; 3]) -> String {
    format!(
        r#"{{"timestamp":"{time}","type":"event_msg","payload":{{"type":"token_count","info":{{"total_token_usage":{{"input_tokens":{input},"cached_input_tokens":{cached},"output_tokens":{output},"total_tokens":0}},"last_token_usage":{{"input_tokens":1}}}}}}}}"#
    )
}

pub(super) fn codex_line(kind: &str, payload: &str) -> String {
    format!(r#"{{"timestamp":"2026-11-09T08:00:00Z","type":"{kind}","payload":{payload}}}"#)
}
