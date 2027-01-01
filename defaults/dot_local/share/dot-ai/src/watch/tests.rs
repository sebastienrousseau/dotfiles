// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The records of the hooks, the table and the socket.

use super::*;
use crate::test_folder::Folder;
use std::cell::RefCell;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixDatagram;
use std::path::Path;
use std::time::{Duration, Instant, UNIX_EPOCH};

/// 2026-11-09T12:00:00Z.
const NOW: u64 = 1_794_225_600;

/// A record as `dot cli hook run` writes it.
fn record(agent: &str, session: &str, state: &str, event: &str) -> String {
    format!(
        r#"{{"schema":"cli/agent-event.v1","agent":"{agent}","session":"{session}","state":"{state}","event":"{event}","cwd":"/work/shop","time":"2026-11-09T11:59:00Z"}}"#
    )
}

fn parse(text: &str) -> Option<Event> {
    Event::parse(text.as_bytes())
}

/// The world of a test, whose runtime and state folders are in `folder`.
fn world(folder: &Folder, path: &str) -> Environment {
    let (run, state) = (folder.path("run"), folder.path("state"));
    let variables = [
        ("XDG_RUNTIME_DIR", run.as_str()),
        ("XDG_STATE_HOME", &state),
        ("PATH", path),
        ("TZ", "UTC"),
    ];
    Environment::fixed(&variables, "box", UNIX_EPOCH + Duration::from_secs(NOW))
}

#[test]
fn a_record_of_a_hook_is_read() {
    let event = parse(&record("codex", "th-1", "blocked", "PermissionRequest")).unwrap();
    let want = Event {
        agent: "codex".into(),
        session: "th-1".into(),
        state: "blocked".into(),
        event: "PermissionRequest".into(),
        folder: "/work/shop".into(),
        second: i64::try_from(NOW).unwrap() - 60,
    };
    assert_eq!(
        (event.key().as_str(), event.project()),
        ("codex/th-1", "shop")
    );
    assert_eq!(event, want);
    for (folder, project) in [("", "."), ("/", "/"), ("/a/b/", "b"), ("c", "c")] {
        assert_eq!(
            Event {
                folder: folder.into(),
                ..want.clone()
            }
            .project(),
            project
        );
    }
}

#[test]
fn what_is_no_record_is_refused() {
    let good = record("codex", "th-1", "idle", "Stop");
    let long = "x".repeat(129);
    let bad = [
        ("codex", "../codex"),
        ("codex", ""),
        ("codex", "Codex"),
        ("th-1", "../x"),
        ("th-1", ".x"),
        ("th-1", ""),
        ("th-1", long.as_str()),
        ("idle", "asleep"),
        ("event.v1", "event.v2"),
        ("2026-11-09T11:59:00Z", "yesterday"),
        ("\"/work/shop\"", "1"),
        ("}", ""),
        ("}", "}}"),
    ];
    assert!(parse(&good).is_some() && parse("").is_none());
    for (part, other) in bad {
        assert_eq!(
            parse(&good.replacen(part, other, 1)),
            None,
            "{part} as {other}"
        );
    }
}

#[test]
fn the_state_files_give_the_live_sessions() {
    let folder = Folder::new();
    let agents = "state/dot/cli/agents";
    let old = |time| record("codex", "old", "idle", "Stop").replace("2026-11-09T11:59", time);
    let files = [
        (
            "codex/a.json",
            record("codex", "a", "running", "PreToolUse"),
        ),
        (
            "claude/b.json",
            record("claude", "b", "blocked", "Notification"),
        ),
        (
            "codex/gone.json",
            record("codex", "gone", "gone", "SessionEnd"),
        ),
        ("codex/day.json", old("2026-11-08T12:00")),
        (
            "codex/part.json.tmp",
            record("codex", "part", "idle", "Stop"),
        ),
        ("codex/broken.json", "{".into()),
        (
            "codex/huge.json",
            record("codex", "huge", "idle", "Stop") + &" ".repeat(MAX_RECORD),
        ),
        ("codex/c.json", old("2026-11-08T12:01").replace("old", "c")),
        ("codex/folder.json/x", String::new()),
    ];
    for (name, text) in files {
        folder.write(&format!("{agents}/{name}"), text);
    }
    let mut keys: Vec<String> = live_events(&world(&folder, ""))
        .iter()
        .map(Event::key)
        .collect();
    keys.sort();
    assert_eq!(keys, ["claude/b", "codex/a", "codex/c"]);
}

