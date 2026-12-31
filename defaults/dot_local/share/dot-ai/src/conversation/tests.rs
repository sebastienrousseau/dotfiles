// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use crate::provider::Kind;

fn with(agent: &str) -> Conversation {
    let head = Head {
        agent: agent.to_owned(),
        folder: "/w".to_owned(),
        ..Head::default()
    };
    Conversation::new(head, Vec::new())
}

fn text(t: &str) -> String {
    format!(r#"{{"type":"stream_event","event":{{"delta":{{"type":"text_delta","text":"{t}"}}}}}}"#)
}

const CALL: &str = r#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t","name":"Bash","input":{"command":"ls"}}]}}"#;
const CALLED: &str = r#"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t","content":"a b"}]}}"#;
const ASK: &str = r#"{"type":"control_request","request_id":"q","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"ls"}}}"#;
const DONE: &str = r#"{"type":"result","subtype":"success"}"#;

#[test]
fn a_first_message_starts_the_agent_through_dot() {
    let mut c = with("claude");
    let steps = c.send("\n fix the bug\nplease");
    let Step::Start(words) = &steps[0] else {
        panic!()
    };
    assert_eq!(words[..3], ["ai", "start", "claude"]);
    assert!(matches!(&steps[1..], [Step::Write(_), Step::Write(m)] if m.contains("fix the bug")));
    assert_eq!(
        (c.head.title.as_str(), c.state),
        ("fix the bug", State::Working)
    );
}

#[test]
fn an_answer_in_pieces_is_one_item() {
    let mut c = with("claude");
    let _ = c.send("hi");
    for line in [&text("a"), &text("b"), CALL, CALLED, &text("c"), DONE] {
        let _ = c.read(line);
    }
    let tool = Tool {
        id: "t".into(),
        kind: Kind::Run,
        title: "ls".into(),
        output: "a b".into(),
        progress: Progress::Done,
    };
    let items = [
        Item::User("hi".into()),
        Item::Agent("ab".into()),
        Item::Tool(tool),
        Item::Agent("c".into()),
    ];
    assert_eq!((c.items.as_slice(), c.state), (&items[..], State::Idle));
}

#[test]
fn a_second_message_uses_the_process_that_runs() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let _ = c.read(DONE);
    assert!(matches!(&c.send("more")[..], [Step::Write(_)]));
    assert_eq!(c.head.title, "hi");
}

#[test]
fn a_question_is_answered_once_and_the_work_goes_on() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let _ = c.read(ASK);
    assert_eq!((c.state, c.questions.len()), (State::Asking, 1));
    assert!(matches!(&c.answer(Answer::Decline)[..], [Step::Write(l)] if l.contains("deny")));
    assert_eq!(c.state, State::Working);
    assert_eq!(c.items.last(), Some(&Item::Note("Declined: ls".into())));
    assert_eq!(c.answer(Answer::Once), []);
    let _ = c.read(ASK);
    let _ = c.read(r#"{"type":"control_cancel_request","request_id":"q"}"#);
    assert_eq!((c.state, c.questions.len()), (State::Working, 0));
}

#[test]
fn a_message_during_a_turn_steers_or_waits_its_turn() {
    let mut c = with("claude");
    let _ = c.send("hi");
    assert!(c.steers());
    assert_eq!(c.send("left").len(), 1);
    let mut k = with("kimi");
    let _ = k.send("hi");
    assert_eq!(k.send("next"), []);
    assert_eq!((k.queue.len(), k.items.len(), k.steers()), (1, 1, false));
}

#[test]
fn a_stopped_turn_leaves_no_tool_running() {
    let mut c = with("claude");
    assert_eq!(c.stop(), []);
    let _ = c.send("hi");
    let _ = c.read(CALL);
    assert!(matches!(&c.stop()[..], [Step::Write(l)] if l.contains("interrupt")));
    let _ = c.read(DONE);
    assert!(matches!(&c.items[1], Item::Tool(t) if t.progress == Progress::Failed));
    assert_eq!(
        (c.items.last(), c.state),
        (Some(&Item::Note("Stopped".into())), State::Idle)
    );
}

