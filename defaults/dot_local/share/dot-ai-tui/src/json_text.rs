// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! JSON written member by member, byte for byte as Go writes it, so that what
//! reads the cost index and the reports sees no change.

use std::fmt::Write;

/// A JSON text that grows. The commas are put where they belong.
#[derive(Debug, Default)]
pub struct JsonText {
    text: String,
    /// Whether a number had no value in JSON: the text is then not to be used.
    broken: Option<f64>,
}

impl JsonText {
    /// The text, or the number that JSON cannot hold (infinite, or none).
    ///
    /// # Errors
    ///
    /// The number that JSON cannot hold.
    pub fn finish(self) -> Result<String, f64> {
        self.broken.map_or(Ok(self.text), Err)
    }

    fn separate(&mut self) {
        if !self.text.is_empty() && !self.text.ends_with(['{', '[', ':']) {
            self.text.push(',');
        }
    }

    /// The name of a member; its value comes next.
    pub fn name(&mut self, name: &str) -> &mut Self {
        self.separate();
        push_json_string(&mut self.text, name);
        self.text.push(':');
        self
    }

    /// Begins an object (`{`) or an array (`[`).
    pub fn begin(&mut self, bracket: char) -> &mut Self {
        self.separate();
        self.text.push(bracket);
        self
    }

    /// Ends an object (`}`) or an array (`]`).
    pub fn end(&mut self, bracket: char) -> &mut Self {
        self.text.push(bracket);
        self
    }

    /// A string, as an item or behind its name.
    pub fn string(&mut self, value: &str) -> &mut Self {
        self.separate();
        push_json_string(&mut self.text, value);
        self
    }

    /// A whole number, `true` or `false`.
    pub fn plain(&mut self, value: impl std::fmt::Display) -> &mut Self {
        self.separate();
        self.text.push_str(&value.to_string());
        self
    }

    /// A number.
    pub fn float(&mut self, value: f64) -> &mut Self {
        self.separate();
        if value.is_finite() {
            push_json_float(&mut self.text, value);
        } else {
            self.broken = Some(value);
        }
        self
    }
}

/// Appends `text` as a JSON string.
fn push_json_string(out: &mut String, text: &str) {
    out.push('"');
    let mut from = 0;
    for (at, c) in text.char_indices() {
        let Some(escape) = json_escape(c) else {
            continue;
        };
        out.push_str(&text[from..at]);
        out.push_str(&escape);
        from = at + c.len_utf8();
    }
    out.push_str(&text[from..]);
    out.push('"');
}

/// The escape of a character that Go does not write as it is.
fn json_escape(c: char) -> Option<String> {
    Some(match c {
        '"' => "\\\"".to_owned(),
        '\\' => "\\\\".to_owned(),
        '\u{8}' => "\\b".to_owned(),
        '\u{c}' => "\\f".to_owned(),
        '\n' => "\\n".to_owned(),
        '\r' => "\\r".to_owned(),
        '\t' => "\\t".to_owned(),
        '\0'..='\u{1f}' | '<' | '>' | '&' | '\u{2028}' | '\u{2029}' => {
            format!("\\u{:04x}", u32::from(c))
        }
        _ => return None,
    })
}

/// Appends a number: the fewest digits that read back as the same one, with
/// an exponent when it is very small or very large.
fn push_json_float(out: &mut String, n: f64) {
    let size = n.abs();
    if size != 0.0 && size < 1e-6 {
        let _ = write!(out, "{n:e}");
    } else if size >= 1e21 {
        out.push_str(&format!("{n:e}").replace('e', "e+"));
    } else {
        out.push_str(&n.to_string());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn commas_stand_between_members_and_items_only() {
        let mut j = JsonText::default();
        j.begin('{')
            .name("a")
            .begin('[')
            .string("x:")
            .string("{")
            .plain(1)
            .end(']');
        j.name("b")
            .begin('{')
            .end('}')
            .name("c")
            .plain(true)
            .name("d")
            .float(0.5)
            .end('}');
        assert_eq!(
            j.finish().unwrap(),
            r#"{"a":["x:","{",1],"b":{},"c":true,"d":0.5}"#
        );
    }

    #[test]
    fn a_number_json_cannot_hold_is_reported() {
        let mut j = JsonText::default();
        j.begin('[').float(f64::INFINITY).float(1.0).end(']');
        assert_eq!(j.finish(), Err(f64::INFINITY));
    }

    #[test]
    fn json_is_written_as_go_writes_it() {
        let mut out = String::new();
        push_json_string(
            &mut out,
            "a\"\\\u{8}\u{c}\n\r\t\u{1}\u{7f}<>&\u{2028}\u{2029}é",
        );
        assert_eq!(
            out,
            "\"a\\\"\\\\\\b\\f\\n\\r\\t\\u0001\u{7f}\\u003c\\u003e\\u0026\\u2028\\u2029é\""
        );
        for (n, want) in [
            (0.0, "0"),
            (14.0, "14"),
            (0.1 + 0.2, "0.30000000000000004"),
            (1e-6, "0.000001"),
            (1.5e-7, "1.5e-7"),
            (1e20, "100000000000000000000"),
            (1e21, "1e+21"),
            (-2.5e300, "-2.5e+300"),
        ] {
            let mut out = String::new();
            push_json_float(&mut out, n);
            assert_eq!(out, want);
        }
    }
}
