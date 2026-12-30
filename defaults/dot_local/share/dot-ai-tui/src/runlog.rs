// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The run log, `dotfiles-ai.db`: one row for each run of an agent. It is
//! read and written with the `sqlite3` program, so that no library is needed.

use crate::environment::Environment;
use crate::format::{fixed, whole_number};
use crate::sanitise::{clean, text_of};
use std::fs::{self, DirBuilder, OpenOptions, Permissions};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{ExitStatus, Stdio};

/// Where the run log is.
#[must_use]
pub fn path(environment: &Environment) -> PathBuf {
    environment
        .folder("XDG_DATA_HOME", ".local/share")
        .join("dotfiles-ai.db")
}

/// What `query` prints, cleaned, a line for each row; "" when there is no
/// log, no `sqlite3`, or it fails.
#[must_use]
pub fn answer(environment: &Environment, log: &Path, query: &str) -> String {
    if !log.exists() {
        return String::new();
    }
    let ran = environment.program("sqlite3").ok().and_then(|mut sqlite| {
        sqlite
            .args(["-batch", "-init", "/dev/null", "-noheader"])
            .arg(log)
            .arg(query);
        sqlite
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .ok()
    });
    let rows = ran
        .filter(|o| o.status.success())
        .map(|o| rows_of(&text_of(&o.stdout)));
    clean(&rows.unwrap_or_default()).into_owned()
}

/// `printed` without what a user's settings make `sqlite3` add.
fn rows_of(printed: &str) -> String {
    let is_row = |line: &&str| {
        let line = line.trim_start();
        !line.starts_with("Run Time:") && !line.starts_with('.')
    };
    let rows: Vec<&str> = printed.trim().lines().filter(is_row).collect();
    rows.join("\n").trim().to_owned()
}

/// Whether `name` is a plain agent's name: `^[a-z][a-z0-9-]{0,31}$`.
#[must_use]
pub fn is_agent_name(name: &str) -> bool {
    let plain = |b: u8| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-';
    name.len() <= 32
        && name.starts_with(|c: char| c.is_ascii_lowercase())
        && name.bytes().all(plain)
}

const TABLE: &str = "PRAGMA journal_mode=WAL; CREATE TABLE IF NOT EXISTS runs (id INTEGER PRIMARY \
KEY AUTOINCREMENT, ts TEXT NOT NULL DEFAULT '', delegate TEXT NOT NULL DEFAULT '', model TEXT NOT \
NULL DEFAULT '', project TEXT NOT NULL DEFAULT '', exit_code INTEGER DEFAULT 0, duration_secs REAL \
DEFAULT 0, prompt_words INTEGER DEFAULT 0, cost_usd REAL DEFAULT 0, joules REAL DEFAULT 0, gco2eq \
REAL DEFAULT 0);";

