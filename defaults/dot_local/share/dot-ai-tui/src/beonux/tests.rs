// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use crate::test_folder::Folder;
use std::fs::{self, File};
use std::os::unix::net::UnixListener;
use std::sync::mpsc::channel;
use std::time::{Duration, UNIX_EPOCH};

/// A model that gives the next of `answers` to each request, and then what it
/// was asked. An answer that ends in `…` never ends.
fn model(folder: &Folder, answers: &'static [&'static str]) -> JoinHandle<Vec<String>> {
    let listener = UnixListener::bind(folder.at("s")).unwrap();
    thread::spawn(move || {
        let mut asked = Vec::new();
        for answer in answers {
            let (mut stream, _) = listener.accept().unwrap();
            let mut from = BufReader::new(stream.try_clone().unwrap());
            let (mut line, mut length) = (String::new(), 0);
            while from.read_line(&mut line).unwrap() > 0 && line != "\r\n" {
                if let Some(n) = line.strip_prefix("Content-Length: ") {
                    length = n.trim().parse().unwrap();
                }
                line.clear();
            }
            let mut body = vec![0; length];
            from.read_exact(&mut body).unwrap();
            asked.push(String::from_utf8(body).unwrap());
            let whole = answer.strip_suffix('…');
            stream
                .write_all(whole.unwrap_or(answer).as_bytes())
                .unwrap();
            if whole.is_some() {
                // Until the other side hangs up.
                let _ = from.read(&mut [0]);
            }
        }
        asked
    })
}

/// What [`talk`] writes for the lines `input`, a pause before each `stop`.
fn told(folder: &Folder, input: &[&str]) -> String {
    let file = folder.write("out", "");
    let output = {
        let file = file.clone();
        move || File::options().append(true).open(&file).unwrap()
    };
    let (to, from) = channel::<String>();
    let socket = folder.at("s");
    let talks = thread::spawn(move || talk(&socket, BufReader::new(Lines(from)), output).unwrap());
    let ends = || fs::read_to_string(&file).unwrap().matches(END).count();
    for (n, line) in input.iter().enumerate() {
        if *line == STOP {
            while !fs::read_to_string(&file).unwrap().contains("Once") {
                thread::sleep(Duration::from_millis(2));
            }
        }
        to.send(format!("{line}\n")).unwrap();
        // The next request comes once this answer has ended, as in the screen.
        let stopped_next = input.get(n + 1) == Some(&STOP);
        let requests = input[..=n].iter().filter(|l| **l != STOP).count();
        while !stopped_next && ends() < requests {
            thread::sleep(Duration::from_millis(2));
        }
    }
    drop(to);
    talks.join().unwrap();
    fs::read_to_string(&file).unwrap()
}

/// Lines as they are sent, and the end when nobody sends any more.
struct Lines(std::sync::mpsc::Receiver<String>);

impl Read for Lines {
    fn read(&mut self, into: &mut [u8]) -> std::io::Result<usize> {
        let line = self.0.recv().unwrap_or_default();
        into[..line.len()].copy_from_slice(line.as_bytes());
        Ok(line.len())
    }
}