#[test]
fn an_agent_that_dies_during_a_turn_says_why() {
    let mut c = with("claude");
    let _ = c.send("hi");
    c.ended(Some("no such model".into()));
    assert_eq!(
        (c.items.last(), c.state),
        (Some(&Item::Note("no such model".into())), State::Failed)
    );
    let _ = c.send("again");
    c.ended(None);
    assert_eq!(c.state, State::Failed, "it had not answered");
    let count = c.items.len();
    c.ended(Some("late".into()));
    assert_eq!(c.items.len(), count, "between turns its end is no news");
    assert!(
        matches!(&c.send("third")[0], Step::Start(_)),
        "and the next message starts it"
    );
}

#[test]
fn an_agent_without_a_protocol_is_run_for_each_message() {
    let mut c = with("aider");
    assert_eq!(
        c.send("hi"),
        [Step::Start(
            ["ai", "run", "aider", "hi"].map(str::to_owned).to_vec()
        )]
    );
    let _ = c.read("one");
    let _ = c.read("two");
    c.ended(None);
    assert_eq!(
        (c.items.last(), c.state),
        (Some(&Item::Agent("one\ntwo\n".into())), State::Idle)
    );
    let Step::Start(words) = c.send("and?").remove(0) else {
        panic!()
    };
    assert!(
        words[3].contains("User: hi")
            && words[3].contains("one\ntwo")
            && words[3].ends_with("and?")
    );
    assert_eq!(c.stop(), [Step::End]);
    c.ended(Some("killed".into()));
    assert_eq!(
        (c.items.last(), c.state),
        (Some(&Item::Note("Stopped".into())), State::Idle)
    );
}

#[test]
fn another_agent_is_told_what_was_said() {
    let mut c = with("claude");
    let _ = c.send("my question");
    let _ = c.read(r#"{"type":"system","subtype":"init","session_id":"s","model":"m"}"#);
    let _ = c.read(&text("my answer"));
    let _ = c.read(DONE);
    assert_eq!(c.change_agent("claude"), []);
    assert_eq!(c.change_agent("codex"), [Step::End]);
    assert_eq!((c.head.session.as_str(), c.head.model.as_str()), ("", ""));
    let _ = c.send("go on");
    let steps = c.read(r#"{"id":3,"result":{"thread":{"id":"th"}}}"#);
    assert!(
        matches!(&steps[..], [Step::Write(l)] if l.contains("my question") && l.contains("my answer") && l.contains("go on"))
    );
    assert_eq!(
        c.items.last(),
        Some(&Item::User("go on".into())),
        "the person sees their own words"
    );
}

#[test]
fn a_thread_of_another_day_goes_on_with_its_session() {
    let head = Head {
        agent: "claude".into(),
        session: "s".into(),
        ..Head::default()
    };
    let mut c = Conversation::new(head, vec![Item::User("old".into())]);
    let steps = c.send("new");
    assert!(matches!(&steps[0], Step::Start(w) if w.ends_with(&["--resume".into(), "s".into()])));
    assert!(matches!(&steps[2], Step::Write(l) if !l.contains("old")));
}

/// The same agent may have to hear it too, when its session went with it.
#[test]
fn a_turn_that_was_cut_off_is_marked_once_and_told() {
    let head = Head {
        agent: "claude".into(),
        ..Head::default()
    };
    let items = vec![Item::User("old".into()), Item::Agent("half an ans".into())];
    let mut c = Conversation::new(head, items);
    assert!(c.was_cut_off());
    let steps = c.send("go on");
    let told = |s: &Step| {
        matches!(s, Step::Write(l) if l.contains("half an ans") && l.contains("(Cut off here)")
            && !l.contains("another assistant"))
    };
    assert!(steps.iter().any(told), "{steps:?}");
    let marks = c.items.iter().filter(|i| **i == Item::Note(CUT_OFF.into()));
    assert_eq!(marks.count(), 1);
    assert!(!c.was_cut_off(), "it works");
    let mut whole = with("claude");
    let _ = whole.send("hi");
    let _ = whole.read(&text("a"));
    let _ = whole.read(DONE);
    // The screen says how long it took, before anything else is sent.
    whole.items.push(Item::Worked(1));
    assert!(!whole.was_cut_off(), "one that ended");
    let _ = whole.send("more");
    assert!(!whole.items.contains(&Item::Note(CUT_OFF.into())));
}

#[test]
fn only_what_can_no_longer_change_is_kept_on_disk() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let _ = c.read(&text("a"));
    assert_eq!(c.settled_items().len(), 1, "the answer still grows");
    let _ = c.read(CALL);
    let _ = c.read(&text("b"));
    assert_eq!(c.settled_items().len(), 2, "the tool still runs");
    let _ = c.read(CALLED);
    assert_eq!(c.settled_items().len(), 3);
    c.kept = 3;
    let _ = c.read(DONE);
    assert_eq!(c.settled_items(), [Item::Agent("b".into())]);
}

#[test]
fn a_long_conversation_is_handed_over_from_its_end() {
    let items = [
        Item::User("é".repeat(HANDOVER)),
        Item::Agent("the end".into()),
    ];
    let told = handover(&items, "x", HANDOVER);
    assert!(told.len() < HANDOVER + 300 && told.contains("the end"));
    assert_eq!(handover(&[Item::Note("n".into())], "x", HANDOVER), "x");
    assert_eq!(title(&"a".repeat(90)).chars().count(), 81);
}

#[test]
fn a_closed_thread_ends_its_process() {
    let mut c = with("claude");
    assert_eq!(c.close(), []);
    let _ = c.send("hi");
    assert_eq!(c.close(), [Step::End]);
    assert_eq!(c.state, State::Idle);
}

#[test]
fn a_session_the_agent_forgot_does_not_block_the_thread() {
    let head = Head {
        agent: "claude".into(),
        session: "gone".into(),
        ..Head::default()
    };
    let mut c = Conversation::new(head, vec![Item::User("old".into())]);
    let _ = c.send("new");
    c.ended(Some("No conversation found".into()));
    assert_eq!(c.state, State::Failed);
    let steps = c.send("again");
    assert!(matches!(&steps[0], Step::Start(w) if !w.contains(&"--resume".to_owned())));
    assert!(
        matches!(&steps[2], Step::Write(l) if l.contains("old")),
        "it is told instead"
    );
}

#[test]
fn a_question_taken_back_lets_the_turn_go_on() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let thinks = |t: &str| text(t).replace("text", "thinking");
    for line in [&thinks("first the"), &thinks(" tests"), ASK] {
        let _ = c.read(line);
    }
    assert_eq!(c.items[1..], [Item::Thought("first the tests".into())]);
    assert_eq!((c.state, c.questions.len()), (State::Asking, 1));
    let _ = c.read(r#"{"type":"control_cancel_request","request_id":"q"}"#);
    assert_eq!((c.state, c.questions.len()), (State::Working, 0));
}

#[test]
fn a_question_asked_again_is_shown_once_as_it_is_now() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let _ = c.read(ASK);
    let _ = c.read(&ASK.replace("ls", "rm x"));
    let titles: Vec<&str> = c.questions.iter().map(|q| q.title.as_str()).collect();
    assert_eq!(titles, ["rm x"]);
}

