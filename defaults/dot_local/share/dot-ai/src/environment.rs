// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a command needs to know of the world: the variables, the clock and
//! the machine's name. Tests make their own.

use crate::zone::Zone;
use std::collections::HashMap;
use std::ffi::OsStr;
use std::fmt;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

type Clock = Box<dyn Fn() -> SystemTime + Send + Sync>;

/// The world around a command.
pub struct Environment {
    variables: HashMap<String, String>,
    clock: Clock,
    host: Option<String>,
}

impl fmt::Debug for Environment {
    /// Without the variables: some hold keys.
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Environment")
            .field("host", &self.host)
            .finish_non_exhaustive()
    }
}

impl Environment {
    /// The process's own.
    #[must_use]
    pub fn current() -> Self {
        let text = |s: &OsStr| s.to_string_lossy().into_owned();
        Self {
            variables: std::env::vars_os()
                .map(|(k, v)| (text(&k), text(&v)))
                .collect(),
            clock: Box::new(SystemTime::now),
            host: None,
        }
    }

    /// One made by hand: these variables and no others, this machine's name,
    /// and a clock that stands still.
    #[must_use]
    pub fn fixed(variables: &[(&str, &str)], host: &str, now: SystemTime) -> Self {
        Self {
            variables: variables
                .iter()
                .map(|(k, v)| ((*k).into(), (*v).into()))
                .collect(),
            clock: Box::new(move || now),
            host: Some(host.to_owned()),
        }
    }

    /// A variable; one that is empty counts as not set.
    #[must_use]
    pub fn variable(&self, name: &str) -> Option<&str> {
        self.variables
            .get(name)
            .map(String::as_str)
            .filter(|v| !v.is_empty())
    }

    /// The time.
    #[must_use]
    pub fn now(&self) -> SystemTime {
        (self.clock)()
    }

    /// The time, in seconds since 1970.
    #[must_use]
    pub fn now_seconds(&self) -> i64 {
        seconds_of(self.now())
    }

    /// The local time zone.
    #[must_use]
    pub fn zone(&self) -> Zone {
        Zone::local(self.variables.get("TZ").map(String::as_str))
    }

    /// The machine's name, up to its first dot.
    #[must_use]
    pub fn host(&self) -> String {
        let name = self.host.clone().unwrap_or_else(|| host_name(HOST_NAME));
        name.split('.').next().unwrap_or_default().trim().to_owned()
    }

    /// The folder `variable` names, or `otherwise` in the home folder.
    #[must_use]
    pub fn folder(&self, variable: &str, otherwise: &str) -> PathBuf {
        let in_home = || Path::new(self.variable("HOME").unwrap_or_default()).join(otherwise);
        let folder = self.variable(variable).map_or_else(in_home, PathBuf::from);
        // One spelling for each folder: the cost index knows files by path.
        folder.components().collect()
    }

    /// The program `name` on `PATH`, ready to run.
    ///
    /// # Errors
    ///
    /// When there is no such program.
    pub fn program(&self, name: &str) -> Result<Command, String> {
        self.programs(name)
            .next()
            .map(Command::new)
            .ok_or_else(|| format!("exec: \"{name}\": executable file not found in $PATH"))
    }

    /// Every program `name` on `PATH`, in its order.
    pub fn programs(&self, name: &str) -> impl Iterator<Item = PathBuf> {
        let runs = |path: &PathBuf| {
            fs::metadata(path).is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
        };
        let folders = std::env::split_paths(self.variable("PATH").unwrap_or_default());
        let found = folders.filter(|f| f.is_absolute()).map(|f| f.join(name));
        found.filter(runs).collect::<Vec<_>>().into_iter()
    }
}

/// A time in seconds since 1970, rounded down.
#[must_use]
pub fn seconds_of(time: SystemTime) -> i64 {
    let whole = |s: u64| i64::try_from(s).unwrap_or(i64::MAX);
    match time.duration_since(UNIX_EPOCH) {
        Ok(after) => whole(after.as_secs()),
        Err(before) => {
            let before = before.duration();
            -whole(before.as_secs()) - i64::from(before.subsec_nanos() > 0)
        }
    }
}

