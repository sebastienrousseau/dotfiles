// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `dot ai cost show --runs`: how the runs in the run log went, per agent,
//! and the latest ones that failed.

use super::session::day_before;
use crate::calendar::{moment, rfc3339};
use crate::environment::Environment;
use crate::format::{cell, fixed, float, money, span_text, whole_number};
use crate::json_text::JsonText;
use crate::runlog::{answer, is_agent_name};
use crate::sanitise::one_line;
use crate::zone::Zone;
use std::fmt::Write;
use std::path::Path;

const MAX_FAILED: usize = 10;

/// What a report needs of a run, in this order. The project comes last, so
/// that a `|` in it splits nothing.
const COLUMNS: [&str; 9] = [
    "ts",
    "delegate",
    "exit_code",
    "timed_out",
    "wrote_nothing",
    "files_changed",
    "duration_secs",
    "cost_usd",
    "project",
];

/// The runs of one agent. What its launcher does not log stays 0.
#[derive(Debug, Clone, PartialEq, Default)]
pub(crate) struct AgentRuns {
    pub agent: String,
    pub runs: i64,
    pub failed: i64,
    pub timed_out: i64,
    pub wrote_nothing: i64,
    pub files_changed: i64,
    pub seconds: f64,
    pub usd: f64,
}

/// One run.
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Run {
    pub time: String,
    pub agent: String,
    pub project: String,
    pub exit: i64,
    pub timed_out: bool,
    pub seconds: f64,
}

/// How the runs went.
#[derive(Debug, Default)]
pub(crate) struct Runs {
    /// The agent with the most runs first.
    pub agents: Vec<AgentRuns>,
    /// The latest first.
    pub failed: Vec<Run>,
}

/// How the runs from `from` (a local day) on went.
pub(crate) fn read(environment: &Environment, log: &Path, from: &str, zone: &Zone) -> Runs {
    let names = answer(
        environment,
        log,
        "SELECT name FROM pragma_table_info('runs');",
    );
    let mut out = Runs::default();
    if names.is_empty() {
        return out;
    }
    let rows = answer(environment, log, &query(&names, &day_before(from, zone)));
    rows.split('\n')
        .for_each(|row| _ = out.count(row, from, zone));
    out.agents
        .sort_by(|a, b| b.runs.cmp(&a.runs).then_with(|| a.agent.cmp(&b.agent)));
    out
}

/// The runs since a day, newest first. A log that an older `dot` made lacks
/// some columns: they read as 0.
fn query(names: &str, since: &str) -> String {
    let column = |name: &str| {
        if names.split('\n').any(|there| there == name) {
            format!("replace(replace(COALESCE({name}, 0), char(10), ' '), char(13), ' ')")
        } else {
            "0".to_owned()
        }
    };
    let columns = COLUMNS.map(column).join(", ");
    format!("SELECT {columns} FROM runs WHERE ts >= '{since}' ORDER BY ts DESC, id DESC;")
}

impl Runs {
    /// Counts one row; `None` when it is no run of the window.
    pub(super) fn count(&mut self, row: &str, from: &str, zone: &Zone) -> Option<()> {
        let fields: Vec<&str> = row.splitn(COLUMNS.len(), '|').collect();
        let [
            time,
            name,
            exit,
            timed_out,
            nothing,
            files,
            seconds,
            usd,
            project,
        ] = fields[..]
        else {
            return None;
        };
        let second = moment(time).filter(|_| is_agent_name(name))?;
        if *zone.date(second) < *from {
            return None;
        }
        let run = Run {
            time: rfc3339(second, zone.offset(second)),
            agent: name.to_owned(),
            project: project.to_owned(),
            exit: whole_number(exit),
            timed_out: whole_number(timed_out) != 0,
            seconds: seconds.parse().unwrap_or(0.0),
        };
        let agent = self.agent(name);
        agent.add(&run);
        agent.wrote_nothing += i64::from(whole_number(nothing) != 0);
        agent.files_changed = agent.files_changed.wrapping_add(whole_number(files));
        agent.usd += usd.parse().unwrap_or(0.0);
        if run.is_failed() && self.failed.len() < MAX_FAILED {
            self.failed.push(run);
        }
        Some(())
    }