#[test]
fn a_change_is_printed_and_a_blocked_session_notifies_once() {
    let folder = Folder::new();
    let environment = world(&folder, "");
    let posted = RefCell::new(Vec::new());
    let notify = |title, body| posted.borrow_mut().push((title, body));
    let mut watcher = Watcher {
        table: Table::default(),
        environment: &environment,
        notify: &notify,
    };
    let mut receive = |state, event| watcher.receive(record("codex", "t", state, event).as_bytes());
    assert_eq!(
        receive("running", "PreToolUse").unwrap(),
        "12:00:00 codex    running  shop  t\n"
    );
    assert_eq!(
        receive("running", "PostToolUse"),
        None,
        "the state is the same"
    );
    assert!(receive("blocked", "PermissionRequest").is_some());
    assert!(receive("running", "PreToolUse").is_some());
    assert!(receive("blocked", "Notification").is_some());
    assert_eq!(watcher.receive(b"not a record"), None);
    let want = (
        "dot ai: codex is blocked".to_owned(),
        "shop: waiting for permission".to_owned(),
    );
    assert_eq!(*posted.borrow(), [want], "at most one in thirty seconds");
}

#[test]
fn a_change_has_the_time_of_the_person_s_own_clock() {
    let variables = [("TZ", "Asia/Tokyo")];
    let now = UNIX_EPOCH + Duration::from_secs(NOW);
    let mut watcher = Watcher {
        table: Table::default(),
        environment: &Environment::fixed(&variables, "box", now),
        notify: &|_, _| {},
    };
    let line = watcher.receive(record("codex", "t", "idle", "Stop").as_bytes());
    assert!(line.unwrap().starts_with("21:00:00 "));
}

#[test]
fn a_session_notifies_again_after_thirty_seconds_or_once_it_was_gone() {
    let mut table = Table::default();
    let mut is_due = |key: &str, now| table.is_due(key.into(), now);
    assert_eq!(
        [
            is_due("a", 0),
            is_due("a", 29),
            is_due("b", 29),
            is_due("a", 30)
        ],
        [true, false, true, true]
    );
    let event = |state| parse(&record("codex", "t", state, "x")).unwrap();
    assert!(table.apply(event("blocked")) && table.is_due("codex/t".into(), 0));
    assert!(table.apply(event("gone")) && table.sessions.is_empty());
    assert!(
        table.apply(event("gone")),
        "a session nobody knew may go as well"
    );
    assert!(table.is_due("codex/t".into(), 1));
}

#[test]
fn a_project_name_never_acts_on_the_terminal() {
    let folder = Folder::new();
    let environment = world(&folder, "");
    let mut watcher = Watcher {
        table: Table::default(),
        environment: &environment,
        notify: &|_, _| {},
    };
    let text = record("codex", "t", "idle", "Stop").replace("shop", "s\\u001b]0;x\\u0007\\n");
    let line = watcher.receive(text.as_bytes()).unwrap();
    assert!(!line.trim_end().contains(char::is_control), "{line:?}");
}

#[test]
fn a_notification_is_given_to_the_desktops_program() {
    let folder = Folder::new();
    let name = if cfg!(target_os = "macos") {
        "osascript"
    } else {
        "notify-send"
    };
    let told = folder.path("told");
    folder.program(
        &format!("bin/{name}"),
        format!("#!/bin/sh\nprintf '%s|' \"$@\" >{told}.new && mv {told}.new {told}\n"),
    );
    let path = format!("{}:/usr/bin:/bin", folder.path("bin"));
    post(
        &world(&folder, &path),
        "--a title".into(),
        "a \"<b>&\"".into(),
    );
    wait_for(|| Path::new(&told).exists());
    assert!(
        fs::read_to_string(&told)
            .unwrap()
            .ends_with(if cfg!(target_os = "macos") {
                "|--|--a title|a \"<b>&\"|"
            } else {
                "--|--a title|a \"&lt;b&gt;&amp;\"|"
            })
    );
    // Without such a program there is none.
    post(&world(&folder, ""), "t".into(), "b".into());
}

fn wait_for(is_so: impl Fn() -> bool) {
    let start = Instant::now();
    while !is_so() {
        assert!(start.elapsed() < Duration::from_secs(20), "it never came");
        std::thread::sleep(Duration::from_millis(5));
    }
}

