// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The colours. Text keeps the terminal's own; the rest comes from the theme
//! `dot theme` applied (`palette.env`), or from a pair fixed here, one for
//! light and one for dark terminals.

use petitcarnets::style::{Color, Style};

/// The styles of every part.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Theme {
    /// The terminal's own text.
    pub text: Style,
    /// What is of less weight.
    pub muted: Style,
    /// What matters now: a title, a choice.
    pub strong: Style,
    /// The selection, links, and the cursor's place.
    pub accent: Style,
    /// Done, added.
    pub good: Style,
    /// It waits for the person.
    pub warning: Style,
    /// Failed, removed.
    pub bad: Style,
    /// Code.
    pub code: Style,
    /// The ground of what stands out: a message, a card, the composer.
    pub raised: Style,
}

/// Each colour: its name in `palette.env`, and the fixed pair for light and
/// dark. Those of dot-ui, whose tests hold them to a contrast of 4.5:1.
const ACCENT: Named = Named("ACCENT", (0x6A, 0x3F, 0xE8), (0xA5, 0x8B, 0xFA));
const GOOD: Named = Named("SUCCESS", (0x15, 0x70, 0x2C), (0x56, 0xD3, 0x64));
const WARNING: Named = Named("WARNING", (0x8A, 0x5A, 0x00), (0xF2, 0xC1, 0x4E));
const BAD: Named = Named("ERROR", (0xB4, 0x23, 0x18), (0xFF, 0x7B, 0x7B));
const MUTED: Named = Named("", (0x5A, 0x5A, 0x75), (0xA0, 0xA0, 0xBC));
const RAISED: Named = Named("", (0xEC, 0xEA, 0xF4), (0x2A, 0x2A, 0x36));

type Rgb = (u8, u8, u8);

struct Named(&'static str, Rgb, Rgb);

impl Theme {
    /// The theme for a dark or light terminal. `palette` is the text of
    /// `palette.env`, or "": it is used where it is of the terminal's kind.
    #[must_use]
    pub fn new(dark: bool, palette: &str) -> Self {
        let value = |key: &str| {
            let line = palette
                .lines()
                .find_map(|l| l.strip_prefix(key)?.strip_prefix('='));
            line.map(str::trim)
        };
        let suits = value("MODE").is_some_and(|mode| (mode == "dark") == dark);
        let color = |Named(key, on_light, on_dark): Named| {
            let themed = if suits && !key.is_empty() {
                value(key).and_then(rgb)
            } else {
                None
            };
            let (r, g, b) = themed.unwrap_or(if dark { on_dark } else { on_light });
            Color::Rgb(r, g, b)
        };
        let ink = |named| Style::new().foreground(color(named));
        Self {
            text: Style::new(),
            muted: ink(MUTED),
            strong: Style::new().bold(true),
            accent: ink(ACCENT),
            good: ink(GOOD),
            warning: ink(WARNING),
            bad: ink(BAD),
            code: ink(ACCENT),
            raised: Style::new().background(color(RAISED)),
        }
    }

    /// The theme with `NO_COLOR`: weight alone.
    #[must_use]
    pub fn plain() -> Self {
        let (none, bold) = (Style::new(), Style::new().bold(true));
        Self {
            text: none,
            muted: none,
            strong: bold,
            accent: bold,
            good: none,
            warning: bold,
            bad: bold,
            code: none,
            raised: none,
        }
    }
}

fn rgb(hex: &str) -> Option<Rgb> {
    let hex = hex
        .strip_prefix('#')
        .filter(|h| h.len() == 6 && h.is_ascii())?;
    let part = |at: usize| u8::from_str_radix(&hex[at..at + 2], 16).ok();
    Some((part(0)?, part(2)?, part(4)?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_palette_is_used_only_on_a_terminal_of_its_kind() {
        let palette = "THEME=x\nMODE=dark\nACCENT=#010203\nERROR=red\n";
        let of = |r, g, b| Style::new().foreground(Color::Rgb(r, g, b));
        assert_eq!(Theme::new(true, palette).accent, of(1, 2, 3));
        assert_eq!(Theme::new(false, palette).accent, of(0x6A, 0x3F, 0xE8));
        assert_eq!(
            Theme::new(true, palette).bad,
            of(0xFF, 0x7B, 0x7B),
            "no colour, so ours"
        );
        assert_eq!(Theme::new(true, "").accent, of(0xA5, 0x8B, 0xFA));
    }

    #[test]
    fn text_on_the_raised_ground_can_be_read() {
        let light = |(r, g, b): Rgb| {
            let part = |c: u8| {
                let c = f64::from(c) / 255.0;
                if c <= 0.040_45 {
                    c / 12.92
                } else {
                    ((c + 0.055) / 1.055).powf(2.4)
                }
            };
            0.2126 * part(r) + 0.7152 * part(g) + 0.0722 * part(b)
        };
        let ratio = |a, b| {
            let (a, b) = (light(a), light(b));
            (a.max(b) + 0.05) / (a.min(b) + 0.05)
        };
        for Named(name, on_light, on_dark) in [ACCENT, GOOD, WARNING, BAD, MUTED] {
            assert!(ratio(on_light, RAISED.1) >= 4.5, "{name} on light");
            assert!(ratio(on_dark, RAISED.2) >= 4.5, "{name} on dark");
        }
    }

    #[test]
    fn without_colour_nothing_is_coloured() {
        let t = Theme::plain();
        for style in [
            t.text, t.muted, t.accent, t.good, t.warning, t.bad, t.code, t.raised,
        ] {
            assert!(!style.paint("x").contains("38;2") && !style.paint("x").contains("48;2"));
        }
    }
}
