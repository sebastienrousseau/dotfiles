// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `/phone`: how to reach the agents from a phone.

use super::menu::{Choice, Entry, Menu, Source};
use super::{News, Screen};
use crate::phone::{self, Away};
use std::net::SocketAddr;

/// Where this computer's SSH server is looked for.
const SSH: SocketAddr = SocketAddr::new(std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST), 22);

/// How long the agent's own screen may take to come up, in tenths of a second.
const START: u32 = 150;

/// A way to the phone.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Way {
    /// This screen, over SSH.
    Ssh,
    /// The thread shown, in the app of its AI's maker.
    App,
    /// The thread shown comes back from there.
    Back,
}

impl Screen {
    /// Where the thread shown runs while it is open in its AI's own app.
    fn away(&self) -> Option<Away> {
        let tmux = self.world.stays_in.as_ref()?;
        let id = &self.talk().head.id;
        (!id.is_empty()).then(|| Away::of(tmux, id))
    }

    /// Whether the thread shown is open in its AI's own app: then nobody
    /// else may go on with its session.
    pub(super) fn is_away(&self) -> bool {
        let head = &self.talk().head;
        let can_be = phone::own_app(&head.agent, &head.session).is_some();
        can_be && self.away().is_some_and(|a| a.is_open())
    }

    pub(super) fn phone_menu(&self) -> Menu {
        let head = &self.talk().head;
        let ssh = "no other company between";
        let mut entries = vec![Entry::new(
            "All your agents, over SSH",
            ssh,
            Choice::Phone(Way::Ssh),
        )];
        let name = self.title_of(&head.agent);
        if self.is_away() {
            let label = format!("Take this thread back from {name}'s app");
            entries.push(Entry::new(&label, "", Choice::Phone(Way::Back)));
        } else if self.away().is_some() && phone::own_app(&head.agent, &head.session).is_some() {
            let label = format!("This thread, in {name}'s own app");
            let detail = "goes through its maker";
            entries.push(Entry::new(&label, detail, Choice::Phone(Way::App)));
        }
        Menu::new("On your phone", Source::Own, entries)
    }

    fn title_of(&self, agent: &str) -> String {
        let named = self.world.agents.iter().find(|a| a.name == agent);
        named.map_or_else(|| agent.to_owned(), |a| a.title.clone())
    }

    pub(super) fn go_to_the_phone(&mut self, way: Way) {
        match way {
            Way::Ssh => {
                let (user, dot) = self.world.login.clone();
                "Asking this computer's SSH server…".clone_into(&mut self.notice);
                self.apart(move || {
                    let server = phone::server(SSH);
                    let text = phone::page(&user, &dot, &phone::addresses(), &server);
                    News::Page("On your phone".to_owned(), text)
                });
            }
            Way::App => self.open_in_its_app(),
            Way::Back => {
                if let Some(away) = self.away() {
                    away.close();
                }
                "The thread is here again. What was said there is not shown, but the agent knows it."
                    .clone_into(&mut self.notice);
            }
        }
    }

    fn open_in_its_app(&mut self) {
        if !self.may_change() {
            return;
        }
        let head = self.talk().head.clone();
        let words = phone::own_app(&head.agent, &head.session);
        let (Some(away), Some(words)) = (self.away(), words) else {
            return;
        };
        // Two processes on one session would each go their own way.
        self.renew();
        let mut all = [&self.world.program, "ai", "start", &head.agent]
            .map(str::to_owned)
            .to_vec();
        all.extend(words);
        let title = self.title_of(&head.agent);
        self.notice = format!("Opening the thread for {title}'s app…");
        self.apart(move || {
            let text = match away.open(&all, &head.folder) {
                Err(why) => format!("It did not open: {why}"),
                Ok(()) => format!(
                    "Open {title}'s app on the phone, signed in as here: the thread is there.\n/phone takes it back. Until then it takes no message here, and /limit does not\ncount what it uses.\n\nWhat {title} shows on this computer:\n\n{}",
                    away.shows(START)
                ),
            };
            News::Page(format!("{title}'s app"), text)
        });
    }
}
