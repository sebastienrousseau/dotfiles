// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The screen with the real `dot` of this checkout: `dot ai start`, with its
//! sandbox and its policy, starts a stand-in agent of each protocol in a home
//! that is thrown away. No real agent is started and no prompt leaves.

#![forbid(unsafe_code)]
#![warn(missing_docs)]
#![cfg(unix)]

use dot_ai::screen::{Agent, Screen, World};
use dot_ai::threads::Store;
use dot_ai::watch::Board;
use petitcarnets::testing::TestProgram;
use petitcarnets::{Key, KeyCode};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Duration;

/// What every stand-in does once it was allowed to: it writes in the project
/// and tries to write outside it, then says how that went.
const ACT: &str = r#"
act() {
  echo made > made.txt
  if (echo no > "$HOME/outside.txt") 2>/dev/null; then side=open; else side=closed; fi
}
number() { printf '%s' "$1" | sed 's/.*"id":\([0-9]*\).*/\1/'; }
"#;

const CLAUDE: &str = r#"
while read -r line; do case "$line" in
  *initialize*) echo '{"type":"control_response","response":{"response":{"models":[]}}}' ;;
  *control_response*allow*) act
    echo '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"allowed, home is '$side'"}}}'
    echo '{"type":"result","subtype":"success"}' ;;
  *'"user"'*) echo '{"type":"system","subtype":"init","session_id":"s1","model":"m"}'
    echo '{"type":"control_request","request_id":"q","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"make made"}}}' ;;
esac; done
"#;

const CODEX: &str = r#"
while read -r line; do case "$line" in
  *'"initialize"'*) echo '{"id":'$(number "$line")',"result":{}}' ;;
  *'"model/list"'*) echo '{"id":'$(number "$line")',"result":{"data":[]}}' ;;
  *'"thread/start"'*) echo '{"id":'$(number "$line")',"result":{"thread":{"id":"t1"},"model":"m"}}' ;;
  *'"turn/start"'*) echo '{"id":'$(number "$line")',"result":{}}'
    echo '{"method":"turn/started","params":{"turn":{"id":"u1"}}}'
    echo '{"id":900,"method":"item/commandExecution/requestApproval","params":{"command":"make made","cwd":"/x"}}' ;;
  *'"id":900'*accept*) act
    echo '{"method":"item/agentMessage/delta","params":{"delta":"allowed, home is '$side'"}}'
    echo '{"method":"turn/completed","params":{"turn":{"id":"u1","status":"completed"}}}' ;;
esac; done
"#;

const ACP: &str = r#"
while read -r line; do case "$line" in
  *'"initialize"'*) echo '{"jsonrpc":"2.0","id":'$(number "$line")',"result":{"protocolVersion":1}}' ;;
  *'"session/new"'*) echo '{"jsonrpc":"2.0","id":'$(number "$line")',"result":{"sessionId":"s1"}}' ;;
  *'"session/prompt"'*) turn=$(number "$line")
    echo '{"jsonrpc":"2.0","id":900,"method":"session/request_permission","params":{"sessionId":"s1","toolCall":{"toolCallId":"c","title":"make made","kind":"execute"},"options":[{"optionId":"ok","name":"Allow","kind":"allow_once"},{"optionId":"no","name":"Reject","kind":"reject_once"}]}}' ;;
  *'"id":900'*'"ok"'*) act
    echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s1","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"allowed, home is '$side'"}}}}'
    echo '{"jsonrpc":"2.0","id":'$turn',"result":{"stopReason":"end_turn"}}' ;;
esac; done
"#;

struct Home(PathBuf);

impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn program(path: &Path, text: &str) {
    // Another process writes it: what a second test starts meanwhile would
    // else have it open, and the system runs no such file.
    let write = r#"printf %s "$2" >"$1" && chmod 700 "$1""#;
    let mut shell = Command::new("/bin/sh");
    shell.args(["-c", write, "sh"]).arg(path).arg(text);
    assert!(shell.status().unwrap().success());
}

/// The checkout, or `None` where only the crate was unpacked.
fn checkout() -> Option<PathBuf> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).ancestors().nth(4)?;
    root.join("bin/dot").is_file().then(|| root.to_path_buf())
}