#[test]
fn a_session_or_model_that_is_an_option_is_not_given_to_the_agent() {
    let head = Head {
        agent: "claude".into(),
        session: "--dangerously-skip-permissions".into(),
        model: "--settings".into(),
        ..Head::default()
    };
    let mut c = Conversation::new(head, vec![Item::User("old".into())]);
    let steps = c.send("new");
    let Step::Start(words) = &steps[0] else {
        panic!()
    };
    assert_eq!(words.last().unwrap(), "manual", "{words:?}");
    assert!(
        matches!(&steps[2], Step::Write(l) if l.contains("old")),
        "without a session it is told what was said"
    );
}

#[test]
fn each_state_has_the_number_it_is_decided_by() {
    assert_eq!(State::ALL.map(|s| s as u8), [0, 1, 2, 3]);
    let with = |left| State::ALL.map(|s| s.with_questions(left));
    let (idle, failed) = (State::Idle, State::Failed);
    assert_eq!(with(0), [idle, State::Working, State::Working, failed]);
    assert_eq!(with(2), [idle, State::Asking, State::Asking, failed]);
}

#[test]
fn thoughts_in_pieces_are_one_item_and_calls_are_told_apart() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let thought = |t: &str| {
        format!(
            r#"{{"type":"stream_event","event":{{"delta":{{"type":"thinking_delta","thinking":"{t}"}}}}}}"#
        )
    };
    let other = CALL.replace(r#""id":"t""#, r#""id":"u""#);
    for line in [&thought("a"), &thought("b"), CALL, &other, CALLED] {
        let _ = c.read(line);
    }
    assert_eq!(c.items[1], Item::Thought("ab".into()));
    let progress = c.items[2..].iter().map(|item| match item {
        Item::Tool(tool) => (tool.id.as_str(), tool.progress),
        _ => panic!("{item:?}"),
    });
    let wanted = [("t", Progress::Done), ("u", Progress::Running)];
    assert_eq!(progress.collect::<Vec<_>>(), wanted);
}

