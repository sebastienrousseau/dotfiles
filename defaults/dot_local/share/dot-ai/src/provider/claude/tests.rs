// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;

fn session() -> Claude {
    let mut c = Claude::new(Setup::default());
    let _ = c.greet();
    c
}

fn events(c: &mut Claude, line: &str) -> Vec<Event> {
    c.read(line).events
}

const ASK: &str = r#"{"type":"control_request","request_id":"q1","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"rm -r build\nls"},"permission_suggestions":[{"type":"addRules","destination":"localSettings","behavior":"allow"}]}}"#;

#[test]
fn claude_is_started_with_the_access_model_and_session_asked_for() {
    let words = |access| {
        let setup = Setup {
            access,
            model: "opus".into(),
            session: "s1".into(),
            ..Setup::default()
        };
        Claude::new(setup).command().join(" ")
    };
    assert!(
        words(Access::Supervised).ends_with("--permission-mode manual --model opus --resume s1")
    );
    assert!(words(Access::Edits).contains("--permission-mode manual"));
    assert!(words(Access::Auto).contains("--permission-mode auto"));
    assert!(words(Access::Full).contains("--permission-mode bypassPermissions"));
    assert!(
        Claude::new(Setup::default())
            .command()
            .join(" ")
            .ends_with("manual")
    );
}

#[test]
fn claude_text_sent_in_pieces_is_shown_once() {
    let mut c = session();
    let piece = |t: &str| {
        format!(
            r#"{{"type":"stream_event","event":{{"type":"content_block_delta","delta":{{"type":"text_delta","text":"{t}"}}}}}}"#
        )
    };
    assert_eq!(events(&mut c, &piece("Good")), [Event::Text("Good".into())]);
    assert_eq!(events(&mut c, &piece(" day")), [Event::Text(" day".into())]);
    let whole = r#"{"type":"assistant","message":{"content":[{"type":"text","text":"Good day"}]}}"#;
    assert_eq!(events(&mut c, whole), []);
    assert_eq!(
        events(&mut c, whole),
        [Event::Text("Good day".into())],
        "the next came whole"
    );
}

#[test]
fn claude_tool_calls_are_followed_to_their_end() {
    let mut c = session();
    let call = r#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Read","input":{"file_path":"/a/b.rs"}}]}}"#;
    let [Event::Tool(t)] = &events(&mut c, call)[..] else {
        panic!()
    };
    assert_eq!(
        (t.kind, t.title.as_str(), t.progress),
        (Kind::Read, "/a/b.rs", Progress::Running)
    );
    let end = r#"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":[{"type":"text","text":"x"}],"is_error":true}]}}"#;
    let [Event::Tool(t)] = &events(&mut c, end)[..] else {
        panic!()
    };
    assert_eq!(
        (t.id.as_str(), t.output.as_str(), t.progress),
        ("t1", "x", Progress::Failed)
    );
}

#[test]
fn claude_helpers_do_not_talk_in_the_thread() {
    let line = r#"{"type":"assistant","parent_tool_use_id":"t9","message":{"content":[{"type":"text","text":"mine"}]}}"#;
    assert_eq!(events(&mut session(), line), []);
}

#[test]
fn claude_waits_for_the_answer_and_gets_its_input_back() {
    let mut c = session();
    let [Event::Ask(q)] = &events(&mut c, ASK)[..] else {
        panic!()
    };
    assert_eq!(
        (q.kind, q.title.as_str(), q.lasting),
        (Kind::Run, "rm -r build…", true)
    );
    assert_eq!(
        q.detail, "command:\nrm -r build\nls",
        "all of it is there to read"
    );
    let line = c.answer("q1", Answer::Once).lines.remove(0);
    let v = Value::parse(&line).unwrap();
    assert_eq!(v.at("response.response.behavior").as_str(), "allow");
    assert_eq!(
        v.at("response.response.updatedInput.command").as_str(),
        "rm -r build\nls"
    );
    assert_eq!(
        c.answer("q1", Answer::Once),
        Reply::default(),
        "one answer for each"
    );
}

#[test]
fn an_allowance_for_the_session_writes_no_settings() {
    let mut c = session();
    let _ = c.read(ASK);
    let v = Value::parse(&c.answer("q1", Answer::Session).lines[0]).unwrap();
    let rule = v.at("response.response.updatedPermissions.0");
    assert_eq!(
        (rule.get("destination").as_str(), rule.get("type").as_str()),
        ("session", "addRules")
    );
}

#[test]
fn a_declined_claude_call_is_denied() {
    let mut c = session();
    let _ = c.read(ASK);
    let v = Value::parse(&c.answer("q1", Answer::Decline).lines[0]).unwrap();
    assert_eq!(v.at("response.response.behavior").as_str(), "deny");
}