/// Where Linux keeps the name of this machine.
const HOST_NAME: &str = "/proc/sys/kernel/hostname";

/// The name the kernel has for this machine; elsewhere than on Linux,
/// `uname` tells it.
fn host_name(file: &str) -> String {
    fs::read_to_string(file).unwrap_or_else(|_| {
        let answer = Command::new("uname").arg("-n").output();
        answer
            .map(|a| String::from_utf8_lossy(&a.stdout).into_owned())
            .unwrap_or_default()
    })
}

/// What the system says of an error, without its number.
#[must_use]
pub fn reason(error: &std::io::Error) -> String {
    let text = error.to_string();
    text.split(" (os error")
        .next()
        .unwrap_or_default()
        .to_lowercase()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    fn with(variables: &[(&str, &str)]) -> Environment {
        Environment::fixed(
            variables,
            "box.example.org",
            UNIX_EPOCH + Duration::from_secs(5),
        )
    }

    #[test]
    fn a_made_environment_holds_what_it_was_given() {
        let e = with(&[("A", "1"), ("B", ""), ("TZ", "UTC")]);
        assert_eq!(
            (e.variable("A"), e.variable("B"), e.variable("C")),
            (Some("1"), None, None)
        );
        assert_eq!(
            (e.host().as_str(), e.now_seconds(), e.zone().offset(0)),
            ("box", 5, 0)
        );
        let shown = r#"Environment { host: Some("box.example.org"), .. }"#;
        assert_eq!(format!("{e:?}"), shown, "no variable is shown");
    }

    #[test]
    fn a_machine_without_the_kernel_s_file_has_the_same_name() {
        let name = host_name("/no/such/file");
        assert_ne!(name.trim(), "");
        assert_eq!(name.trim(), host_name(HOST_NAME).trim());
        let folder = crate::test_folder::Folder::new();
        let file = folder.write("name", "box\n");
        assert_eq!(host_name(file.to_str().unwrap()), "box\n");
    }

    #[test]
    fn the_own_environment_has_a_clock_and_a_name() {
        let e = Environment::current();
        assert!(e.now_seconds() > 1_700_000_000);
        assert!(!e.host().is_empty() && !e.host().contains('.'));
        assert!(e.variable("PATH").is_some());
    }

    #[test]
    fn a_folder_is_the_variables_or_in_the_home() {
        let e = with(&[("HOME", "/h/"), ("CODEX_HOME", "/x//y/")]);
        assert_eq!(e.folder("CODEX_HOME", ".codex"), Path::new("/x/y"));
        assert_eq!(e.folder("OTHER", ".codex").to_str(), Some("/h/.codex"));
        assert_eq!(with(&[]).folder("OTHER", ".codex"), Path::new(".codex"));
    }

    #[test]
    fn a_program_that_is_missing_is_named() {
        let e = with(&[("PATH", "relative:/nonexistent:/etc:/bin:/usr/bin")]);
        assert!(e.program("sh").is_ok());
        assert!(e.program("passwd-that-is-not-there").is_err());
        let error = with(&[]).program("sh").unwrap_err();
        assert_eq!(error, "exec: \"sh\": executable file not found in $PATH");
    }

    #[test]
    fn a_time_before_1970_is_rounded_down() {
        assert_eq!(seconds_of(UNIX_EPOCH - Duration::from_millis(1500)), -2);
        assert_eq!(seconds_of(UNIX_EPOCH - Duration::from_secs(1)), -1);
        assert_eq!(seconds_of(UNIX_EPOCH + Duration::from_millis(1500)), 1);
    }

    #[test]
    fn a_reason_is_given_without_its_number() {
        assert_eq!(
            reason(&fs::read("/nonexistent").unwrap_err()),
            "no such file or directory"
        );
    }
}