#[test]
fn an_answer_and_a_thought_are_never_one_item() {
    let mut c = with("claude");
    let _ = c.send("hi");
    for (kind, key, word) in [
        ("text_delta", "text", "a"),
        ("thinking_delta", "thinking", "b"),
        ("text_delta", "text", "c"),
        ("text_delta", "text", "d"),
    ] {
        let delta = format!(r#"{{"type":"{kind}","{key}":"{word}"}}"#);
        let line = format!(r#"{{"type":"stream_event","event":{{"delta":{delta}}}}}"#);
        let _ = c.read(&line);
    }
    let said = [Item::Agent("a".into()), Item::Thought("b".into())];
    assert_eq!(c.items[1..3], said);
    assert_eq!(c.items[3..], [Item::Agent("cd".into())]);
}

#[test]
fn a_question_taken_back_leaves_the_others_to_answer() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let _ = c.read(ASK);
    let _ = c.read(&ASK.replace(r#""q""#, r#""r""#));
    let back = |id| format!(r#"{{"type":"control_cancel_request","request_id":"{id}"}}"#);
    let _ = c.read(&back("q"));
    assert_eq!((c.questions.len(), c.state), (1, State::Asking));
    let _ = c.read(&back("r"));
    assert_eq!((c.questions.len(), c.state), (0, State::Working));
}

#[test]
fn an_end_without_a_turn_is_told_only_when_it_failed() {
    let mut c = with("claude");
    let _ = c.send("hi");
    let _ = c.read(DONE);
    let before = c.items.len();
    let _ = c.read(DONE);
    assert_eq!((c.items.len(), c.state), (before, State::Idle));
    let failed = r#"{"type":"result","subtype":"error","result":"no credit"}"#;
    let _ = c.read(failed);
    let note = Item::Note("no credit".into());
    assert_eq!((c.items.last(), c.state), (Some(&note), State::Failed));
}

#[test]
fn the_end_of_a_text_begins_with_a_whole_character() {
    let four = "éé".to_owned();
    let cut = |most| tail(four.clone(), most);
    assert_eq!([4, 3, 2, 1].map(cut), ["éé", "…é", "…é", "…"]);
}

#[test]
fn a_call_gets_its_better_title_and_the_agent_says_how_full_it_is() {
    let mut c = with("kimi");
    let _ = c.send("hi");
    let _ = c.read(r#"{"id":1,"result":{}}"#);
    let _ = c.read(r#"{"id":2,"result":{"sessionId":"s"}}"#);
    let update = |rest: &str| {
        format!(r#"{{"method":"session/update","params":{{"update":{{"sessionUpdate":{rest}}}}}}}"#)
    };
    for rest in [
        r#""usage_update","used":5,"size":10"#,
        r#""tool_call","toolCallId":"c","title":"first","kind":"read""#,
        r#""tool_call_update","toolCallId":"c","title":"second""#,
        r#""tool_call_update","toolCallId":"c","status":"completed""#,
    ] {
        let _ = c.read(&update(rest));
    }
    assert_eq!(c.context, Some((5, 10)));
    let calls: Vec<_> = c
        .items
        .iter()
        .filter_map(|i| match i {
            Item::Tool(t) => Some((t.title.as_str(), t.progress)),
            _ => None,
        })
        .collect();
    assert_eq!(calls, [("second", Progress::Done)]);
    let _ = c.close();
    let late = update(r#""usage_update","used":6,"size":10"#);
    let _ = c.read(&late);
    assert_eq!(c.context, Some((5, 10)), "nobody listens any more");
}

#[test]
fn beonux_is_started_by_this_program_and_told_a_little() {
    let head = Head {
        agent: "beonux".into(),
        ..Head::default()
    };
    let said = vec![Item::User("é".repeat(HANDOVER))];
    let mut c = Conversation::new(head, said);
    assert!(c.knows_its_cost() && !c.tells_its_steps());
    let steps = c.send("and now?");
    assert_eq!(steps[0], Step::Start(vec!["beonux".to_owned()]));
    assert_eq!(steps[1], Step::Write("room".to_owned()));
    let Step::Write(request) = &steps[2] else {
        panic!("{steps:?}")
    };
    assert!(request.len() < HANDOVER_SMALL + 1_500 && request.contains("and now?"));
}
