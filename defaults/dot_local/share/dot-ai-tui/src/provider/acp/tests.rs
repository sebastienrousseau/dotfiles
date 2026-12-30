// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use crate::provider::Access;

const ABLE: &str = r#"{"id":1,"result":{"agentCapabilities":{"loadSession":true}}}"#;
const ASK: &str = r#"{"id":40,"method":"session/request_permission","params":{"toolCall":{"toolCallId":"c","title":"Write a.txt","kind":"edit","rawInput":{"path":"a.txt"}},"options":[{"optionId":"y","kind":"allow_once"},{"optionId":"Y","kind":"allow_always"},{"optionId":"n","kind":"reject_once"}]}}"#;

fn agent(setup: Setup) -> Acp {
    let mut a = Acp::new("kimi", &["acp"], setup);
    let _ = a.greet();
    a
}

fn open(access: Access) -> Acp {
    let mut a = agent(Setup {
        access,
        ..Setup::default()
    });
    let _ = a.read(ABLE);
    let _ = a.read(r#"{"id":2,"result":{"sessionId":"s"}}"#);
    a
}

fn update(kind: &str, rest: &str) -> String {
    format!(
        r#"{{"method":"session/update","params":{{"update":{{"sessionUpdate":"{kind}",{rest}}}}}}}"#
    )
}

#[test]
fn a_message_sent_before_the_session_opens_is_not_lost() {
    let mut a = agent(Setup::default());
    assert_eq!(a.prompt("hi"), Reply::default());
    assert!(a.read(ABLE).lines[0].contains("session/new"));
    let reply = a.read(r#"{"id":2,"result":{"sessionId":"s"}}"#);
    assert_eq!(reply.events, [Event::Session("s".into())]);
    assert!(reply.lines[0].contains("session/prompt") && reply.lines[0].contains("hi"));
}

#[test]
fn an_agent_says_which_commands_it_has() {
    let mut a = open(Access::Supervised);
    let list = r#""availableCommands":[{"name":"Compact","description":"Shorter"},{"name":""},{"name":"two words"}]"#;
    let reply = a.read(&update("available_commands_update", list));
    let own = crate::provider::Own {
        name: "compact".into(),
        says: "Shorter".into(),
    };
    assert_eq!(reply.events, [Event::Commands(vec![own])]);
    assert_eq!(
        a.compact(),
        Reply::default(),
        "the protocol has no word for it"
    );
}

#[test]
fn a_loaded_session_is_not_told_twice() {
    let mut a = agent(Setup {
        session: "old".into(),
        ..Setup::default()
    });
    assert!(a.read(ABLE).lines[0].contains("session/load"));
    let text = update(
        "agent_message_chunk",
        r#""content":{"type":"text","text":"x"}"#,
    );
    assert_eq!(a.read(&text), Reply::default());
    assert_eq!(
        a.read(r#"{"id":2,"result":{}}"#).events,
        [Event::Session("old".into())]
    );
    assert_eq!(a.read(&text).events, [Event::Text("x".into())]);
}

#[test]
fn an_agent_that_cannot_load_a_session_opens_a_new_one() {
    let mut a = agent(Setup {
        session: "old".into(),
        ..Setup::default()
    });
    assert!(a.read(r#"{"id":1,"result":{}}"#).lines[0].contains("session/new"));
}

#[test]
fn the_model_asked_for_is_chosen_in_both_ways_the_protocol_has() {
    let setup = || Setup {
        model: "b".into(),
        ..Setup::default()
    };
    let two = [
        Model {
            id: "a".into(),
            name: "A".into(),
        },
        Model {
            id: "b".into(),
            name: "B".into(),
        },
    ];
    let old = r#"{"id":2,"result":{"sessionId":"s","models":{"currentModelId":"a","availableModels":[{"modelId":"a","name":"A"},{"modelId":"b","name":"B"}]}}}"#;
    let new = r#"{"id":2,"result":{"sessionId":"s","configOptions":[{"id":"model","currentValue":"a","options":[{"value":"a","name":"A"},{"value":"b","name":"B"}]}]}}"#;
    for (line, method) in [
        (old, "session/set_model"),
        (new, "session/set_config_option"),
    ] {
        let mut a = agent(setup());
        let reply = a.read(line);
        assert!(reply.lines[0].contains(method));
        assert_eq!(
            reply.events[1..],
            [Event::Model("b".into()), Event::Models(two.to_vec())]
        );
        let refused = r#"{"id":3,"error":{"code":1,"message":"x"}}"#;
        assert_eq!(a.read(refused), Reply::default(), "the turn goes on");
        let own = agent(Setup::default()).read(line);
        assert_eq!(
            (own.events[1].clone(), own.lines.len()),
            (Event::Model("a".into()), 0)
        );
    }
}

#[test]
fn an_agent_not_signed_in_says_how_to_sign_in() {
    let mut a = agent(Setup::default());
    let line = r#"{"id":2,"error":{"code":-32000,"message":"Authentication required"}}"#;
    let why = "Authentication required. Sign in with: dot ai login kimi";
    assert_eq!(
        a.read(line).events,
        [Event::Done(Outcome::Failed(why.into()))]
    );
    let line =
        r#"{"id":2,"error":{"code":-32603,"message":"Internal error","data":"no provider"}}"#;
    assert_eq!(
        a.read(line).events,
        [Event::Done(Outcome::Failed("no provider".into()))]
    );
    let line = r#"{"id":2,"error":{"code":1,"message":"not found: GOOSE_PROVIDER"}}"#;
    let why = "Goose has no model yet. Choose one with: goose configure";
    assert_eq!(
        a.read(line).events,
        [Event::Done(Outcome::Failed(why.into()))]
    );
}

#[test]
fn acp_questions_are_asked_as_the_access_says() {
    let asked = |access, line: &str| {
        let reply = open(access).read(line);
        (reply.events.len(), reply.lines.len())
    };
    let run = ASK.replace("edit", "execute");
    let unknown = ASK.replace(r#""kind":"edit","#, "");
    assert_eq!(asked(Access::Supervised, ASK), (1, 0));
    assert_eq!(asked(Access::Edits, ASK), (0, 1));
    assert_eq!(asked(Access::Edits, &run), (1, 0));
    assert_eq!(asked(Access::Edits, &unknown), (1, 0), "no kind is no edit");
    assert_eq!(asked(Access::Full, &run), (0, 1));
}

#[test]
fn an_edit_outside_the_project_is_asked_even_when_edits_pass() {
    let mut agent = agent(Setup {
        access: Access::Edits,
        folder: "/w/app".into(),
        ..Setup::default()
    });
    let mut asked = |place: &str| {
        let line = ASK.replace(r#""rawInput":{"path":"a.txt"}"#, place);
        let reply = agent.read(&line);
        assert_eq!(reply.events.len() + reply.lines.len(), 1, "{line}");
        reply.lines.is_empty()
    };
    for inside in ["a.txt", "/w/app/a", "./src/../a", "/w/app/x/../y"] {
        let place = format!(r#""locations":[{{"path":"{inside}"}}]"#);
        assert!(!asked(&place), "{inside}");
    }
    for nothing in [
        r#""rawInput":{}"#,
        r#""rawInput":{"content":"a.txt","path":""}"#,
        r#""rawInput":{"path":7}"#,
        r#""locations":[]"#,
    ] {
        assert!(asked(nothing), "it names no file: {nothing}");
    }
    let content = r#""rawInput":{"path":"a","file_text":"/* c */","content":"/x"}"#;
    assert!(!asked(content), "what is written is no path");
    for outside in [
        "/w/apple",
        "/w/app/../x",
        "../x",
        "/",
        ".git/config",
        "/w/app/x/.git/hooks/a",
        "~/x",
        "file:///etc/x",
    ] {
        for place in [
            format!(r#""locations":[{{"path":"a"}},{{"path":"{outside}"}}]"#),
            format!(r#""content":[{{"type":"diff","path":"{outside}"}}]"#),
            format!(r#""rawInput":{{"path":"{outside}"}}"#),
            format!(r#""rawInput":{{"filePath":"{outside}","content":"a"}}"#),
            format!(r#""rawInput":{{"path":"a","target_file":"{outside}"}}"#),
            format!(r#""rawInput":{{"edits":[{{"abs_path":["{outside}"]}}]}}"#),
        ] {
            assert!(asked(&place), "{place}");
        }
    }
}

#[test]
fn an_edit_through_a_link_out_of_the_project_is_asked() {
    use std::os::unix::fs::symlink;
    let folder = crate::test_folder::Folder::new();
    let at = |name: &str| folder.path.join(name);
    for name in ["app/src", "app/.git", "other"] {
        std::fs::create_dir_all(at(name)).unwrap();
    }
    std::fs::write(at("other/file"), "").unwrap();
    for (to, name) in [
        (at("other"), "app/out"),
        (at("other/file"), "app/src/one"),
        ("../../other/new".into(), "app/src/later"),
        (at("app/.git"), "app/git"),
        (at("app/src"), "app/in"),
        (at("app"), "named"),
    ] {
        symlink(to, at(name)).unwrap();
    }
    for root in ["app", "named"] {
        let mut agent = agent(Setup {
            access: Access::Edits,
            folder: folder.path(root),
            ..Setup::default()
        });
        let mut asked = |path: &str| {
            let place = format!(r#""locations":[{{"path":"{path}"}}]"#);
            let reply = agent.read(&ASK.replace(r#""rawInput":{"path":"a.txt"}"#, &place));
            assert_eq!(reply.events.len() + reply.lines.len(), 1);
            reply.lines.is_empty()
        };
        for inside in [
            "src/new",
            "in/new/er",
            "in/../src/x",
            "new/../y",
            "out/../app/x",
        ] {
            assert!(!asked(inside), "{root}: {inside}");
        }
        assert!(!asked(&folder.path("app/src/x")), "{root}");
        for outside in [
            "out/x",
            "out/new/x",
            "out/../x",
            "src/one",
            "src/later",
            "git/config",
        ] {
            assert!(asked(outside), "{root}: {outside}");
        }
    }
}

#[test]
fn an_acp_yes_for_once_is_never_told_as_a_yes_for_good() {
    let only_always = ASK.replace("allow_once", "other");
    let mut a = open(Access::Supervised);
    let _ = a.read(&only_always);
    let line = a.answer("40", Answer::Once).lines.remove(0);
    assert!(line.contains(r#""outcome":"cancelled""#), "{line}");
    let line = open(Access::Full).read(&only_always).lines.remove(0);
    assert!(line.contains(r#""outcome":"cancelled""#), "{line}");
}

#[test]
fn an_acp_question_with_an_id_used_before_takes_its_place() {
    let mut a = open(Access::Supervised);
    let _ = a.read(ASK);
    let _ = a.read(&ASK.replace(r#""optionId":"y""#, r#""optionId":"new""#));
    let line = a.answer("40", Answer::Once).lines.remove(0);
    assert!(line.contains(r#""optionId":"new""#), "{line}");
    assert_eq!(a.answer("40", Answer::Once), Reply::default());
}

#[test]
fn acp_answers_choose_an_option_that_was_offered() {
    let answer = |line: &str, answer| {
        let mut a = open(Access::Supervised);
        let events = a.read(line).events;
        let [Event::Ask(q)] = &events[..] else {
            panic!()
        };
        a.answer(&q.id, answer).lines.remove(0)
    };
    assert!(answer(ASK, Answer::Once).contains(r#""optionId":"y""#));
    assert!(answer(ASK, Answer::Session).contains(r#""optionId":"Y""#));
    assert!(answer(ASK, Answer::Decline).contains(r#""optionId":"n""#));
    let no_way_out = ASK.replace("reject_once", "other");
    assert!(answer(&no_way_out, Answer::Decline).contains(r#""outcome":"cancelled""#));
}

#[test]
fn a_stop_cancels_the_acp_turn_and_its_questions() {
    let mut a = open(Access::Supervised);
    let _ = a.prompt("go");
    let _ = a.read(ASK);
    let lines = a.stop().lines;
    assert!(lines[0].contains("session/cancel") && lines[1].contains("cancelled"));
    let end = r#"{"id":4,"result":{"stopReason":"cancelled"}}"#;
    assert_eq!(a.read(end).events, [Event::Done(Outcome::Stopped)]);
    let mut early = agent(Setup::default());
    let _ = early.prompt("go");
    assert_eq!(early.stop().events, [Event::Done(Outcome::Stopped)]);
}

#[test]
fn acp_turns_end_as_their_reason_says() {
    let end = |reason: &str| {
        let mut a = open(Access::Supervised);
        let _ = a.prompt("go");
        let line = format!(r#"{{"id":4,"result":{{"stopReason":"{reason}"}}}}"#);
        a.read(&line).events.remove(0)
    };
    assert_eq!(end("end_turn"), Event::Done(Outcome::Finished));
    assert!(matches!(end("refusal"), Event::Done(Outcome::Failed(_))));
    assert!(matches!(end("max_tokens"), Event::Done(Outcome::Failed(_))));
}

#[test]
fn acp_updates_become_events() {
    // Where edits need no question, so that none is missed here.
    let mut a = open(Access::Edits);
    let mut read = |kind: &str, rest: &str| a.read(&update(kind, rest)).events;
    assert_eq!(
        read(
            "agent_thought_chunk",
            r#""content":{"type":"text","text":"hm"}"#
        ),
        [Event::Thought("hm".into())]
    );
    assert_eq!(
        read("usage_update", r#""used":5,"size":10"#),
        [Event::Context(5, 10)]
    );
    let costs = r#""used":5,"size":10,"cost":{"amount":0.25,"currency":"USD"}"#;
    assert_eq!(
        read("usage_update", costs),
        [Event::Context(5, 10), Event::Spent(Some(250_000))]
    );
    assert_eq!(read("plan", r#""entries":[]"#), []);
    for (kind, ours) in [
        ("read", Kind::Read),
        ("move", Kind::Edit),
        ("execute", Kind::Run),
        ("fetch", Kind::Fetch),
        ("think", Kind::Other),
    ] {
        let rest = format!(
            r#""toolCallId":"c","title":"T","kind":"{kind}","status":"completed","content":[{{"type":"content","content":{{"type":"text","text":"out"}}}}]"#
        );
        let [Event::Tool(t)] = &read("tool_call", &rest)[..] else {
            panic!()
        };
        assert_eq!(
            (t.kind, t.output.as_str(), t.progress),
            (ours, "out", Progress::Done)
        );
    }
    let failed = read("tool_call_update", r#""toolCallId":"c","status":"failed""#);
    assert!(matches!(&failed[..], [Event::Tool(t)] if t.progress == Progress::Failed));
}

#[test]
fn an_acp_request_dot_does_not_know_is_refused() {
    let mut a = open(Access::Full);
    let reply = a.read(r#"{"id":"x","method":"fs/write_text_file","params":{}}"#);
    assert!(reply.events.is_empty() && reply.lines[0].contains("-32601"));
    for nothing in ["", "log line", r#"{"method":"other/note","params":{}}"#] {
        assert_eq!(a.read(nothing), Reply::default());
    }
}

#[test]
fn an_acp_agent_is_told_that_dot_reads_and_writes_no_file_for_it() {
    let hello = Acp::new("kimi", &["acp"], Setup::default()).greet();
    let v = Value::parse(&hello.lines[0]).unwrap();
    assert_eq!(v.get("method").as_str(), "initialize");
    assert_eq!(v.at("params.protocolVersion").as_u64(), Some(1));
    let able = v.at("params.clientCapabilities").to_string();
    let none = r#"{"fs":{"readTextFile":false,"writeTextFile":false},"terminal":false}"#;
    assert_eq!(able, none);
}

#[test]
fn only_the_answer_to_the_message_ends_an_acp_turn() {
    let mut a = open(Access::Supervised);
    for line in [r#"{"result":{}}"#, r#"{"id":99,"result":{}}"#] {
        assert_eq!(a.read(line), Reply::default(), "no turn runs: {line}");
    }
    let _ = a.prompt("hi");
    for line in [r#"{"result":{}}"#, r#"{"id":99,"result":{}}"#] {
        assert_eq!(a.read(line), Reply::default(), "{line}");
    }
}

#[test]
fn an_acp_question_shows_its_input_and_nothing_empty() {
    let Event::Ask(question) = &open(Access::Supervised).read(ASK).events[0] else {
        panic!("it asks");
    };
    assert_eq!(question.detail, r#"{"path":"a.txt"}"#);
    let bare = ASK.replace(r#","rawInput":{"path":"a.txt"}"#, "");
    let Event::Ask(question) = &open(Access::Supervised).read(&bare).events[0] else {
        panic!("it asks");
    };
    assert_eq!(question.detail, "");
}

#[test]
fn an_acp_update_of_a_new_kind_means_nothing() {
    let mut a = open(Access::Supervised);
    for (kind, rest) in [("new_kind", r#""x":1"#), ("usage_update", r#""used":1"#)] {
        assert_eq!(a.read(&update(kind, rest)), Reply::default(), "{kind}");
    }
    assert_eq!(a.read(r#"{"method":"other/news"}"#), Reply::default());
}

#[test]
fn a_file_changed_without_a_question_is_told_once() {
    let notes = |a: &mut Acp, lines: &[&str]| {
        let events = lines.iter().flat_map(|l| a.read(l).events);
        events.filter(|e| matches!(e, Event::Note(_))).count()
    };
    let begins = |id: &str| {
        let rest = format!(r#""toolCallId":"{id}","kind":"edit","status":"in_progress""#);
        update("tool_call", &rest)
    };
    // Most agents say the kind in the first line only.
    let ends = |id: &str, how: &str| {
        let rest = format!(r#""toolCallId":"{id}","status":"{how}""#);
        update("tool_call_update", &rest)
    };
    let mut a = open(Access::Supervised);
    assert_eq!(notes(&mut a, &[&begins("a"), &ends("a", "failed")]), 0);
    assert_eq!(notes(&mut a, &[&begins("b"), &ends("b", "completed")]), 1);
    assert_eq!(notes(&mut a, &[&begins("d"), &ends("d", "completed")]), 0);
    // One that was asked about, one that a yes for good allows, and one where
    // edits need no question.
    let mut a = open(Access::Supervised);
    assert_eq!(
        notes(&mut a, &[&begins("c"), ASK, &ends("c", "completed")]),
        0
    );
    let _ = a.read(ASK);
    let _ = a.answer("40", Answer::Session);
    assert_eq!(notes(&mut a, &[&begins("e"), &ends("e", "completed")]), 0);
    let mut a = open(Access::Edits);
    assert_eq!(notes(&mut a, &[&begins("f"), &ends("f", "completed")]), 0);
}
