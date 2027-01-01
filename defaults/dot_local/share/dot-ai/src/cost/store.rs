// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The cost index on disk: `cost-index.json`, in the format of the Go
//! program before this one, so that either can go on from the other's.

use super::ledger::{Last, Ledger, Row, Run, Source, Stamps};
use super::usage::{known, pass, read_tokens};
use crate::json_text::JsonText;
use crate::prices::Tokens;
use crate::reader::Reader;
use std::collections::BTreeMap;
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::Path;

const VERSION: i64 = 1;

/// Each file's ledger, by the file's path.
pub(crate) type Ledgers = BTreeMap<String, Ledger>;

/// The ledgers in the text of an index; `None` when it is not whole, or is of
/// another version: then every file is read again.
pub(crate) fn parse(text: &[u8]) -> Option<Ledgers> {
    let (mut version, mut files) = (0, Ledgers::new());
    let whole = Reader::document(text, |r, name| match known(name, &["version", "files"]) {
        "version" => r.integer_into(&mut version),
        "files" => r
            .members(|r, path| read_file(r, path, &mut files))
            .map(|_| ()),
        _ => pass(r),
    });
    (whole && version == VERSION).then_some(files)
}

fn read_file(r: &mut Reader<'_>, path: &str, files: &mut Ledgers) -> Option<()> {
    let (mut ledger, mut partial) = (Ledger::new(Source::Gateway), String::new());
    let (mut size, mut offset) = (0, 0);
    let mut is_known = false;
    r.members(|r, name| {
        match known(name, &FILE) {
            "agent" => {
                let source = Source::named(&r.string()?);
                is_known = source.is_some();
                ledger.source = source.unwrap_or(ledger.source);
            }
            "size" => r.integer_into(&mut size)?,
            "offset" => r.integer_into(&mut offset)?,
            "partial" => r.string_into(&mut partial)?,
            other => read_counts(r, other, &mut ledger)?,
        }
        Some(())
    })?;
    ledger.size = u64::try_from(size).unwrap_or(0);
    if let Some(offset) = whole_lines(offset, &partial).filter(|_| is_known) {
        ledger.offset = offset;
        files.insert(path.to_owned(), ledger);
    }
    Some(())
}

/// Where the last whole line ends. The Go program kept the beginning of an
/// unfinished line; here it is read again. When that beginning was not kept
/// byte for byte, there is no telling: `None`, and the file is read anew.
fn whole_lines(offset: i64, partial: &str) -> Option<u64> {
    if partial.contains(char::REPLACEMENT_CHARACTER) {
        return None;
    }
    let partial = u64::try_from(partial.len()).ok()?;
    u64::try_from(offset).ok()?.checked_sub(partial)
}

const FILE: [&str; 12] = [
    "agent",
    "size",
    "offset",
    "partial",
    "session",
    "last",
    "model",
    "totals",
    "rows",
    "stamps",
    "state",
    "last_time",
];

fn read_counts(r: &mut Reader<'_>, name: &str, ledger: &mut Ledger) -> Option<()> {
    match name {
        "session" => r.string_into(&mut ledger.session),
        "last" => read_last(r, &mut ledger.last),
        "model" => r.string_into(&mut ledger.model),
        "totals" => read_tokens(r, &mut ledger.totals),
        "rows" => r
            .members(|r, key| read_row(r, key, &mut ledger.rows))
            .map(|_| ()),
        "stamps" => r.skip().map(|array| ledger.stamps = Stamps::stored(array)),
        "state" => read_run(r, &mut ledger.run),
        "last_time" => r.string_into(&mut ledger.last_time),
        _ => pass(r),
    }
}

fn read_last(r: &mut Reader<'_>, last: &mut Last) -> Option<()> {
    r.members(|r, name| {
        match known(name, &["id", "key", "tokens", "usd", "unpriced"]) {
            "id" => r.string_into(&mut last.id)?,
            "key" => r.string_into(&mut last.key)?,
            "tokens" => read_tokens(r, &mut last.tokens)?,
            "usd" => _ = r.float_into(&mut last.usd)?,
            "unpriced" => r.integer_into(&mut last.unpriced)?,
            _ => pass(r)?,
        }
        Some(())
    })
    .map(|_| ())
}

fn read_row(r: &mut Reader<'_>, key: &str, rows: &mut BTreeMap<String, Row>) -> Option<()> {
    let mut row = Row::default();
    r.members(|r, name| {
        match known(
            name,
            &["day", "model", "requests", "tokens", "usd", "unpriced"],
        ) {
            "day" => r.string_into(&mut row.day)?,
            "model" => r.string_into(&mut row.model)?,
            "requests" => r.integer_into(&mut row.requests)?,
            "tokens" => read_tokens(r, &mut row.tokens)?,
            "usd" => _ = r.float_into(&mut row.usd)?,
            "unpriced" => r.integer_into(&mut row.unpriced)?,
            _ => pass(r)?,
        }
        Some(())
    })?;
    rows.insert(key.to_owned(), row);
    Some(())
}

