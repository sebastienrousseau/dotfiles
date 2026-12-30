// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The agents on a phone: the same screen over SSH, with no other company in
//! between; or one thread in the app of its AI's maker, where there is one.

use std::io::{BufRead, BufReader, Read, Write};
use std::net::{IpAddr, SocketAddr, TcpStream, UdpSocket};
use std::process::Command;
use std::time::Duration;

/// How long this computer's own SSH server may take to answer.
const PATIENCE: Duration = Duration::from_secs(2);

/// The key exchanges that a quantum computer does not break.
const SAFE: [&str; 5] = [
    "mlkem768x25519-sha256",
    "sntrup761x25519-sha512",
    "sntrup761x25519-sha512@openssh.com",
    "mlkem768nistp256-sha256",
    "mlkem1024nistp384-sha384",
];

/// Names in the list that are no key exchange, but say what a server can do.
const SIGNS: [&str; 2] = ["ext-info-s", "kex-strict-s-v00@openssh.com"];

/// The SSH server of this computer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Server {
    /// Nothing answers.
    Off,
    /// It answers, and takes these classical key exchanges.
    On(Vec<String>),
    /// Something answers that does not say which it takes.
    Unclear,
}

/// Asks the server at `address` which key exchanges it takes. It says so
/// before anybody signs in, so no key and no right is needed.
#[must_use]
pub fn server(address: SocketAddr) -> Server {
    let Ok(stream) = TcpStream::connect_timeout(&address, PATIENCE) else {
        return Server::Off;
    };
    exchanges(&stream).map_or(Server::Unclear, |all| {
        let is_known = |name: &str| SAFE.contains(&name) || SIGNS.contains(&name);
        let classical = all.split(',').filter(|name| !is_known(name));
        Server::On(classical.map(str::to_owned).collect())
    })
}

/// The names of the key exchanges, with commas between: RFC 4253, 7.1.
fn exchanges(stream: &TcpStream) -> Option<String> {
    stream.set_read_timeout(Some(PATIENCE)).ok()?;
    let mut writer = stream;
    writer.write_all(b"SSH-2.0-dot_ai\r\n").ok()?;
    // Neither a line nor the packet is longer than this in a true server.
    let mut reader = BufReader::new(stream.take(70_000));
    let mut line = Vec::new();
    while !line.starts_with(b"SSH-") {
        line.clear();
        if reader.read_until(b'\n', &mut line).ok()? == 0 {
            return None;
        }
    }
    // Its length, the length of the padding, the kind, a cookie of 16 bytes
    // and the length of the list.
    let mut head = [0; 4 + 1 + 1 + 16 + 4];
    reader.read_exact(&mut head).ok()?;
    let length = u32::from_be_bytes([head[22], head[23], head[24], head[25]]);
    let length = usize::try_from(length).ok().filter(|l| *l <= 35_000)?;
    let mut list = vec![0; length];
    reader.read_exact(&mut list).ok()?;
    let is_offer = head[5] == 20;
    is_offer.then(|| String::from_utf8(list).ok()).flatten()
}

/// The address this computer has where a packet to `there` would leave it.
/// None is sent.
fn address_towards(there: &str) -> Option<IpAddr> {
    let socket = UdpSocket::bind("0.0.0.0:0").ok()?;
    socket.connect((there, 9)).ok()?;
    let own = socket.local_addr().ok()?.ip();
    (!own.is_loopback() && !own.is_unspecified()).then_some(own)
}

/// Whether it is an address of a private network such as Tailscale's.
fn is_of_a_tailnet(address: IpAddr) -> bool {
    matches!(address, IpAddr::V4(a) if a.octets()[0] == 100 && a.octets()[1] & 0xc0 == 64)
}

/// The addresses to reach this computer at, and from where.
#[must_use]
pub fn addresses() -> Vec<(IpAddr, &'static str)> {
    let near = address_towards("192.0.2.1").map(|a| (a, "in the same network"));
    let far = address_towards("100.100.100.100").filter(|a| is_of_a_tailnet(*a));
    let far = far.map(|a| (a, "from anywhere, over Tailscale"));
    let near = near.filter(|n| far.is_none_or(|f| f.0 != n.0));
    near.into_iter().chain(far).collect()
}