#[test]
fn a_socket_is_for_its_owner_and_goes_with_its_listener() {
    let folder = Folder::new();
    let environment = world(&folder, "/usr/bin:/bin");
    // One that a killed listener left behind, where others may enter.
    fs::create_dir_all(folder.at("run/dot")).unwrap();
    fs::set_permissions(folder.at("run/dot"), fs::Permissions::from_mode(0o755)).unwrap();
    let path = folder.at("run/dot/agent-events.sock");
    drop(UnixDatagram::bind(&path).unwrap());
    // A program that another test is starting may hold it a moment longer.
    wait_for(|| UnixDatagram::unbound().unwrap().connect(&path).is_err());
    let listener = Listener::open(&environment).unwrap();
    assert_eq!(listener.path(), path);
    let about = fs::metadata(folder.at("run/dot")).unwrap();
    assert_eq!(about.permissions().mode() & 0o777, 0o700);
    assert_eq!(
        fs::metadata(&path).unwrap().permissions().mode() & 0o777,
        0o600
    );
    assert_eq!(
        Listener::open(&environment).unwrap_err(),
        Refusal::Running(path.clone())
    );
    UnixDatagram::unbound()
        .unwrap()
        .send_to(b"hello", &path)
        .unwrap();
    let mut record = [0; 9];
    assert_eq!(
        (listener.receive(&mut record), &record[..5]),
        (Ok(5), &b"hello"[..])
    );
    drop(listener);
    assert!(!path.exists());
    // Without a shell nobody cleans up after a kill; an end still does.
    let listener = Listener::open(&world(&folder, "/nonexistent")).unwrap();
    drop(listener);
    assert!(!path.exists());
}

#[test]
fn a_socket_that_cannot_be_made_is_refused_with_the_reason() {
    let refusal = |variables: &[(&str, &str)]| match Listener::open(&Environment::fixed(
        variables, "box", UNIX_EPOCH,
    )) {
        Err(Refusal::Failed(why)) => why,
        other => panic!("{other:?}"),
    };
    assert_eq!(
        refusal(&[]),
        "no runtime dir: set XDG_RUNTIME_DIR or TMPDIR"
    );
    let folder = Folder::new();
    folder.write("file", "");
    let file = folder.path("file");
    assert_eq!(
        refusal(&[("TMPDIR", &file)]),
        format!("mkdir {file}/dot: not a directory")
    );
    let long = folder.path(&"d".repeat(120));
    assert!(refusal(&[("XDG_RUNTIME_DIR", &long)]).starts_with("listen unixgram "));
}

/// Takes the lines, and closes after so many.
struct Reader(Vec<u8>, usize, std::sync::mpsc::Sender<()>);