/// `--log-event`: adds one run to the log. Energy is not measured, so its
/// columns stay NULL.
///
/// # Errors
///
/// When an argument is missing, there is no `sqlite3`, or it fails.
pub fn log_event(arguments: &[String], environment: &Environment) -> Result<(), String> {
    let [provider, project, exit, seconds, words, time, ..] = arguments else {
        let words = "<provider> <project> <exit_code> <dur> <pw> <ts>";
        return Err(format!("usage: --log-event {words}"));
    };
    let [provider, project, time] = [provider, project, time].map(|s| clean(s).replace('\'', "''"));
    let seconds = fixed(seconds.parse().unwrap_or(0.0), 4);
    let (exit, words) = (whole_number(exit), whole_number(words));
    let sql = format!(
        "{TABLE} INSERT INTO runs (ts,delegate,model,project,exit_code,duration_secs,prompt_words,\
         joules,gco2eq) VALUES ('{time}','{provider}','{provider}','{project}',{exit},{seconds},\
         {words},NULL,NULL);"
    );
    let mut sqlite = environment.program("sqlite3")?;
    let log = path(environment);
    // A new machine may not have the folder; sqlite3 says so if it cannot be.
    let folder = log.parent().unwrap_or(&log);
    let _ = DirBuilder::new().recursive(true).mode(0o700).create(folder);
    make_private(&log);
    sqlite
        .args(["-batch", "-init", "/dev/null"])
        .arg(log)
        .arg(sql);
    sqlite
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    let status = sqlite.status().map_err(|e| format!("sqlite3: {e}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(failure(status))
    }
}

/// Keeps the log from others: it says what was worked on, and when. The files
/// that `sqlite3` lays beside it take its rights.
fn make_private(log: &Path) {
    let mut options = OpenOptions::new();
    let _ = options.write(true).create_new(true).mode(0o600).open(log);
    let _ = fs::set_permissions(log, Permissions::from_mode(0o600));
}

fn failure(status: ExitStatus) -> String {
    let code = status.code().map(|code| format!("exit status {code}"));
    code.unwrap_or_else(|| "sqlite3 was stopped by a signal".to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;
    use std::process::Command;
    use std::time::UNIX_EPOCH;

    fn in_folder(folder: &Folder) -> Environment {
        let home = folder.path("");
        Environment::fixed(
            &[("XDG_DATA_HOME", &home), ("PATH", "/usr/bin:/bin")],
            "box",
            UNIX_EPOCH,
        )
    }

    fn event(words: [&str; 6]) -> Vec<String> {
        words.map(str::to_owned).to_vec()
    }

    #[test]
    fn a_sqlite_that_cannot_be_run_says_why() {
        let folder = Folder::new();
        let sqlite = folder.write("bin/sqlite3", "#!/no/such/shell\n");
        fs::set_permissions(sqlite, Permissions::from_mode(0o755)).unwrap();
        let (home, bin) = (folder.path(""), folder.path("bin"));
        let variables = [("XDG_DATA_HOME", home.as_str()), ("PATH", &bin)];
        let environment = Environment::fixed(&variables, "box", UNIX_EPOCH);
        let run = event(["a", "b", "0", "1", "2", "t"]);
        let error = log_event(&run, &environment).unwrap_err();
        assert!(error.starts_with("sqlite3: "), "{error}");
    }

    #[test]
    fn a_logged_run_is_a_row_of_the_log() {
        let folder = Folder::new();
        let environment = in_folder(&folder);
        let run = event([
            "it's",
            "a\x1b[2J",
            "3",
            "1.23456",
            "x",
            "2026-11-09T09:00:00Z",
        ]);
        log_event(&run, &environment).unwrap();
        log_event(&event(["b", "c", "0", "nope", "7", "t"]), &environment).unwrap();
        let all = "SELECT * FROM runs;";
        assert_eq!(
            answer(&environment, &path(&environment), all),
            "1|2026-11-09T09:00:00Z|it's|it's|a\u{FFFD}[2J|3|1.2346|0|0.0||\n\
             2|t|b|b|c|0|0.0|7|0.0||"
        );
    }

    #[test]
    fn a_run_that_cannot_be_logged_says_why() {
        let folder = Folder::new();
        let run = event(["a", "b", "0", "1", "2", "t"]);
        let error = log_event(&run[..5], &in_folder(&folder)).unwrap_err();
        assert!(error.starts_with("usage: --log-event <provider>"));
        let error = log_event(&run, &Environment::fixed(&[], "", UNIX_EPOCH)).unwrap_err();
        assert_eq!(
            error,
            "exec: \"sqlite3\": executable file not found in $PATH"
        );
        folder.write(
            "dotfiles-ai.db",
            "this is not a database, and it is long enough to tell",
        );
        let error = log_event(&run, &in_folder(&folder)).unwrap_err();
        assert!(error.starts_with("exit status "), "{error}");
        let killed = Command::new("/bin/sh")
            .args(["-c", "kill -9 $$"])
            .status()
            .unwrap();
        assert_eq!(failure(killed), "sqlite3 was stopped by a signal");
    }

    #[test]
    fn a_log_that_is_not_there_has_no_rows() {
        let folder = Folder::new();
        let environment = in_folder(&folder);
        assert_eq!(answer(&environment, &path(&environment), "SELECT 1;"), "");
        folder.write("dotfiles-ai.db", "");
        assert_eq!(answer(&environment, &path(&environment), "SELECT 1;"), "1");
        assert_eq!(answer(&environment, &path(&environment), "nonsense"), "");
    }

    #[test]
    fn what_settings_add_is_no_row() {
        assert_eq!(
            rows_of("\n.mode list\na|b\n  Run Time: real 0.1\nc \n"),
            "a|b\nc"
        );
    }

    #[test]
    fn an_agent_has_a_plain_name() {
        for name in ["vibe", "a", "a-1", &"a".repeat(32)] {
            assert!(is_agent_name(name), "{name}");
        }
        for name in [
            "",
            "1a",
            "-a",
            "A",
            "a b",
            "a_b",
            "é",
            "a\n",
            &"a".repeat(33),
        ] {
            assert!(!is_agent_name(name), "{name}");
        }
    }

    #[test]
    fn only_the_person_can_read_the_log() {
        let folder = Folder::new();
        let environment = in_folder(&folder);
        let run = event(["a", "b", "0", "1", "2", "t"]);
        let log = path(&environment);
        let mode = || fs::metadata(&log).unwrap().permissions().mode() & 0o777;
        log_event(&run, &environment).unwrap();
        assert_eq!(mode(), 0o600, "a new one");
        fs::set_permissions(&log, Permissions::from_mode(0o644)).unwrap();
        log_event(&run, &environment).unwrap();
        assert_eq!(mode(), 0o600, "one that others could read");
        let count = "SELECT count(*) FROM runs;";
        assert_eq!(answer(&environment, &log, count), "2");
    }
}