/// What to do on the phone, and what this computer still lacks for it.
#[must_use]
pub fn page(user: &str, dot: &str, addresses: &[(IpAddr, &str)], server: &Server) -> String {
    let mut text = "On the phone, in an app for SSH such as Termius:\n\n".to_owned();
    for (address, from) in addresses {
        text.push_str(
            &[
                "  ssh -t ",
                user,
                "@",
                &address.to_string(),
                " ",
                dot,
                " ai\n",
            ]
            .concat(),
        );
        text.push_str(&["    ", from, "\n"].concat());
    }
    if addresses.is_empty() {
        text.push_str("  This computer has no network now.\n");
    }
    text.push_str("\nIt shows this same screen in the size of the phone. All commands and keys\nare the same, and the agents go on when you put it away.\n\n");
    text.push_str(match server {
        Server::Off => {
            "The SSH server of this computer is off. To turn it on:\n\n  Linux  sudo systemctl enable --now sshd\n  macOS  System Settings, General, Sharing, Remote Login\n\n"
        }
        Server::Unclear => "What answers at port 22 does not say how it keeps secrets.\n",
        Server::On(classical) if classical.is_empty() => {
            "The SSH server of this computer is on, and post-quantum only.\n"
        }
        Server::On(_) => "The SSH server of this computer is on, but not post-quantum only.\n",
    });
    if let Server::On(classical) = server
        && !classical.is_empty()
    {
        text.push_str(&["It also takes ", &classical.join(", "), ".\n"].concat());
    }
    if !matches!(server, Server::On(classical) if classical.is_empty()) {
        text.push_str("What is recorded over a classical key exchange can be read once a quantum\ncomputer exists. To take no other than a post-quantum one, write this in\n/etc/ssh/sshd_config.d/10-post-quantum.conf and start the server again:\n\n  KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512@openssh.com\n");
    }
    text
}

/// The options with which `agent` goes on with `session` and shows it in the
/// app of its maker. `None` where it has none that works in dot's sandbox.
#[must_use]
pub fn own_app(agent: &str, session: &str) -> Option<[String; 3]> {
    let resume = match agent {
        "claude" => "--resume",
        "agy" => "--conversation",
        _ => return None,
    };
    let is_name = !session.is_empty() && !session.starts_with('-');
    is_name.then(|| [resume, session, "--remote-control"].map(str::to_owned))
}

/// A thread that is open in its AI's own app: it runs in a session of the
/// tmux that the screen stays in, where nobody has to look at it.
pub struct Away {
    tmux: String,
    name: String,
}

impl Away {
    /// That of the thread `id`.
    #[must_use]
    pub fn of(tmux: &str, id: &str) -> Self {
        Self {
            tmux: tmux.to_owned(),
            name: format!("phone-{id}"),
        }
    }

    fn command(&self, word: &str) -> Command {
        let mut command = Command::new(&self.tmux);
        command.args([word, "-t", &format!("={}:", self.name)]);
        command
    }

    /// Whether it is open.
    #[must_use]
    pub fn is_open(&self) -> bool {
        let done = self.command("has-session").output();
        done.is_ok_and(|o| o.status.success())
    }

    /// Opens it: `words`, in `folder`.
    ///
    /// # Errors
    ///
    /// What tmux says when it cannot.
    pub fn open(&self, words: &[String], folder: &str) -> Result<(), String> {
        // What it said at its end stays long enough to be read.
        let script = "\"$@\"; printf '\\nIt ended with status %s.\\n' \"$?\"; sleep 10";
        let mut tmux = Command::new(&self.tmux);
        tmux.args(["new-session", "-d", "-x", "100", "-y", "40", "-s"]);
        tmux.args([&self.name, "-c", folder, "sh", "-c", script, "sh"]);
        let done = tmux.args(words).output().map_err(|e| e.to_string())?;
        if done.status.success() {
            return Ok(());
        }
        Err(String::from_utf8_lossy(&done.stderr).trim().to_owned())
    }

    /// Ends it.
    pub fn close(&self) {
        let _ = self.command("kill-session").output();
    }

    /// What it shows, once that has stood still for a second; after `most`
    /// tenths of a second whatever it shows.
    #[must_use]
    pub fn shows(&self, most: u32) -> String {
        let (mut shown, mut still) = (String::new(), 0);
        for _ in 0..most {
            std::thread::sleep(Duration::from_millis(100));
            let mut look = self.command("capture-pane");
            let Ok(now) = look.arg("-p").output() else {
                break;
            };
            let now = String::from_utf8_lossy(&now.stdout).trim().to_owned();
            still = if now == shown { still + 1 } else { 0 };
            shown = now;
            if still >= 10 && !shown.is_empty() {
                break;
            }
        }
        shown
    }
}

#[cfg(test)]
mod tests;