#[test]
fn a_question_claude_takes_back_cannot_be_answered() {
    let mut c = session();
    let _ = c.read(ASK);
    let back = r#"{"type":"control_cancel_request","request_id":"q1"}"#;
    assert_eq!(events(&mut c, back), [Event::Withdrawn("q1".into())]);
    assert_eq!(c.answer("q1", Answer::Once), Reply::default());
}

#[test]
fn a_control_request_dot_does_not_know_is_refused() {
    let line =
        r#"{"type":"control_request","request_id":"h","request":{"subtype":"hook_callback"}}"#;
    let reply = session().read(line);
    assert!(reply.events.is_empty() && reply.lines[0].contains(r#""subtype":"error""#));
}

#[test]
fn a_claude_turn_ends_as_its_result_says() {
    let mut c = session();
    let done = |o| vec![Event::Done(o)];
    let ok = r#"{"type":"result","subtype":"success","is_error":false,"result":"x"}"#;
    assert_eq!(events(&mut c, ok), done(Outcome::Finished));
    let bad = r#"{"type":"result","subtype":"success","is_error":true,"result":"Not signed in"}"#;
    assert_eq!(
        events(&mut c, bad),
        done(Outcome::Failed("Not signed in".into()))
    );
    let bare = r#"{"type":"result","subtype":"error_max_turns"}"#;
    assert_eq!(
        events(&mut c, bare),
        done(Outcome::Failed("error max turns".into()))
    );
    assert!(c.stop().lines[0].contains("interrupt"));
    let cut = r#"{"type":"result","subtype":"error_during_execution"}"#;
    assert_eq!(events(&mut c, cut), done(Outcome::Stopped));
}

#[test]
fn claude_names_its_session_and_models() {
    let mut c = session();
    let init = r#"{"type":"system","subtype":"init","session_id":"s","model":"m"}"#;
    assert_eq!(
        events(&mut c, init),
        [Event::Session("s".into()), Event::Model("m".into())]
    );
    let list = r#"{"type":"control_response","response":{"subtype":"success","response":{"models":[{"value":"v","displayName":"V 5"}]}}}"#;
    let model = Model {
        id: "v".into(),
        name: "V 5".into(),
    };
    assert_eq!(events(&mut c, list), [Event::Models(vec![model])]);
}

#[test]
fn a_line_that_is_not_of_the_claude_protocol_means_nothing() {
    for line in [
        "",
        "warning: x",
        "[]",
        "{}",
        r#"{"type":"new"}"#,
        r#"{"type":"assistant"}"#,
    ] {
        assert_eq!(session().read(line), Reply::default(), "{line}");
    }
}

#[test]
fn a_message_to_claude_is_one_line_whatever_is_in_it() {
    let reply = session().prompt("a\nb\"c");
    assert_eq!(
        (reply.lines.len(), reply.lines[0].contains('\n')),
        (1, false)
    );
    assert_eq!(
        Value::parse(&reply.lines[0])
            .unwrap()
            .at("message.content")
            .as_str(),
        "a\nb\"c"
    );
    assert!(session().steers());
}

#[test]
fn a_claude_call_is_named_by_the_input_that_says_most() {
    for (name, input, kind, title) in [
        (
            "WebFetch",
            r#"{"url":"https://a.example"}"#,
            Kind::Fetch,
            "WebFetch: https://a.example",
        ),
        ("Edit", r#"{"file_path":"/a"}"#, Kind::Edit, "/a"),
        ("Task", r#"{"other":1}"#, Kind::Other, "Task"),
    ] {
        let call = format!(
            r#"{{"type":"assistant","message":{{"content":[{{"type":"tool_use","id":"t","name":"{name}","input":{input}}}]}}}}"#
        );
        let [Event::Tool(t)] = &events(&mut session(), &call)[..] else {
            panic!()
        };
        assert_eq!((t.kind, t.title.as_str()), (kind, title));
    }
}

#[test]
fn a_claude_question_with_an_id_used_before_takes_its_place() {
    let mut c = session();
    let _ = c.read(ASK);
    let _ = c.read(&ASK.replace("rm -r build", "rm -r other"));
    let line = c.answer("q1", Answer::Once).lines.remove(0);
    assert!(
        line.contains("rm -r other"),
        "it is the last one asked: {line}"
    );
    assert_eq!(c.answer("q1", Answer::Once), Reply::default());
}

#[test]
fn claude_thoughts_are_told_and_a_helper_s_words_are_not() {
    let delta = r#"{"type":"thinking_delta","thinking":"hm"}"#;
    let own = format!(r#"{{"type":"stream_event","event":{{"delta":{delta}}}}}"#);
    assert_eq!(events(&mut session(), &own), [Event::Thought("hm".into())]);
    let other = r#"{"type":"stream_event","event":{"delta":{"type":"new_delta","text":"x"}}}"#;
    assert_eq!(events(&mut session(), other), []);
    let helpers = own.replacen('{', r#"{"parent_tool_use_id":"t","#, 1);
    assert_eq!(events(&mut session(), &helpers), []);
    let results = r#"{"type":"user","parent_tool_use_id":"t","message":{"content":[{"type":"tool_result","tool_use_id":"u","content":"x"}]}}"#;
    assert_eq!(events(&mut session(), results), []);
    let system = r#"{"type":"system","subtype":"status","session_id":"s","model":"m"}"#;
    assert_eq!(events(&mut session(), system), []);
}

#[test]
fn each_claude_tool_is_of_a_kind() {
    for (kind_of, tools) in [
        (Kind::Read, "Read Glob Grep LS"),
        (Kind::Edit, "Edit MultiEdit Write NotebookEdit"),
        (Kind::Run, "Bash BashOutput KillShell"),
        (Kind::Fetch, "WebFetch WebSearch"),
        (Kind::Other, "Task mcp__a__Read"),
    ] {
        for tool in tools.split(' ') {
            assert_eq!(kind(tool), kind_of, "{tool}");
        }
    }
}

#[test]
fn each_request_to_claude_has_a_name_of_its_own() {
    let mut c = Claude::new(Setup::default());
    let first = c.greet().lines.concat();
    assert!(first.contains("dot-1") && first.contains("initialize"));
    assert!(c.stop().lines[0].contains("dot-2"));
}

#[test]
fn an_empty_list_of_models_is_no_news() {
    let list = r#"{"type":"control_response","response":{"response":{"models":[]}}}"#;
    assert_eq!(events(&mut session(), list), []);
}

#[test]
fn a_last_word_without_the_kind_of_cache_is_not_counted_twice() {
    // As Claude Code 2.1.358 sent it: only the first word on a message says
    // how long its cache is kept. Its own sum was 0.1303764 dollars.
    let mut wire = Claude::new(Setup::default());
    let start = r#"{"type":"stream_event","event":{"type":"message_start","message":{"id":"m1",
        "model":"claude-opus-5-6","usage":{"input_tokens":2,"cache_creation_input_tokens":15991,
        "cache_read_input_tokens":11902,"cache_creation":{"ephemeral_5m_input_tokens":0,
        "ephemeral_1h_input_tokens":15991},"output_tokens":3}}}}"#;
    let end = r#"{"type":"stream_event","event":{"type":"message_delta","usage":{"input_tokens":2,
        "cache_creation_input_tokens":15991,"cache_read_input_tokens":11902,"output_tokens":3}}}"#;
    let mut spent = 0;
    for line in [start, end] {
        for event in wire.read(&line.replace('\n', "")).events {
            if let Event::Spent(Some(more)) = event {
                spent += more;
            }
        }
    }
    // Rounded up.
    assert_eq!(spent, 130_377);
}

