// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The sessions in use, as their transcripts grow.

use super::*;
use crate::test_folder::{Folder, set_written};
use std::io::Write;
use std::time::UNIX_EPOCH;

/// 2026-11-09T12:00:00Z.
const NOW: u64 = 1_794_225_600;
const DAY: &str = "codex/2026/11/09";

fn at(seconds: u64) -> SystemTime {
    UNIX_EPOCH + Duration::from_secs(seconds)
}

struct Desk {
    folder: Folder,
    scanner: Scanner,
}

impl Desk {
    fn new() -> Self {
        let folder = Folder::new();
        let roots = Roots {
            claude: folder.at("claude"),
            codex: folder.at("codex"),
        };
        Self {
            folder,
            scanner: Scanner::new(roots, Zone::default()),
        }
    }

    /// Adds text to a transcript, written `NOW`.
    fn add(&self, name: &str, text: &str) {
        let path = self.folder.at(name);
        if !path.exists() {
            self.folder.write(name, "");
        }
        File::options()
            .append(true)
            .open(&path)
            .unwrap()
            .write_all(text.as_bytes())
            .unwrap();
        set_written(&path, NOW);
    }

    fn add_lines(&self, name: &str, lines: &[&str]) {
        self.add(name, &(lines.join("\n") + "\n"));
    }

    fn scan(&mut self) -> Vec<Live> {
        self.scanner.scan(at(NOW))
    }

    fn only(&mut self) -> Live {
        let found = self.scan();
        assert_eq!(found.len(), 1, "{found:?}");
        found.into_iter().next().unwrap()
    }
}

const PROMPT: &str = r#"{"type":"user","cwd":"/work/shop","gitBranch":"main","message":{"role":"user","content":"mend it"}}"#;
const THINK: &str = r#"{"type":"assistant","message":{"id":"m1","model":"claude-opus-5-5","stop_reason":null,"usage":{"input_tokens":10,"cache_creation_input_tokens":100,"cache_read_input_tokens":1000,"output_tokens":50},"content":[{"type":"thinking","thinking":"secret"}]}}"#;
const CALL: &str = r#"{"type":"assistant","message":{"id":"m1","model":"claude-opus-5-5","stop_reason":"tool_use","usage":{"input_tokens":10,"cache_creation_input_tokens":100,"cache_read_input_tokens":1000,"output_tokens":50},"content":[{"type":"tool_use","name":"Bash","input":{"command":"make"}}]}}"#;
const RESULT: &str = r#"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"ok"}]}}"#;
const END: &str = r#"{"type":"assistant","message":{"id":"m2","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":5,"cache_creation_input_tokens":20,"cache_read_input_tokens":1110,"output_tokens":30},"content":[{"type":"text","text":"done"}]}}"#;
const SIDE: &str = r#"{"type":"assistant","isSidechain":true,"message":{"id":"x9","model":"claude-haiku-5-5","usage":{"input_tokens":999999,"output_tokens":999999},"content":[{"type":"tool_use","name":"Grep"}]}}"#;

#[test]
fn a_claude_session_adds_up_its_messages_once_each() {
    let mut desk = Desk::new();
    let title = r#"{"type":"ai-title","aiTitle":"Mend the shop"}"#;
    let made_up =
        r#"{"type":"assistant","message":{"model":"<synthetic>","stop_reason":"end_turn"}}"#;
    let lines = [
        PROMPT,
        THINK,
        CALL,
        SIDE,
        RESULT,
        END,
        made_up,
        title,
        "{not json",
    ];
    desk.add_lines("claude/-work-shop/s1.jsonl", &lines);
    let want = Live {
        agent: Agent::Claude,
        id: "s1".into(),
        path: desk.folder.at("claude/-work-shop/s1.jsonl"),
        folder: "/work/shop".into(),
        branch: "main".into(),
        model: "claude-opus-5-5".into(),
        title: "Mend the shop".into(),
        state: State::Idle,
        written: at(NOW),
        input: 135,
        cached: 2110,
        output: 80,
        context: 1135,
        window: 0,
        is_partial: false,
    };
    assert_eq!(desk.only(), want);
}

