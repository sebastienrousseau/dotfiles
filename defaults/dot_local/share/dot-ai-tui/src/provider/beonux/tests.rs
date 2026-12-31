// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;

/// The bytes of the talk that fit into the usual room.
const TALK: usize = 9_216;

/// The roles and texts of the request in `reply`, without the rules.
fn sent(reply: &Reply) -> Vec<(String, String)> {
    let request = Value::parse(&reply.lines[0]).unwrap();
    let messages = request.get("messages").items();
    assert_eq!(messages[0].get("role").as_str(), "system");
    let text = |v: &Value, key| v.get(key).as_str().to_owned();
    let each = |m: &Value| (text(m, "role"), text(m, "content"));
    messages[1..].iter().map(each).collect()
}

fn piece(text: &str) -> String {
    format!(r#"{{"choices":[{{"delta":{{"content":"{text}"}}}}]}}"#)
}

/// One whole turn; how it ended.
fn turn(wire: &mut Beonux, says: &str, lines: &[&str]) -> Vec<Event> {
    let _ = wire.prompt(says);
    let read = lines.iter().chain([&END]);
    read.flat_map(|line| wire.read(line).events).collect()
}

fn pairs(said: &[(&str, &str)]) -> Vec<(String, String)> {
    let own = |(who, text): &(&str, &str)| ((*who).to_owned(), (*text).to_owned());
    said.iter().map(own).collect()
}

#[test]
fn beonux_answers_in_pieces_and_remembers_the_talk() {
    let mut wire = Beonux::default();
    assert_eq!(
        (wire.command(), wire.greet().lines),
        (vec!["beonux".to_owned()], vec!["room".to_owned()])
    );
    let usage = r#"{"choices":[],"usage":{"total_tokens":38}}"#;
    assert_eq!(
        turn(
            &mut wire,
            "hi",
            &[&piece("good "), "no json", &piece("day"), usage]
        ),
        [
            Event::Text("good ".into()),
            Event::Text("day".into()),
            Event::Context(38, ROOM),
            Event::Spent(Some(0)),
            Event::Done(Outcome::Finished),
        ]
    );
    // What comes after the end is of nobody's turn.
    assert_eq!(wire.read(&piece("late")), Reply::default());
    let next = wire.prompt("and?");
    assert_eq!(
        sent(&next),
        pairs(&[("user", "hi"), ("assistant", "good day"), ("user", "and?")])
    );
}

#[test]
fn beonux_is_sent_the_latest_of_the_talk_that_fits() {
    let mut wire = Beonux::default();
    let long = "x".repeat(TALK / 2);
    for _ in 0..3 {
        turn(&mut wire, &long, &[&piece("yes")]);
    }
    let request = wire.prompt("now");
    let all: usize = sent(&request).iter().map(|(_, t)| t.len()).sum();
    assert!(all <= TALK && all > TALK / 2, "{all} bytes");
    assert_eq!(sent(&request).last().unwrap().1, "now");
    // The message itself is never cut: whether it fits is the model's to say.
    let whole = "y".repeat(TALK * 2);
    turn(&mut wire, "now", &[&piece("yes")]);
    assert_eq!(sent(&wire.prompt(&whole)), pairs(&[("user", &whole)]));
}

#[test]
fn beonux_uses_the_room_that_its_model_has() {
    let mut wire = Beonux::default();
    assert_eq!(wire.read(r#"{"room":8192}"#), Reply::default());
    let long = "x".repeat(TALK - 100);
    turn(&mut wire, &long, &[&piece("yes")]);
    let usage = r#"{"usage":{"total_tokens":9}}"#;
    let events = turn(&mut wire, &long, &[&piece("yes"), usage]);
    assert_eq!(events[1], Event::Context(9, 8192));
    // Two long messages do not fit into the usual room.
    assert_eq!(sent(&wire.prompt("now")).len(), 5);
}

#[test]
fn beonux_can_be_stopped_and_keeps_what_it_had_said() {
    let mut wire = Beonux::default();
    let _ = wire.prompt("a story");
    let _ = wire.read(&piece("Once"));
    assert_eq!(wire.stop().lines, [STOP]);
    assert_eq!(wire.read(&piece(" upon")), Reply::default());
    let end = wire.read(END).events;
    assert_eq!(end.last(), Some(&Event::Done(Outcome::Stopped)));
    let next = sent(&wire.prompt("go on"));
    assert_eq!(next[1], ("assistant".into(), "Once".into()));
}

#[test]
fn beonux_says_what_to_do_when_it_cannot_answer() {
    let refused = |kind: &str| format!(r#"{{"error":{{"type":"{kind}","message":"the words"}}}}"#);
    for (line, says) in [
        (refused("exceed_context_size_error"), "Send less at once"),
        (refused("unavailable_error"), "in a few seconds"),
        (refused("other"), "the words"),
        ("{}".to_owned(), "ended before it answered"),
    ] {
        let mut wire = Beonux::default();
        let events = turn(&mut wire, "too much", &[&line]);
        let Some(Event::Done(Outcome::Failed(why))) = events.last() else {
            panic!("{events:?}")
        };
        assert!(why.contains(says), "{why}");
        // It is not asked again with the next message.
        assert_eq!(sent(&wire.prompt("less")), pairs(&[("user", "less")]));
    }
    assert_eq!(
        Beonux::default().answer("q", Answer::Once),
        Reply::default()
    );
}
