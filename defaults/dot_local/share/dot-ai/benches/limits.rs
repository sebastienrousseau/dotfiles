// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! How long each feature of `dot ai` takes, with a limit: `cargo bench`
//! prints the median of each and ends with status 1 when one is over.
//! Everything happens in a folder of its own, with stand-ins for agents.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use dot_ai::changes::snapshot;
use dot_ai::cli;
use dot_ai::environment::Environment;
use dot_ai::provider::{Setup, wire};
use dot_ai::screen::{Agent, Screen, World};
use dot_ai::threads::{Head, Item, Store};
use dot_ai::undo::undo;
use petitcarnets::testing::TestProgram;
use petitcarnets::{Key, KeyCode};
use std::fmt::Write as _;
use std::fs;
use std::io::Write;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixDatagram;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};
use std::sync::mpsc::{Sender, channel};
use std::time::{Duration, Instant};

/// The features that were timed, and whether any took too long.
struct Report {
    /// `cargo bench` measures; `cargo test --benches` only runs each once,
    /// since a build for tests says nothing about time.
    measures: bool,
    /// How many times slower than a desktop this machine may be, from
    /// `DOT_BENCH_SLOWER`; each limit is multiplied by it.
    slower: u32,
    is_over: bool,
}

impl Report {
    fn new() -> Self {
        let measures = std::env::args().any(|word| word == "--bench");
        println!("{:<44} {:>10} {:>10}", "FEATURE", "MEDIAN", "LIMIT");
        Self {
            measures,
            slower: std::env::var("DOT_BENCH_SLOWER").map_or(1, |times| {
                times.parse().expect("DOT_BENCH_SLOWER is a whole number")
            }),
            is_over: false,
        }
    }

    /// Times `run` over and over; it gives the time of what counts.
    fn time(&mut self, name: &str, limit: Duration, mut run: impl FnMut() -> Duration) {
        let limit = limit * self.slower;
        let rounds = if self.measures { 21 } else { 1 };
        let mut times: Vec<Duration> = (0..rounds).map(|_| run()).collect();
        times.sort_unstable();
        let median = times[rounds / 2];
        let is_over = self.measures && median > limit;
        self.is_over |= is_over;
        let end = if is_over { "  too slow" } else { "" };
        println!("{name:<44} {median:>10.1?} {limit:>10.1?}{end}");
    }
}

/// The time `work` takes.
fn timed<T>(work: impl FnOnce() -> T) -> Duration {
    let start = Instant::now();
    std::hint::black_box(work());
    start.elapsed()
}

/// So many tenths of a millisecond. The limits are two to three times what
/// was measured on a desktop at work.
const fn tenths(number: u64) -> Duration {
    Duration::from_micros(number * 100)
}

const NOW: u64 = 1_800_000_000;

/// An agent that says 60 words, one every few milliseconds.
const AGENT: &str = r#"#!/bin/sh
while read -r line; do
  case "$line" in
    *'"user"'*)
      n=0
      while [ $n -lt 60 ]; do
        n=$((n + 1))
        printf '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"word%s. "}}}\n' $n
        sleep 0.02
      done
      echo '{"type":"result","subtype":"success"}' ;;
  esac
done
"#;

/// A folder that goes when the measuring ends.
struct Folder(PathBuf);

impl Folder {
    fn new() -> Self {
        let name = format!("dot-ai-bench-{}", std::process::id());
        let path = std::env::temp_dir().join(name);
        fs::create_dir(&path).expect("a new folder");
        Self(path)
    }

    fn world(&self, threads: &str) -> World {
        let program = self.0.join("dot");
        fs::write(&program, AGENT).expect("a stand-in");
        fs::set_permissions(&program, fs::Permissions::from_mode(0o700)).expect("its rights");
        let project = self.0.join("project");
        fs::create_dir_all(&project).expect("a project");
        World {
            program: program.to_string_lossy().into_owned(),
            itself: "true".into(),
            home: self.0.join("home"),
            store: Store::new(self.0.join(threads)),
            folder: project,
            agents: vec![Agent {
                name: "claude".into(),
                title: "Claude Code".into(),
            }],
            skills: Vec::new(),
            editor: "true".into(),
            stays_in: None,
            palette: String::new(),
            plain: false,
            still: true,
            board: dot_ai::watch::Board::default(),
            now: || NOW,
        }
    }

    /// Writes a thread of `items` that was used `ago` seconds before now.
    fn thread(&self, world: &World, id: &str, ago: u64, items: &[Item]) {
        let head = Head {
            id: id.into(),
            title: format!("Thread {id}"),
            agent: "claude".into(),
            folder: self.0.join("project").to_string_lossy().into_owned(),
            updated: NOW - ago,
            ..Head::default()
        };
        world.store.append(id, items).expect("its items");
        world.store.save(&head).expect("its line");
    }
}