impl Write for Reader {
    fn write(&mut self, text: &[u8]) -> std::io::Result<usize> {
        if self.1 == 0 {
            return Err(std::io::ErrorKind::BrokenPipe.into());
        }
        self.1 -= 1;
        self.0.extend(text);
        let _ = self.2.send(());
        Ok(text.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

#[test]
fn a_watch_begins_with_the_state_files_and_follows_the_socket() {
    let folder = Folder::new();
    folder.write(
        "state/dot/cli/agents/codex/a.json",
        record("codex", "a", "running", "x"),
    );
    let environment = world(&folder, "/usr/bin:/bin");
    let socket = folder.at("run/dot/agent-events.sock");
    let (sender, lines) = std::sync::mpsc::channel();
    let mut out = Reader(Vec::new(), 2, sender);
    std::thread::scope(|scope| {
        let watch = scope.spawn(|| run(&environment, &mut out));
        lines.recv().unwrap();
        let mut second = Vec::new();
        run(&environment, &mut second).unwrap();
        let running = format!(
            "dot ai status --watch: already running on {}\n",
            socket.display()
        );
        assert_eq!(String::from_utf8(second).unwrap(), running);
        let from = UnixDatagram::unbound().unwrap();
        // Known already; then a change; then one nobody reads any more.
        for state in ["running", "idle", "running"] {
            from.send_to(record("codex", "a", state, "x").as_bytes(), &socket)
                .unwrap();
        }
        assert!(
            watch.join().unwrap().is_err(),
            "it ends when nobody reads it"
        );
    });
    let want = format!(
        "dot ai status --watch: 1 session(s), listening on {}\n12:00:00 codex    idle     shop  a\n",
        socket.display()
    );
    assert_eq!(String::from_utf8(out.0).unwrap(), want);
    assert!(!socket.exists());
}

#[test]
fn each_desktop_gets_the_words_and_no_more() {
    let words = |is_mac| notifier(is_mac, "-t".into(), "<b>&\"".into());
    let (program, given) = words(true);
    assert_eq!((program, given.len()), ("osascript", 9));
    let script = given[..6].concat();
    assert!(
        !script.contains("-t") && !script.contains("<b>"),
        "{script}"
    );
    assert_eq!(given[6..], ["--", "-t", "<b>&\""]);
    let (program, given) = words(false);
    assert_eq!(program, "notify-send");
    assert_eq!(given, ["--", "-t", "&lt;b&gt;&amp;\""]);
}

#[test]
fn an_event_may_say_more_than_is_known() {
    let text = record("codex", "t", "idle", "Stop");
    let more = text.replacen('{', r#"{"later":{"a":[1]},"#, 1);
    assert_eq!(Event::parse(more.as_bytes()), Event::parse(text.as_bytes()));
    assert!(Event::parse(more.as_bytes()).is_some());
}

#[test]
fn a_watch_that_nobody_reads_ends_and_tells_the_desktop_before() {
    let folder = Folder::new();
    let environment = world(&folder, "/usr/bin:/bin");
    let (sender, lines) = std::sync::mpsc::channel();
    let mut closed = Reader(Vec::new(), 0, sender.clone());
    assert!(run(&environment, &mut closed).is_err());
    let told = folder.path("told");
    let name = notifier(cfg!(target_os = "macos"), String::new(), String::new()).0;
    folder.program(&format!("bin/{name}"), format!("#!/bin/sh\n: >{told}\n"));
    let environment = world(&folder, &format!("{}:/usr/bin:/bin", folder.path("bin")));
    let socket = folder.at("run/dot/agent-events.sock");
    let mut out = Reader(Vec::new(), 2, sender);
    std::thread::scope(|scope| {
        let watch = scope.spawn(|| run(&environment, &mut out));
        lines.recv().unwrap();
        let from = UnixDatagram::unbound().unwrap();
        for session in ["a", "b"] {
            let text = record("codex", session, "blocked", "x");
            from.send_to(text.as_bytes(), &socket).unwrap();
        }
        assert!(watch.join().unwrap().is_err());
    });
    wait_for(|| fs::exists(&told).unwrap());
}

#[test]
fn what_a_screen_tells_is_read_like_the_record_of_a_hook() {
    let folder = Folder::new();
    fs::create_dir_all(folder.at("run/dot")).unwrap();
    let listens = UnixDatagram::bind(folder.at("run/dot/agent-events.sock")).unwrap();
    let environment = world(&folder, "");
    let state = folder.at("state");
    let board = Board::of(&environment);
    let second = i64::try_from(NOW).unwrap() - 60;
    let event = Event {
        agent: "codex".into(),
        session: "a-1".into(),
        state: "blocked".into(),
        event: "PermissionRequest".into(),
        folder: "/work/\"shop\"".into(),
        second,
    };
    board.tell(&event);
    assert_eq!(live_events(&environment), std::slice::from_ref(&event));
    let mut record = [0; 1024];
    let length = listens.recv(&mut record).unwrap();
    assert_eq!(Event::parse(&record[..length]), Some(event.clone()));
    let file = state.join("dot/cli/agents/codex/a-1.json");
    let mode = fs::metadata(&file).unwrap().permissions().mode();
    assert_eq!(mode & 0o777, 0o600, "for this user alone");

    Board::default().tell(&event);
    assert!(!Path::new("codex").exists(), "without a folder, nowhere");
    // No name of a file comes from what an agent says.
    let out = Event {
        session: "../out".into(),
        ..event.clone()
    };
    board.tell(&out);
    assert!(!state.join("dot/cli/agents/out.json").exists());
    let gone = Event {
        state: "gone".into(),
        ..event
    };
    board.tell(&gone);
    assert_eq!(live_events(&environment), []);
    let files = fs::read_dir(file.parent().unwrap()).unwrap().count();
    assert_eq!(files, 1, "nothing half written is left");
}