fn read_run(r: &mut Reader<'_>, to: &mut Option<Run>) -> Option<()> {
    let mut run = Run::default();
    let there = r.members(|r, name| match known(name, &["start", "day", "models"]) {
        "start" => r.integer_into(&mut run.start),
        "day" => r.string_into(&mut run.day),
        "models" => r
            .members(|r, model| {
                r.float_into(run.models.entry(model.to_owned()).or_default())
                    .map(|_| ())
            })
            .map(|_| ()),
        _ => pass(r),
    })?;
    *to = there.then_some(run);
    Some(())
}

/// The text of an index; an error is a number JSON cannot hold.
pub(crate) fn text_of(ledgers: &Ledgers) -> Result<String, f64> {
    let mut j = JsonText::default();
    j.begin('{')
        .name("version")
        .plain(VERSION)
        .name("files")
        .begin('{');
    for (path, ledger) in ledgers {
        j.name(path);
        write_file(&mut j, ledger);
    }
    j.end('}').end('}');
    j.finish()
}

fn write_file(j: &mut JsonText, ledger: &Ledger) {
    j.begin('{').name("agent").string(ledger.source.name());
    j.name("session").string(&ledger.session);
    j.name("size")
        .plain(ledger.size)
        .name("offset")
        .plain(ledger.offset);
    j.name("partial").string("").name("last");
    let last = &ledger.last;
    j.begin('{')
        .name("id")
        .string(&last.id)
        .name("key")
        .string(&last.key);
    write_cost(j, &last.tokens, last.usd, last.unpriced);
    j.end('}')
        .name("model")
        .string(&ledger.model)
        .name("totals");
    write_tokens(j, &ledger.totals);
    j.name("rows").begin('{');
    for (key, row) in &ledger.rows {
        j.name(key)
            .begin('{')
            .name("day")
            .string(&row.day)
            .name("model")
            .string(&row.model);
        j.name("requests").plain(row.requests);
        write_cost(j, &row.tokens, row.usd, row.unpriced);
        j.end('}');
    }
    j.end('}');
    write_claude(j, ledger);
    j.end('}');
}

/// What only a Claude transcript has.
fn write_claude(j: &mut JsonText, ledger: &Ledger) {
    if let Some(array) = ledger.stamps.as_stored() {
        j.name("stamps").plain(array);
    } else if !ledger.stamps.list().is_empty() {
        j.name("stamps").begin('[');
        for stamp in ledger.stamps.list().iter() {
            j.begin('{').name("t").plain(stamp.second);
            j.name("m")
                .string(&stamp.model)
                .name("usd")
                .float(stamp.usd)
                .end('}');
        }
        j.end(']');
    }
    if let Some(run) = &ledger.run {
        j.name("state")
            .begin('{')
            .name("start")
            .plain(run.start)
            .name("day")
            .string(&run.day);
        j.name("models").begin('{');
        for (model, usd) in &run.models {
            j.name(model).float(*usd);
        }
        j.end('}').end('}');
    }
    if !ledger.last_time.is_empty() {
        j.name("last_time").string(&ledger.last_time);
    }
}

fn write_cost(j: &mut JsonText, tokens: &Tokens, usd: f64, unpriced: i64) {
    j.name("tokens");
    write_tokens(j, tokens);
    j.name("usd").float(usd).name("unpriced").plain(unpriced);
}

fn write_tokens(j: &mut JsonText, tokens: &Tokens) {
    j.begin('{').name("input").plain(tokens.input);
    j.name("cache_write_5m").plain(tokens.cache_write_5m);
    j.name("cache_write_1h").plain(tokens.cache_write_1h);
    j.name("cache_read").plain(tokens.cache_read);
    j.name("output").plain(tokens.output).end('}');
}

/// Writes the index for its owner alone, and whole or not at all: another
/// name first, one no other run uses.
pub(crate) fn save(path: &Path, ledgers: &Ledgers) -> io::Result<()> {
    let text = text_of(ledgers).map_err(|n| io::Error::other(format!("no JSON for {n}")))?;
    if let Some(folder) = path.parent() {
        DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(folder)?;
    }
    let draft = path.with_extension(format!("json.{}.tmp", std::process::id()));
    let mut options = OpenOptions::new();
    let file = options
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&draft);
    file.and_then(|mut f| f.write_all(text.as_bytes()))
        .and_then(|()| fs::rename(&draft, path))
        .inspect_err(|_| _ = fs::remove_file(&draft))
}

/// Reads bytes as an index and writes what they hold.
#[cfg(any(test, fuzzing))]
#[must_use]
pub fn rewrite_index(text: &[u8]) -> Option<String> {
    text_of(&parse(text)?).ok()
}

#[cfg(test)]
#[path = "store_tests.rs"]
mod tests;