/// What Claude is told at once when it asks for a tool, and what the person is.
fn asked_with(access: Access, tool: &str, input: &str) -> (usize, usize) {
    let folder = crate::test_folder::Folder::new();
    let mut c = Claude::new(Setup {
        access,
        folder: folder.path.to_str().unwrap().to_owned(),
        ..Setup::default()
    });
    let line = format!(
        r#"{{"type":"control_request","request_id":"q","request":{{"subtype":"can_use_tool","tool_name":"{tool}","input":{input}}}}}"#
    );
    let reply = c.read(&line);
    let allowed = reply.lines.iter().filter(|l| l.contains(r#""allow""#));
    (allowed.count(), reply.events.len())
}

#[test]
fn claude_edits_the_project_unasked_and_asks_before_the_rest() {
    let file = r#"{"file_path":"a.txt","content":"x"}"#;
    let (unasked, asked) = ((1, 0), (0, 1));
    assert_eq!(asked_with(Access::Edits, "Write", file), unasked);
    for access in [Access::Supervised, Access::Auto, Access::Full] {
        assert_eq!(asked_with(access, "Write", file), asked, "{access:?}");
    }
    for (tool, input) in [
        ("Write", r#"{"file_path":"/etc/a","content":"x"}"#),
        (
            "Write",
            r#"{"file_path":".git/hooks/pre-commit","content":"x"}"#,
        ),
        (
            "Write",
            r#"{"file_path":"./src/../.claude/settings.json","content":"x"}"#,
        ),
        ("Edit", r#"{"file_path":".envrc"}"#),
        ("Write", r#"{"content":"x"}"#),
        ("Bash", r#"{"command":"date > a.txt"}"#),
        ("WebFetch", r#"{"url":"https://a.example"}"#),
    ] {
        assert_eq!(asked_with(Access::Edits, tool, input), asked, "{input}");
    }
}