impl Drop for Folder {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn show(world: World) -> TestProgram<Screen> {
    let screen = Screen::new(world, "");
    let link = screen.link();
    let test = TestProgram::new(screen, 140, 45);
    Screen::wake_with(&link, test.sender());
    test
}

/// Opens the thread at the top of the list.
fn open_first(test: &mut TestProgram<Screen>) {
    for code in [KeyCode::Tab, KeyCode::Home, KeyCode::Enter] {
        test.press(Key::new(code));
    }
}

fn threads(report: &mut Report, folder: &Folder) {
    let world = folder.world("many");
    folder.thread(&world, "t0", 0, &[Item::Worked(1)]);
    // Copies: each save waits for the disk, which would take minutes.
    let of = |name: &str| folder.0.join("many").join(name);
    let head = fs::read_to_string(of("t0.json")).expect("a line");
    for n in 1..2000 {
        let copy = head.replace("t0", &format!("t{n}"));
        let copy = copy.replace(&NOW.to_string(), &(NOW - n).to_string());
        fs::write(of(&format!("t{n}.json")), copy).expect("a copy");
    }
    report.time("the first frame, no thread", tenths(60), || {
        let world = folder.world("none");
        timed(|| show(world))
    });
    report.time("the first frame, 2,000 threads", tenths(300), || {
        let world = world.clone();
        timed(|| show(world))
    });
    let mut test = show(world);
    report.time("one key, 2,000 threads", tenths(25), || {
        timed(|| test.type_text("x"))
    });
}

fn conversation(report: &mut Report, folder: &Folder) {
    let world = folder.world("long");
    let items: Vec<Item> = (0..2500)
        .flat_map(|n| {
            [
                Item::User(format!("Question {n} about the parser")),
                Item::Agent(format!(
                    "Answer {n} with **strong words** and `code`.\n\n- a\n- b"
                )),
            ]
        })
        .collect();
    folder.thread(&world, "long", 1, &items);
    report.time("open a thread of 5,000 items", tenths(2000), || {
        let mut test = show(world.clone());
        let time = timed(|| open_first(&mut test));
        assert!(test.screen().text().contains("Answer 2499"));
        time
    });
    let mut test = show(world);
    open_first(&mut test);
    report.time("one key in 5,000 items", tenths(20), || {
        timed(|| test.type_text("x"))
    });
    test.press(Key::new(KeyCode::Enter));
    let mut said = 0;
    report.time("one streamed line in 5,000 items", tenths(25), || {
        said += 1;
        let said = format!("word{said}.");
        let start = Instant::now();
        while !test.screen().text().contains(&said) {
            assert!(start.elapsed() < Duration::from_secs(60), "no {said}");
            std::thread::sleep(Duration::from_millis(1));
            let time = timed(|| test.advance(Duration::from_millis(1)));
            if test.screen().text().contains(&said) {
                return time;
            }
        }
        // Two words came at once: the last frame stands for both.
        Duration::ZERO
    });
}

fn hostile(report: &mut Report, folder: &Folder) {
    let world = folder.world("hostile");
    let line = "[`*_".repeat(5000);
    folder.thread(&world, "signs", 1, &[Item::Agent(line)]);
    report.time("a line of 20,000 marks that never end", tenths(700), || {
        let mut test = show(world.clone());
        timed(|| open_first(&mut test))
    });
}

/// Transcripts as Claude Code leaves them: 200 sessions, 40,000 lines.
fn transcripts(home: &Path) {
    for session in 0..200 {
        let folder = home.join(format!(".claude/projects/p{}", session % 10));
        fs::create_dir_all(&folder).expect("a project");
        let mut text = String::new();
        for n in 0..100 {
            let _ = writeln!(
                text,
                r#"{{"type":"user","sessionId":"s{session}","message":{{"content":"{}"}}}}"#,
                "some words ".repeat(40)
            );
            let _ = writeln!(
                text,
                r#"{{"type":"assistant","sessionId":"s{session}","timestamp":"2027-01-14T10:00:00Z","message":{{"id":"m{session}-{n}","model":"claude-opus-5-5","usage":{{"input_tokens":10,"output_tokens":30}}}}}}"#
            );
        }
        fs::write(folder.join(format!("s{session}.jsonl")), text).expect("a transcript");
    }
}

fn commands(report: &mut Report, folder: &Folder) {
    let home = folder.0.join("home");
    transcripts(&home);
    let at = |name: &str| home.join(name).to_string_lossy().into_owned();
    let path = std::env::var("PATH").unwrap_or_default();
    let (all, cache, state) = (at(""), at("cache"), at("state"));
    let variables = [
        ("HOME", all.as_str()),
        ("XDG_CACHE_HOME", &cache),
        ("XDG_STATE_HOME", &state),
        ("PATH", &path),
        ("TZ", "UTC"),
    ];
    let time = std::time::UNIX_EPOCH + Duration::from_secs(NOW);
    let environment = Environment::fixed(&variables, "box", time);
    let run = |words: &[&str]| {
        let words: Vec<String> = words.iter().map(|w| (*w).to_owned()).collect();
        let mut out = Vec::new();
        let time = timed(|| cli::run(&words, &environment, &mut out).expect("it runs"));
        (time, String::from_utf8_lossy(&out).into_owned())
    };
    report.time("cost, first run, 40,000 lines", tenths(350), || {
        let _ = fs::remove_dir_all(&cache);
        let _ = fs::remove_dir_all(&state);
        let (time, out) = run(&["cost"]);
        assert!(out.contains("20k"), "{out}");
        time
    });
    report.time("cost, with its index", tenths(90), || run(&["cost"]).0);
    let event = [
        "--log-event",
        "vibe",
        "shop",
        "0",
        "1.5",
        "7",
        "2027-01-14T10:00:00Z",
    ];
    report.time("--log-event", tenths(700), || run(&event).0);

    watch(report, folder, &path);
}

/// What `watch` prints goes to whoever measures it.
struct Lines(Sender<String>);

impl Write for Lines {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        let _ = self.0.send(String::from_utf8_lossy(bytes).into_owned());
        Ok(bytes.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

/// From a record on the socket to the line about it. No session is blocked
/// here: that would post a notification.
fn watch(report: &mut Report, folder: &Folder, path: &str) {
    let run = folder.0.join("run");
    fs::create_dir(&run).expect("a folder");
    fs::set_permissions(&run, fs::Permissions::from_mode(0o700)).expect("its rights");
    let runtime = run.to_string_lossy().into_owned();
    let path = path.to_owned();
    let (to, lines) = channel();
    std::thread::spawn(move || {
        let variables = [("XDG_RUNTIME_DIR", runtime.as_str()), ("PATH", &path)];
        let time = std::time::UNIX_EPOCH + Duration::from_secs(NOW);
        let environment = Environment::fixed(&variables, "box", time);
        cli::run(&["watch".to_owned()], &environment, &mut Lines(to))
    });
    let patience = Duration::from_secs(20);
    lines.recv_timeout(patience).expect("it listens");
    let socket = UnixDatagram::unbound().expect("a socket");
    let mut states = ["running", "idle"].iter().cycle();
    report.time("watch: one record", tenths(1), || {
        let state = states.next().expect("a state");
        let record = format!(
            r#"{{"schema":"cli/agent-event.v1","agent":"codex","session":"t","state":"{state}","event":"Stop","cwd":"/work/shop","time":"2027-01-15T07:59:00Z"}}"#
        );
        timed(|| {
            let to = run.join("dot/agent-events.sock");
            socket.send_to(record.as_bytes(), to).expect("it is sent");
            let line = lines.recv_timeout(patience).expect("a line");
            assert!(line.contains(state), "{line}");
        })
    });
}

fn protocols(report: &mut Report) {
    for (name, agent, limit, line) in [
        (
            "Claude Code",
            "claude",
            tenths(25),
            r#"{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"some words"}}}"#,
        ),
        (
            "Codex",
            "codex",
            tenths(15),
            r#"{"method":"item/agentMessage/delta","params":{"delta":"some words"}}"#,
        ),
        (
            "ACP",
            "goose",
            tenths(30),
            r#"{"method":"session/update","params":{"update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"some words"}}}}"#,
        ),
        ("plain text", "aider", tenths(3), "some words"),
    ] {
        let mut agent = wire(agent, Setup::default());
        assert_eq!(agent.read(line).events.len(), 1, "{name}");
        report.time(&format!("{name}: 1,000 lines"), limit, || {
            timed(|| {
                for _ in 0..1000 {
                    std::hint::black_box(agent.read(line));
                }
            })
        });
    }
}

/// What a turn costs beside the agent: the project as it is, before and after.
fn files(report: &mut Report, folder: &Folder) {
    let project = folder.0.join("project");
    let git = |words: &[&str]| {
        let mut git = Command::new("git");
        let git = git.args(["-c", "user.name=t", "-c", "user.email=t@example.com"]);
        let done = git.args(words).current_dir(&project).status();
        assert!(done.is_ok_and(|status| status.success()), "git {words:?}");
    };
    for n in 0..2200 {
        let of = if n < 2000 { "src" } else { "local" };
        let path = project.join(format!("{of}/{}/{n}.txt", n % 20));
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, format!("{n}\n").repeat(200)).unwrap();
    }
    fs::write(project.join(".gitignore"), "/local/*/*\n").unwrap();
    git(&["init", "-q"]);
    git(&["add", "--all"]);
    git(&["commit", "-q", "-m", "x"]);
    dot_ai::store::keep_in(folder.0.join("snapshots"));
    let before = snapshot(&project).expect("a repository");
    report.time(
        "a snapshot of 2,000 files, 200 ignored",
        tenths(1000),
        || timed(|| snapshot(&project)),
    );
    report.time("undo a turn", tenths(3000), || {
        fs::write(project.join("local/3/2003.txt"), "agent\n").unwrap();
        let turn = (before.clone(), snapshot(&project).unwrap());
        timed(|| undo(&project, &[turn]).unwrap())
    });
}

fn main() -> ExitCode {
    let mut report = Report::new();
    let folder = Folder::new();
    threads(&mut report, &folder);
    conversation(&mut report, &folder);
    hostile(&mut report, &folder);
    commands(&mut report, &folder);
    files(&mut report, &folder);
    protocols(&mut report);
    ExitCode::from(u8::from(report.is_over))
}
