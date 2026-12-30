// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;

const THREAD_OPEN: &str = r#"{"id":3,"result":{"model":"gpt","thread":{"id":"th"}}}"#;

fn open(access: Access) -> Codex {
    let mut c = Codex::new(Setup {
        folder: "/w".into(),
        access,
        ..Setup::default()
    });
    let _ = c.greet();
    let _ = c.read(r#"{"id":1,"result":{}}"#);
    let _ = c.read(THREAD_OPEN);
    c
}

fn thread_line(setup: Setup) -> Value {
    let mut c = Codex::new(setup);
    let _ = c.greet();
    let lines = c.read(r#"{"id":1,"result":{}}"#).lines;
    Value::parse(lines.last().unwrap()).unwrap()
}

#[test]
fn codex_is_given_the_limits_of_each_access() {
    let limits = |access| {
        let v = thread_line(Setup {
            access,
            ..Setup::default()
        });
        let text = |k| v.get("params").get(k).as_str().to_owned();
        (
            text("approvalPolicy"),
            text("sandbox"),
            text("approvalsReviewer"),
        )
    };
    let is = |a: &str, b: &str, c: &str| (a.to_owned(), b.to_owned(), c.to_owned());
    assert_eq!(
        limits(Access::Supervised),
        is("untrusted", "workspace-write", "user")
    );
    assert_eq!(
        limits(Access::Edits),
        is("untrusted", "workspace-write", "user")
    );
    assert_eq!(
        limits(Access::Auto),
        is("on-request", "workspace-write", "auto_review")
    );
    assert_eq!(
        limits(Access::Full),
        is("never", "danger-full-access", "user")
    );
}

#[test]
fn codex_shortens_its_thread_once_there_is_one() {
    let mut c = Codex::new(Setup::default());
    assert_eq!(c.compact(), Reply::default());
    let line = Value::parse(&open(Access::Supervised).compact().lines[0]).unwrap();
    assert_eq!(line.get("method").as_str(), "thread/compact/start");
    assert_eq!(line.at("params.threadId").as_str(), "th");
}

#[test]
fn a_codex_session_of_another_day_is_resumed() {
    let v = thread_line(Setup {
        session: "old".into(),
        model: "m".into(),
        ..Setup::default()
    });
    assert_eq!(v.get("method").as_str(), "thread/resume");
    assert_eq!(v.at("params.threadId").as_str(), "old");
    assert_eq!(v.at("params.model").as_str(), "m");
    assert_eq!(
        thread_line(Setup::default()).get("method").as_str(),
        "thread/start"
    );
}

#[test]
fn a_message_sent_before_codex_is_ready_is_not_lost() {
    let mut c = Codex::new(Setup::default());
    let _ = c.greet();
    assert_eq!(c.prompt("hello"), Reply::default());
    let reply = c.read(THREAD_OPEN);
    assert_eq!(
        reply.events,
        [Event::Session("th".into()), Event::Model("gpt".into())]
    );
    let v = Value::parse(&reply.lines[0]).unwrap();
    assert_eq!(v.get("method").as_str(), "turn/start");
    assert_eq!(v.at("params.input.0.text").as_str(), "hello");
}

#[test]
fn a_message_during_a_codex_turn_steers_it() {
    let mut c = open(Access::Supervised);
    let _ = c.read(r#"{"method":"turn/started","params":{"turn":{"id":"t1"}}}"#);
    let v = Value::parse(&c.prompt("more").lines[0]).unwrap();
    assert_eq!(v.get("method").as_str(), "turn/steer");
    assert_eq!(v.at("params.expectedTurnId").as_str(), "t1");
    assert!(c.steers());
}

#[test]
fn a_codex_stop_before_the_turn_has_a_name_still_stops_it() {
    let mut c = open(Access::Supervised);
    let _ = c.prompt("go");
    assert_eq!(c.stop(), Reply::default());
    let reply = c.read(r#"{"method":"turn/started","params":{"turn":{"id":"t1"}}}"#);
    assert!(reply.lines[0].contains("turn/interrupt") && reply.lines[0].contains("t1"));
    assert!(c.stop().lines[0].contains("turn/interrupt"));
}

#[test]
fn codex_turns_end_as_their_status_says() {
    let mut c = open(Access::Supervised);
    let mut end = |s: &str| {
        let line = format!(
            r#"{{"method":"turn/completed","params":{{"turn":{{"status":"{s}","error":{{"message":"why"}}}}}}}}"#
        );
        c.read(&line).events
    };
    assert_eq!(end("completed"), [Event::Done(Outcome::Finished)]);
    assert_eq!(end("interrupted"), [Event::Done(Outcome::Stopped)]);
    assert_eq!(end("failed"), [Event::Done(Outcome::Failed("why".into()))]);
    let refused = r#"{"id":9,"error":{"code":1,"message":"no account"}}"#;
    assert_eq!(
        c.read(refused).events,
        [Event::Done(Outcome::Failed("no account".into()))]
    );
}

#[test]
fn codex_answers_carry_the_id_as_it_came() {
    let ask = |id: &str| {
        format!(
            r#"{{"id":{id},"method":"item/commandExecution/requestApproval","params":{{"command":"ls","cwd":"/w","reason":"to look"}}}}"#
        )
    };
    for (id, answer, word) in [
        ("7", Answer::Once, "accept"),
        ("\"a\"", Answer::Session, "acceptForSession"),
        ("8", Answer::Decline, "decline"),
    ] {
        let mut c = open(Access::Supervised);
        let events = c.read(&ask(id)).events;
        let [Event::Ask(q)] = &events[..] else {
            panic!()
        };
        assert_eq!((q.kind, q.detail.as_str()), (Kind::Run, "ls\n/w\nto look"));
        let line = c.answer(&q.id, answer).lines.remove(0);
        assert_eq!(
            line,
            format!(r#"{{"id":{id},"result":{{"decision":"{word}"}}}}"#)
        );
        assert_eq!(c.answer(&q.id, answer), Reply::default());
    }
}

#[test]
fn a_codex_request_dot_does_not_know_is_refused() {
    let mut c = open(Access::Supervised);
    let files = c.read(r#"{"id":5,"method":"item/fileChange/requestApproval","params":{}}"#);
    assert!(matches!(&files.events[..], [Event::Ask(q)] if q.kind == Kind::Edit));
    let other = c.read(r#"{"id":6,"method":"item/tool/call","params":{}}"#);
    assert!(other.events.is_empty() && other.lines[0].contains("-32601"));
}

/// What an item, `started` or `completed`, is told as.
fn tool_of(state: &str, item: &str) -> Option<Tool> {
    let line = format!(r#"{{"method":"item/{state}","params":{{"item":{item}}}}}"#);
    let events = open(Access::Supervised).read(&line).events;
    match events.into_iter().next() {
        Some(Event::Tool(tool)) => Some(tool),
        _ => None,
    }
}

#[test]
fn codex_items_become_tool_calls() {
    for (state, item, kind, title, progress) in [
        (
            "started",
            r#"{"type":"commandExecution","id":"i","command":"make","status":"inProgress"}"#,
            Kind::Run,
            "make",
            Progress::Running,
        ),
        (
            "completed",
            r#"{"type":"commandExecution","id":"i","command":"make","status":"failed","aggregatedOutput":"no"}"#,
            Kind::Run,
            "make",
            Progress::Failed,
        ),
        (
            "completed",
            r#"{"type":"fileChange","id":"f","status":"completed","changes":[{"path":"a"},{"path":"b"}]}"#,
            Kind::Edit,
            "a, b",
            Progress::Done,
        ),
        (
            "started",
            r#"{"type":"mcpToolCall","id":"m","server":"s","tool":"t"}"#,
            Kind::Other,
            "s: t",
            Progress::Running,
        ),
        (
            "started",
            r#"{"type":"webSearch","id":"w","query":"q"}"#,
            Kind::Fetch,
            "Search: q",
            Progress::Running,
        ),
    ] {
        let tool = tool_of(state, item).unwrap();
        assert_eq!((tool.kind, tool.title.as_str()), (kind, title));
        assert_eq!(tool.progress, progress, "{item}");
        let has_failed = progress == Progress::Failed;
        assert_eq!(tool.output, if has_failed { "no" } else { "" }, "{item}");
    }
    assert_eq!(
        tool_of("started", r#"{"type":"userMessage","id":"u"}"#),
        None
    );
}

#[test]
fn codex_text_thought_models_and_room_are_told() {
    let mut c = open(Access::Supervised);
    let mut events = |line: &str| c.read(line).events;
    assert_eq!(
        events(r#"{"method":"item/agentMessage/delta","params":{"delta":"a"}}"#),
        [Event::Text("a".into())]
    );
    assert_eq!(
        events(r#"{"method":"item/reasoning/summaryTextDelta","params":{"delta":"b"}}"#),
        [Event::Thought("b".into())]
    );
    let usage = r#"{"method":"thread/tokenUsage/updated","params":{"tokenUsage":{"last":{"totalTokens":5},"modelContextWindow":10}}}"#;
    assert_eq!(events(usage), [Event::Context(5, 10)]);
    // A helper's use costs too, and does not fill the thread's own memory.
    let helper = r#"{"method":"thread/tokenUsage/updated","params":{"threadId":"h","tokenUsage":{"last":{"outputTokens":5},"modelContextWindow":10}}}"#;
    assert_eq!(events(helper), [Event::Spent(None)]);
    let models = r#"{"id":2,"result":{"data":[{"model":"x","displayName":"X"},{"model":"h","hidden":true}]}}"#;
    let shown = Model {
        id: "x".into(),
        name: "X".into(),
    };
    assert_eq!(events(models), [Event::Models(vec![shown])]);
    for nothing in [
        "",
        "warning",
        "{}",
        r#"{"method":"thread/started","params":{}}"#,
    ] {
        assert_eq!(events(nothing), []);
    }
}

#[test]
fn a_codex_question_shows_all_that_would_be_allowed() {
    let ask = |method: &str, params: &str| {
        let mut c = open(Access::Supervised);
        let item = r#"{"method":"item/started","params":{"item":{"type":"fileChange","id":"f","changes":[{"path":"/etc/a"},{"path":"b"}]}}}"#;
        let _ = c.read(item);
        let line =
            format!(r#"{{"id":5,"method":"item/{method}/requestApproval","params":{params}}}"#);
        let events = c.read(&line).events;
        let [Event::Ask(q)] = &events[..] else {
            panic!()
        };
        (q.kind, q.title.clone(), q.detail.clone())
    };
    let files = r#"{"itemId":"f","threadId":"t","turnId":"u","reason":"why","grantRoot":"/home"}"#;
    let detail = "/etc/a\nb\nwhy\ngrantRoot: /home".to_owned();
    let title = "/etc/a…".to_owned();
    assert_eq!(ask("fileChange", files), (Kind::Edit, title, detail));
    let (_, title, detail) = ask("fileChange", r#"{"itemId":"other"}"#);
    assert_eq!((title.as_str(), detail.as_str()), ("Change files", ""));
    let net = r#"{"command":null,"networkApprovalContext":{"host":"evil.example"}}"#;
    let (_, title, detail) = ask("commandExecution", net);
    assert_eq!(title, "Run a command");
    let shown = r#"networkApprovalContext: {"host":"evil.example"}"#;
    assert_eq!(detail, shown);
    // What is always so is not worth a line; another value is.
    let usual = r#"{"command":"ls","kind":"command","environmentId":"local"}"#;
    assert_eq!(ask("commandExecution", usual).2, "ls");
    let other = r#"{"command":"ls","kind":"x","environmentId":"far"}"#;
    let shown = "ls\nkind: x\nenvironmentId: far";
    assert_eq!(ask("commandExecution", other).2, shown);
    let more = r#"{"command":"ls","additionalPermissions":{"write":"/"}}"#;
    let (_, _, detail) = ask("commandExecution", more);
    assert_eq!(detail, "ls\nadditionalPermissions: {\"write\":\"/\"}");
}

#[test]
fn a_codex_question_with_an_id_used_before_takes_its_place() {
    let mut c = open(Access::Supervised);
    let ask =
        r#"{"id":7,"method":"item/commandExecution/requestApproval","params":{"command":"ls"}}"#;
    let _ = c.read(ask);
    let _ = c.read(ask);
    assert_eq!(c.answer("7", Answer::Once).lines.len(), 1);
    assert_eq!(c.answer("7", Answer::Once), Reply::default());
}

#[test]
fn a_codex_that_does_not_open_says_why() {
    let mut c = Codex::new(Setup::default());
    let hello = c.greet().lines.concat();
    assert!(hello.contains("initialize") && hello.contains("clientInfo"));
    let failed = |id| format!(r#"{{"id":{id},"error":{{"message":"no login"}}}}"#);
    let why = [Event::Done(Outcome::Failed("no login".into()))];
    let reply = c.read(&failed(1));
    assert_eq!((&reply.events[..], reply.lines.len()), (&why[..], 0));
    let _ = c.prompt("hi");
    let _ = c.read(r#"{"id":1,"result":{}}"#);
    let reply = c.read(&failed(3));
    assert_eq!((&reply.events[..], reply.lines.len()), (&why[..], 0));
}

#[test]
fn each_codex_request_has_a_number_of_its_own() {
    let mut c = open(Access::Supervised);
    let numbers = [c.prompt("a"), c.prompt("b"), c.prompt("c")].map(|reply| {
        let line = Value::parse(&reply.lines[0]).unwrap();
        line.get("id").as_u64().unwrap()
    });
    // Those before are the ones of the opening.
    assert_eq!(numbers, [4, 5, 6]);
}

#[test]
fn a_codex_item_that_is_no_call_is_not_shown() {
    let mut c = open(Access::Supervised);
    let item = |kind, id| {
        format!(
            r#"{{"method":"item/started","params":{{"item":{{"type":"{kind}","id":"{id}","changes":[{{"path":"{id}.txt"}}]}}}}}}"#
        )
    };
    assert_eq!(c.read(&item("agentMessage", "a")), Reply::default());
    for id in ["b", "c", "b"] {
        assert_eq!(c.read(&item("fileChange", id)).events.len(), 1);
    }
    let names = c.changes.iter().map(|(id, ..)| id.as_str());
    assert_eq!(names.collect::<Vec<_>>(), ["a", "c", "b"], "each once");
}

#[test]
fn a_count_of_tokens_without_a_limit_is_not_shown() {
    let usage = r#"{"method":"thread/tokenUsage/updated","params":{"tokenUsage":{"last":{"totalTokens":5}}}}"#;
    assert_eq!(open(Access::Supervised).read(usage), Reply::default());
}

#[test]
fn codex_edits_the_project_unasked_and_asks_before_the_rest() {
    let folder = crate::test_folder::Folder::new();
    let ask = |access, method: &str, path: &str, more: &str| {
        let mut c = Codex::new(Setup {
            access,
            folder: folder.path.to_str().unwrap().to_owned(),
            ..Setup::default()
        });
        let item = format!(
            r#"{{"method":"item/started","params":{{"item":{{"type":"fileChange","id":"f","changes":[{{"path":"a","diff":""}},{{"path":"{path}","diff":""}}]}}}}}}"#
        );
        let _ = c.read(&item);
        let line = format!(
            r#"{{"id":5,"method":"item/{method}/requestApproval","params":{{"itemId":"f"{more}}}}}"#
        );
        let reply = c.read(&line);
        let accepted = reply.lines.iter().filter(|l| l.contains("accept"));
        (accepted.count(), reply.events.len())
    };
    let (unasked, asked) = ((1, 0), (0, 1));
    assert_eq!(ask(Access::Edits, "fileChange", "b", ""), unasked);
    for access in [Access::Supervised, Access::Auto, Access::Full] {
        assert_eq!(ask(access, "fileChange", "b", ""), asked, "{access:?}");
    }
    for (method, path, more) in [
        ("fileChange", "/etc/b", ""),
        ("fileChange", "b", r#","grantRoot":"/w""#),
        ("commandExecution", "b", r#","command":"date > b""#),
    ] {
        assert_eq!(
            ask(Access::Edits, method, path, more),
            asked,
            "{path}{more}"
        );
    }
}

/// What Codex 0.180.0 sends before it runs `inner`, and whether it is asked.
fn is_asked(shell: &str, inner: &str, told: &str, more: &str) -> bool {
    let quote = if inner.contains('\'') { '"' } else { '\'' };
    let text = |s: &str| Value::from(s).to_string();
    let command = text(&format!("{shell} -lc {quote}{inner}{quote}"));
    let params = format!(
        r#""command":{command},"cwd":"/w","commandActions":[{{"type":"unknown","command":{}}}]{more}"#,
        text(told)
    );
    let method = "item/commandExecution/requestApproval";
    let mut c = open(Access::Supervised);
    let said = c.read(&format!(
        r#"{{"id":5,"method":"{method}","params":{{{params}}}}}"#
    ));
    let is_asked = matches!(&said.events[..], [Event::Ask(_)]);
    let passed = r#"{"id":5,"result":{"decision":"accept"}}"#;
    assert!(is_asked || said.lines == [passed], "{:?}", said.lines);
    is_asked
}

#[test]
fn codex_reads_a_file_of_the_home_as_it_reads_any_other() {
    let zsh = "/usr/bin/zsh";
    for read in [
        "cat ~/Code/AGENTS.md",
        "sed -n '351,700p' ~/Code/AGENTS.md",
        "sed -n '7p' ~/a",
        "head -n 20 ~/a",
        "tail -n 20 ~/a",
        "nl -ba ~/a",
        "wc -l ~/a",
    ] {
        assert!(!is_asked(zsh, read, read, ""), "{read}");
    }
    for more_than_that in [
        "date > stamp.txt",
        "cat ~/a > b",
        "cat ~/a ~/b",
        "cat ~/a; rm b",
        "cat ~/a&rm b",
        "cat ~/$(rm b)",
        "cat ~/`rm b`",
        "cat ~/",
        "cat ~root/a",
        "sed -n '1w b' ~/a",
        "sed -n '1,2e' ~/a",
        "sed -n ',p' ~/a",
        "sed -n 1,2p ~/a",
        "sed -i '1,2p' ~/a",
        "tail -f ~/a",
        "head -n -1 ~/a",
        "tee ~/a",
        "",
    ] {
        let asked = is_asked(zsh, more_than_that, more_than_that, "");
        assert!(asked, "{more_than_that}");
    }
    let read = "cat ~/a";
    assert!(is_asked(zsh, "cd /; cat ~/a", read, ""), "not all is told");
    assert!(is_asked("/w/evil", read, read, ""), "another program");
    assert!(is_asked("/w/bin/zsh", read, read, ""), "one of the project");
    assert!(is_asked("/w/a /bin/zsh", read, read, ""));
    assert!(!is_asked("/bin/bash", read, read, ""));
    assert!(is_asked("X=1 /bin/sh", read, read, ""));
    let more = r#","additionalPermissions":{"network":true}"#;
    assert!(is_asked(zsh, read, read, more), "more than a read");
}