    fn agent(&mut self, name: &str) -> &mut AgentRuns {
        let at = self
            .agents
            .iter()
            .position(|a| a.agent == name)
            .unwrap_or_else(|| {
                self.agents.push(AgentRuns {
                    agent: name.to_owned(),
                    ..AgentRuns::default()
                });
                self.agents.len() - 1
            });
        &mut self.agents[at]
    }

    pub(crate) fn text(&self, days: i64) -> String {
        let span = span_text(days);
        if self.agents.is_empty() {
            return format!("No runs in the run log in the {span}.\n");
        }
        let mut out = String::new();
        let heads = [
            "RUNS", "FAILED", "TIMEOUT", "NO EDIT", "FILES", "AVERAGE", "LOGGED",
        ];
        write_columns(&mut out, &cell("AGENT", 14), &heads.map(str::to_owned));
        for a in &self.agents {
            let counts = [
                a.runs,
                a.failed,
                a.timed_out,
                a.wrote_nothing,
                a.files_changed,
            ];
            let [runs, failed, timed_out, nothing, files] = counts.map(|n| n.to_string());
            let average = format!("{}s", fixed(a.seconds / float(a.runs), 1));
            let cells = [
                runs,
                failed,
                timed_out,
                nothing,
                files,
                average,
                money(a.usd),
            ];
            write_columns(&mut out, &cell(&a.agent, 14), &cells);
        }
        if !self.failed.is_empty() {
            out.push_str("\nLatest runs that failed:\n");
        }
        self.failed.iter().for_each(|run| run.write_line(&mut out));
        let _ = writeln!(
            out,
            "\nFrom the run log, over the {span}. LOGGED is the cost the agent's launcher wrote down."
        );
        out
    }

    pub(crate) fn write_json(&self, j: &mut JsonText) {
        j.begin('{').name("agents").begin('[');
        for a in &self.agents {
            j.begin('{')
                .name("agent")
                .string(&a.agent)
                .name("runs")
                .plain(a.runs);
            j.name("failed")
                .plain(a.failed)
                .name("timed_out")
                .plain(a.timed_out);
            j.name("wrote_nothing").plain(a.wrote_nothing);
            j.name("files_changed").plain(a.files_changed);
            j.name("seconds")
                .float(a.seconds)
                .name("cost_usd")
                .float(a.usd)
                .end('}');
        }
        j.end(']').name("failed").begin('[');
        for run in &self.failed {
            j.begin('{')
                .name("time")
                .string(&run.time)
                .name("agent")
                .string(&run.agent);
            j.name("project")
                .string(&run.project)
                .name("exit")
                .plain(run.exit);
            j.name("timed_out")
                .plain(run.timed_out)
                .name("seconds")
                .float(run.seconds)
                .end('}');
        }
        j.end(']').end('}');
    }
}

fn write_columns(out: &mut String, agent: &str, cells: &[String; 7]) {
    let [runs, failed, timed_out, nothing, files, average, logged] = cells;
    let _ = write!(
        out,
        "{agent} {runs:>6} {failed:>7} {timed_out:>8} {nothing:>8} "
    );
    let _ = writeln!(out, "{files:>7} {average:>9} {logged:>10}");
}

impl AgentRuns {
    fn add(&mut self, run: &Run) {
        self.runs += 1;
        self.failed += i64::from(run.is_failed());
        self.timed_out += i64::from(run.timed_out);
        self.seconds += run.seconds;
    }
}

impl Run {
    fn is_failed(&self) -> bool {
        self.exit != 0 || self.timed_out
    }

    fn write_line(&self, out: &mut String) {
        let how = if self.timed_out {
            "timed out".to_owned()
        } else {
            format!("exit {}", self.exit)
        };
        let (time, agent) = (self.time[..16].replace('T', " "), cell(&self.agent, 14));
        let (seconds, project) = (fixed(self.seconds, 1), one_line(&self.project));
        let _ = writeln!(out, "  {time}  {agent} {how:<10} {seconds:>7}s  {project}");
    }
}