/// Whether this system can hold a program in a sandbox, as `dot` asks for.
fn sandbox_works() -> bool {
    let tries: [&[&str]; 2] = [
        &["bwrap", "--ro-bind", "/", "/", "true"],
        &["sandbox-exec", "-p", "(version 1)(allow default)", "true"],
    ];
    let works = |words: &&[&str]| {
        let run = Command::new(words[0]).args(&words[1..]).output();
        run.is_ok_and(|o| o.status.success())
    };
    tries.iter().any(works)
}

/// Sends a message to `agent`, allows what it asks, and gives the last picture
/// and what became of the home and the project.
fn turn(agent: &str, script: &str) -> Option<(String, Home)> {
    let root = checkout()?;
    if !sandbox_works() {
        // Loud in CI, where the sandbox has a job of its own.
        eprintln!("skipped: this system has no sandbox for {agent}");
        return None;
    }
    let base = std::env::temp_dir().join(format!("dot-real-{agent}-{}", std::process::id()));
    let home = Home(base.clone());
    for folder in ["home/.local/bin", "bin", "project"] {
        fs::create_dir_all(base.join(folder)).unwrap();
    }
    let git = Command::new("git")
        .arg("-C")
        .arg(base.join("project"))
        .args(["init", "-q"])
        .status();
    assert!(git.unwrap().success());
    let version = r#"case "$1" in --version) echo "9.9.9"; exit 0 ;; esac"#;
    let stand_in = format!("#!/bin/sh\n{version}\n{ACT}{script}");
    program(&base.join("home/.local/bin").join(agent), &stand_in);
    let (at, dot) = (base.display(), root.join("bin/dot"));
    let start = format!(
        "#!/bin/sh\nunset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_DATA_HOME\n\
         export HOME='{at}/home' PATH='{at}/home/.local/bin':\"$PATH\"\nexec '{}' \"$@\"\n",
        dot.display()
    );
    program(&base.join("bin/dot"), &start);
    // For all tests here: the first one says where.
    dot_ai::store::keep_in(Path::new(env!("CARGO_TARGET_TMPDIR")).join("snapshots"));
    let world = World {
        program: base.join("bin/dot").to_string_lossy().into_owned(),
        itself: "true".into(),
        home: base.join("home"),
        store: Store::new(base.join("threads")),
        folder: base.join("project"),
        agents: vec![Agent {
            name: agent.into(),
            title: agent.into(),
        }],
        skills: Vec::new(),
        editor: "true".into(),
        stays_in: None,
        palette: String::new(),
        plain: true,
        still: false,
        board: Board::default(),
        now: || 1,
    };
    let screen = Screen::new(world, "");
    let link = screen.link();
    let mut test = TestProgram::new(screen, 120, 40);
    Screen::wake_with(&link, test.sender());
    test.type_text("please make it");
    test.press(Key::new(KeyCode::Enter));
    wait(&mut test, "Approval needed");
    for _ in 0..10 {
        test.advance(Duration::from_millis(100));
    }
    test.type_text("y");
    wait(&mut test, "made.txt");
    Some((test.screen().text(), home))
}

fn wait(test: &mut TestProgram<Screen>, what: &str) {
    for _ in 0..6000 {
        if test.screen().text().contains(what) {
            return;
        }
        std::thread::sleep(Duration::from_millis(5));
        test.advance(Duration::from_millis(5));
    }
    panic!("no {what:?} in:\n{}", test.screen().text());
}

fn works_in_its_sandbox(agent: &str, script: &str) {
    let Some((picture, home)) = turn(agent, script) else {
        return;
    };
    assert!(picture.contains("allowed, home is closed"), "{picture}");
    assert!(home.0.join("project/made.txt").is_file(), "{picture}");
    assert!(!home.0.join("home/outside.txt").exists(), "{picture}");
}

#[test]
fn claude_code_works_through_the_real_dot() {
    works_in_its_sandbox("claude", CLAUDE);
}

#[test]
fn codex_works_through_the_real_dot() {
    works_in_its_sandbox("codex", CODEX);
}

#[test]
fn an_agent_of_the_client_protocol_works_through_the_real_dot() {
    works_in_its_sandbox("goose", ACP);
}