#[test]
fn a_claude_session_changes_state_with_its_turn() {
    let mut desk = Desk::new();
    let stop = r#"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#;
    let steps = [
        (r#"{"type":"mode"}"#, State::New),
        (PROMPT, State::Working),
        (CALL, State::Tool("Bash".into())),
        (RESULT, State::Working),
        (stop, State::Idle),
        (THINK, State::Working),
        (
            r#"{"type":"system","subtype":"turn_duration","durationMs":5}"#,
            State::Idle,
        ),
    ];
    for (line, state) in steps {
        desk.add_lines("claude/p/s2.jsonl", &[line]);
        assert_eq!(desk.only().state, state, "{line}");
    }
}

const META: &str = r#"{"timestamp":"t","type":"session_meta","payload":{"id":"cx-1","cwd":"/work/till","git":{"branch":"feat/x"},"base_instructions":"long"}}"#;
const TURN: &str =
    r#"{"type":"turn_context","payload":{"model":"gpt-5.5-codex","cwd":"/work/till"}}"#;
const START: &str = r#"{"type":"event_msg","payload":{"type":"task_started"}}"#;
const RUN: &str = r#"{"type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{}"}}"#;
const COUNT: &str = r#"{"type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":5000,"cached_input_tokens":4000,"output_tokens":300,"total_tokens":5300},"last_token_usage":{"input_tokens":900,"total_tokens":1000},"model_context_window":10000}}}"#;
const OUTPUT: &str =
    r#"{"type":"response_item","payload":{"type":"function_call_output","output":"secret"}}"#;
const COMPLETE: &str = r#"{"type":"event_msg","payload":{"type":"task_complete"}}"#;

#[test]
fn a_codex_session_is_followed_as_it_grows() {
    let mut desk = Desk::new();
    let name = format!("{DAY}/rollout-cx-1.jsonl");
    desk.add_lines(&name, &[META, TURN, START, RUN, COUNT]);
    let mut want = Live {
        agent: Agent::Codex,
        id: "cx-1".into(),
        path: desk.folder.at(&name),
        folder: "/work/till".into(),
        branch: "feat/x".into(),
        model: "gpt-5.5-codex".into(),
        title: String::new(),
        state: State::Tool("exec_command".into()),
        written: at(NOW),
        input: 1000,
        cached: 4000,
        output: 300,
        context: 1000,
        window: 10_000,
        is_partial: false,
    };
    assert_eq!(desk.only(), want);
    let no_count = r#"{"type":"event_msg","payload":{"type":"token_count","info":null}}"#;
    for (line, state) in [
        (OUTPUT, State::Working),
        (no_count, State::Working),
        (COMPLETE, State::Idle),
    ] {
        desk.add_lines(&name, &[line]);
        want.state = state;
        assert_eq!(desk.only(), want, "{line}");
    }
}

#[test]
fn half_a_line_waits_for_its_other_half() {
    let mut desk = Desk::new();
    let (first, second) = CALL.split_at(CALL.len() / 2);
    desk.add("claude/p/s3.jsonl", &format!("{PROMPT}\n{first}"));
    assert_eq!(desk.only().state, State::Working);
    desk.add("claude/p/s3.jsonl", &format!("{second}\n"));
    let whole = desk.only();
    assert_eq!(
        (whole.state, whole.output),
        (State::Tool("Bash".into()), 50)
    );
}

#[test]
fn a_transcript_written_anew_is_read_from_its_start() {
    let mut desk = Desk::new();
    desk.add_lines("claude/p/s4.jsonl", &[PROMPT, CALL, RESULT, END]);
    assert_eq!(desk.only().output, 80);
    std::fs::remove_file(desk.folder.at("claude/p/s4.jsonl")).unwrap();
    desk.add_lines("claude/p/s4.jsonl", &[CALL]);
    let anew = desk.only();
    assert_eq!((anew.state, anew.output), (State::Tool("Bash".into()), 50));
}

#[test]
fn of_a_long_transcript_only_the_end_is_read() {
    let mut desk = Desk::new();
    desk.scanner.tail = u64::try_from(END.len()).unwrap() + 10;
    desk.add_lines("claude/p/big.jsonl", &[PROMPT, CALL, RESULT, END]);
    let name = format!("{DAY}/rollout-big.jsonl");
    desk.add_lines(&name, &[META, TURN, START, OUTPUT, RUN, COMPLETE]);
    let found = desk.scan();
    let of = |agent| found.iter().find(|live| live.agent == agent).unwrap();
    let claude = of(Agent::Claude);
    assert_eq!(
        (claude.is_partial, claude.output, &claude.state),
        (true, 30, &State::Idle)
    );
    // The first line is read all the same: it names the session.
    let codex = of(Agent::Codex);
    assert_eq!(
        (codex.id.as_str(), codex.branch.as_str()),
        ("cx-1", "feat/x")
    );
    assert_eq!((codex.is_partial, &codex.state), (false, &State::Idle));
}

#[test]
fn a_session_untouched_for_a_day_is_not_in_use() {
    let mut desk = Desk::new();
    desk.add_lines("claude/p/s5.jsonl", &[PROMPT]);
    desk.add_lines("claude/p/s5/subagents/agent-1.jsonl", &[PROMPT]);
    desk.add_lines("codex/2026/11/07/rollout-old.jsonl", &[META]);
    desk.only();
    assert_eq!(desk.scanner.scan(at(NOW + 3 * 86_400)), []);
    assert!(desk.scanner.files.is_empty(), "it is let go");
}

#[test]
fn new_transcripts_are_looked_for_every_ten_seconds() {
    let mut desk = Desk::new();
    desk.add_lines("claude/p/a.jsonl", &[PROMPT]);
    desk.only();
    desk.add_lines("claude/p/b.jsonl", &[PROMPT]);
    desk.add_lines("claude/p/a.jsonl", &[CALL]);
    // One that is known is followed meanwhile.
    assert_eq!(desk.only().state, State::Tool("Bash".into()));
    let found = desk.scanner.scan(at(NOW + 10));
    assert_eq!(
        found
            .iter()
            .map(|live| live.id.as_str())
            .collect::<Vec<_>>(),
        ["a", "b"]
    );
}

#[test]
fn a_scan_gives_the_forty_latest() {
    let mut desk = Desk::new();
    for i in 0..45 {
        let path = desk.folder.write(&format!("claude/p/s{i}.jsonl"), "{}\n");
        set_written(&path, NOW - i);
    }
    let found = desk.scan();
    assert_eq!(
        (found.len(), found[0].id.as_str(), found[39].id.as_str()),
        (40, "s0", "s39")
    );
    assert_eq!(desk.scanner.files.len(), 40, "the others are not opened");
}

#[test]
fn a_transcript_that_goes_before_it_is_read_says_nothing() {
    let gone = Transcript {
        agent: Agent::Claude,
        path: "/nonexistent/s".into(),
        size: 9,
        written: at(1),
    };
    let mut file = Followed::new(&gone);
    file.read_new(&gone, &mut Lines::new(), TAIL);
    assert_eq!((file.offset, file.session.state), (0, State::New));
}
