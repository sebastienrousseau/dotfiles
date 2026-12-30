// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use std::net::TcpListener;

/// A server that says `banner`, then an offer of `kind` with `list`.
fn answering(banner: &'static str, kind: u8, list: &'static str) -> SocketAddr {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let address = listener.local_addr().unwrap();
    std::thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let mut hello = [0; 16];
        stream.read_exact(&mut hello).unwrap();
        assert_eq!(&hello, b"SSH-2.0-dot_ai\r\n");
        let mut said = banner.as_bytes().to_vec();
        said.extend([0, 0, 1, 0, 6, kind]);
        said.extend([7; 16]);
        said.extend(u32::try_from(list.len()).unwrap().to_be_bytes());
        said.extend(list.as_bytes());
        stream.write_all(&said).unwrap();
    });
    address
}

#[test]
fn a_server_says_itself_whether_it_is_post_quantum_only() {
    let only = "mlkem768x25519-sha256,sntrup761x25519-sha512@openssh.com,ext-info-s,kex-strict-s-v00@openssh.com";
    let address = answering("SSH-2.0-OpenSSH_10.6\r\n", 20, only);
    assert_eq!(server(address), Server::On(Vec::new()));
    let both = "mlkem768x25519-sha256,curve25519-sha256,ecdh-sha2-nistp256";
    let address = answering("Welcome\r\nSSH-2.0-OpenSSH_10.6\r\n", 20, both);
    let classical = ["curve25519-sha256", "ecdh-sha2-nistp256"].map(str::to_owned);
    assert_eq!(server(address), Server::On(classical.to_vec()));
}

#[test]
fn what_is_no_ssh_server_is_not_taken_for_one() {
    assert_eq!(
        server(answering("HTTP/1.1 400\r\n", 20, "")),
        Server::Unclear
    );
    assert_eq!(server(answering("SSH-2.0-x\r\n", 1, "a")), Server::Unclear);
    // Nothing serves this port, and no test is given it.
    let free = SocketAddr::from(([127, 0, 0, 1], 1));
    assert_eq!(server(free), Server::Off);
}

#[test]
fn the_page_says_what_to_write_on_the_phone_and_what_is_missing() {
    let near = ("192.168.1.20".parse().unwrap(), "in the same network");
    let told =
        |addresses: &[(IpAddr, &str)], server| page("ada", ".local/bin/dot", addresses, &server);
    let text = told(&[near], Server::On(Vec::new()));
    assert!(text.contains("  ssh -t ada@192.168.1.20 .local/bin/dot ai\n    in the same network"));
    assert!(text.contains("is on, and post-quantum only.") && !text.contains("KexAlgorithms"));
    let text = told(&[], Server::On(vec!["curve25519-sha256".into()]));
    assert!(text.contains("no network now") && text.contains("It also takes curve25519-sha256."));
    assert!(text.contains("KexAlgorithms mlkem768x25519-sha256"));
    let text = told(&[near], Server::Off);
    assert!(text.contains("enable --now sshd") && text.contains("KexAlgorithms"));
    assert!(told(&[near], Server::Unclear).contains("does not say how"));
}

#[test]
fn a_tailnet_is_known_by_its_addresses() {
    for (address, is_one) in [
        ("100.64.0.1", true),
        ("100.127.255.254", true),
        ("100.128.0.1", false),
        ("192.168.1.2", false),
        ("::1", false),
    ] {
        assert_eq!(
            is_of_a_tailnet(address.parse().unwrap()),
            is_one,
            "{address}"
        );
    }
    assert!(addresses().len() <= 2);
    assert_eq!(address_towards("127.0.0.1"), None);
}

#[test]
fn only_an_agent_with_an_app_of_its_own_and_a_session_is_shown_there() {
    let words = own_app("claude", "s1").unwrap();
    assert_eq!(words, ["--resume", "s1", "--remote-control"]);
    assert_eq!(own_app("agy", "s1").unwrap()[0], "--conversation");
    for (agent, session) in [
        ("claude", ""),
        ("claude", "--x"),
        ("codex", "s1"),
        ("aider", "s1"),
    ] {
        assert_eq!(own_app(agent, session), None, "{agent} {session}");
    }
}

#[test]
fn a_tmux_that_is_not_there_is_an_error() {
    let away = Away::of("/nowhere/tmux", "a");
    assert!(!away.is_open());
    assert!(away.open(&[], "/").is_err());
    away.close();
    assert_eq!(away.shows(1), "");
    assert_eq!(Away::of("false", "a").open(&[], "/"), Err(String::new()));
}