#[test]
fn an_answer_in_chunks_is_put_together() {
    let folder = Folder::new();
    // The cut between two chunks is in the middle of a line; one has a note.
    let asked = model(
        &folder,
        &[
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n\
             c\r\ndata: {\"a\":1\r\n4;note\r\n}\n\n\n\r\n9\r\ndata: {}\n\r\nf\r\n: a comment....\r\n\
             0\r\n\r\n",
            "HTTP/1.1 400 Bad Request\r\n\r\n{\"error\":{}}\n",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nff\r\ndata: {\"cut\":1}\n",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nnot a size\r\n",
        ],
    );
    let out = told(
        &folder,
        &["{\"n\":1}", "{\"n\":2}", "{\"n\":3}", "{\"n\":4}"],
    );
    assert_eq!(
        out,
        format!(
            "{{\"a\":1}}\n{{}}\n{END}\n{{\"error\":{{}}}}\n{END}\n{{\"cut\":1}}\n{END}\n{END}\n"
        )
    );
    let numbers = ["{\"n\":1}", "{\"n\":2}", "{\"n\":3}", "{\"n\":4}"];
    assert_eq!(asked.join().unwrap(), numbers);
}

#[test]
fn the_model_says_how_much_fits() {
    let folder = Folder::new();
    assert_eq!(room(&folder.at("s")), None);
    let props = "HTTP/1.1 200 OK\r\n\r\n{\"default_generation_settings\":{\"n_ctx\":8192}}\n";
    let answers: &[&str] = Box::leak(Box::new([props, "HTTP/1.1 404 No\r\n\r\n", props]));
    let asked = model(&folder, answers);
    assert_eq!(room(&folder.at("s")), Some(8192));
    assert_eq!(room(&folder.at("s")), None);
    let out = folder.at("told");
    let output = || {
        File::options()
            .create(true)
            .append(true)
            .open(&out)
            .unwrap()
    };
    talk(&folder.at("s"), "room\n".as_bytes(), output).unwrap();
    assert_eq!(fs::read_to_string(&out).unwrap(), "{\"room\":8192}\n");
    assert_eq!(asked.join().unwrap(), ["", "", ""]);
}

#[test]
fn an_answer_is_stopped_halfway_and_the_next_one_comes() {
    let folder = Folder::new();
    let asked = model(
        &folder,
        &[
            "HTTP/1.1 200 OK\r\n\r\ndata: {\"t\":\"Once\"}\n…",
            "HTTP/1.1 200 OK\r\n\r\ndata: {\"t\":\"yes\"}\n",
        ],
    );
    let out = told(&folder, &["{}", STOP, "{}"]);
    assert_eq!(
        out,
        format!("{{\"t\":\"Once\"}}\n{END}\n{{\"t\":\"yes\"}}\n{END}\n")
    );
    assert_eq!(asked.join().unwrap().len(), 2);
}

#[test]
fn a_model_that_is_off_or_silent_is_said() {
    let folder = Folder::new();
    assert!(told(&folder, &["{}"]).contains("beonux-assist setup"));
    // A socket that nobody listens on any more.
    drop(UnixListener::bind(folder.at("s")).unwrap());
    // A process that another test starts at this moment has it for as long.
    while UnixStream::connect(folder.at("s")).is_ok() {
        std::thread::yield_now();
    }
    assert!(told(&folder, &["{}"]).contains("systemctl --user status beonux-ai"));
}

#[test]
fn the_socket_is_the_persons_own() {
    let folder = Folder::new();
    let run = folder.path.to_str().unwrap();
    let at = |set: &[(&str, &str)]| Environment::fixed(set, "box", UNIX_EPOCH);
    let there = at(&[("XDG_RUNTIME_DIR", run)]);
    assert_eq!(socket(&there), folder.at("beonux-ai/model.sock"));
    assert_eq!(socket(&at(&[])), Path::new("/run/beonux-ai/model.sock"));
    assert!(!is_on(&there));
    folder.write("beonux-ai/model.sock", "");
    assert!(is_on(&there));
}

#[test]
fn a_refusal_before_the_question_was_read_is_said() {
    let folder = Folder::new();
    let listener = UnixListener::bind(folder.at("s")).unwrap();
    let refuses = thread::spawn(move || {
        for answer in [
            "HTTP/1.1 503 Busy\r\n\r\n{\"error\":{\"message\":\"Loading\"}}\n",
            "",
        ] {
            let (mut stream, _) = listener.accept().unwrap();
            stream.write_all(answer.as_bytes()).unwrap();
        }
    });
    // More than a socket holds, so that the writing fails.
    let long = format!("{{\"n\":\"{}\"}}", "x".repeat(4 << 20));
    let answer = |text: &str| {
        let mut out = Vec::new();
        match ask(&folder.at("s"), text) {
            Ok((_, from)) => pass_on(from, &mut out).map(|()| String::from_utf8(out).unwrap()),
            Err(error) => Err(error),
        }
    };
    assert_eq!(
        answer(&long).unwrap(),
        format!("{{\"error\":{{\"message\":\"Loading\"}}}}\n{END}\n")
    );
    assert!(answer(&long).is_err(), "it said nothing");
    refuses.join().unwrap();
}
