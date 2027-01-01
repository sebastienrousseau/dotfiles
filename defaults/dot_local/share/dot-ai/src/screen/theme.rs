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
    /// Lines between the parts. They carry no meaning, so they may be faint.
    pub rule: Style,
    /// The ground of what stands out, and the ink on it: a message, a card,
    /// the composer.
    pub raised: Style,
    /// The colours of projects.
    projects: [Style; PROJECTS.len()],
}

/// The colours where no theme is applied: Apple's system colours, at 7:1.
const OURS: &str = include_str!("../colours/dot.env");
/// The colours of a Beonux, so that all of it is one picture.
pub const BEONUX: &str = include_str!("../colours/beonux.env");
/// The colours of projects. None is one that says how something went.
const PROJECTS: [&str; 3] = ["PROJECT1", "PROJECT2", "PROJECT3"];

type Rgb = (u8, u8, u8);

impl Theme {
    /// The theme for a dark or light terminal. `palette` is the text of
    /// `palette.env`, or "": the part of it that begins with the terminal's
    /// kind is used.
    #[must_use]
    pub fn new(dark: bool, palette: &str) -> Self {
        let (part, ours) = (part_of(palette, dark), part_of(OURS, dark));
        let shade = |key: &str| {
            let found = value(&part, key).or_else(|| value(&ours, key));
            found.unwrap_or(if dark { (255, 255, 255) } else { (0, 0, 0) })
        };
        let mut grounds = vec![shade("RAISED")];
        match value(&part, "BG") {
            Some(own) => grounds.push(own),
            None if dark => grounds.extend([(0, 0, 0), (0x1E, 0x1E, 0x2E), (0x28, 0x2A, 0x36)]),
            None => grounds.extend([(0xFF, 0xFF, 0xFF), (0xFD, 0xF6, 0xE3), (0xEF, 0xF1, 0xF5)]),
        }
        // Text on a ground of ours has an ink of ours: the terminal's own may
        // have changed with the desktop since the ground was chosen.
        let ground = shade("RAISED");
        let far = if dark { (255, 255, 255) } else { (0, 0, 0) };
        let on_ground = readable(value(&part, "FG").unwrap_or(far), &[ground], dark);
        let color = |(r, g, b): Rgb| Color::Rgb(r, g, b);
        let ink = |key| Style::new().foreground(color(readable(shade(key), &grounds, dark)));
        Self {
            text: Style::new(),
            muted: ink("QUIET"),
            rule: Style::new().foreground(color(shade("EDGE"))),
            strong: Style::new().bold(true),
            accent: ink("ACCENT"),
            good: ink("SUCCESS"),
            warning: ink("WARNING"),
            bad: ink("ERROR"),
            code: ink("ACCENT"),
            raised: Style::new()
                .background(color(ground))
                .foreground(color(on_ground)),
            projects: PROJECTS.map(|key| ink(key).bold(true)),
        }
    }

    /// The theme with `NO_COLOR`: weight alone.
    #[must_use]
    pub fn plain() -> Self {
        let (none, bold) = (Style::new(), Style::new().bold(true));
        Self {
            text: none,
            muted: none,
            rule: none,
            strong: bold,
            accent: bold,
            good: none,
            warning: bold,
            bad: bold,
            code: none,
            raised: none,
            projects: [none; PROJECTS.len()],
        }
    }

    /// Two letters for the project, in a colour that is always the same.
    #[must_use]
    pub fn badge(&self, project: &str, ground: Style) -> String {
        let words: Vec<&str> = project
            .split(|c: char| !c.is_alphanumeric())
            .filter(|w| !w.is_empty())
            .collect();
        let letters: String = match words[..] {
            [] => "··".to_owned(),
            [one] => one.chars().take(2).collect(),
            [first, second, ..] => first
                .chars()
                .take(1)
                .chain(second.chars().take(1))
                .collect(),
        };
        let sum = project
            .bytes()
            .fold(7_usize, |sum, b| sum * 31 % 9973 + usize::from(b));
        let style = self.projects[sum % self.projects.len()].inherit(ground);
        style.paint(&letters.to_uppercase())
    }
}

/// The contrast of two colours by WCAG 2: from 1 to 21.
fn contrast(a: Rgb, b: Rgb) -> f64 {
    let part = |c: u8| {
        let c = f64::from(c) / 255.0;
        if c <= 0.040_45 {
            c / 12.92
        } else {
            ((c + 0.055) / 1.055).powf(2.4)
        }
    };
    let light = |(r, g, b): Rgb| 0.2126 * part(r) + 0.7152 * part(g) + 0.0722 * part(b);
    let (a, b) = (light(a), light(b));
    (a.max(b) + 0.05) / (a.min(b) + 0.05)
}

/// `ink`, or the nearest to it on the way to white or black that can be read
/// on each of `grounds`: at 7:1, the AAA of WCAG 2.
fn readable(ink: Rgb, grounds: &[Rgb], dark: bool) -> Rgb {
    let toward = |c: u8, step: u16| {
        let far = if dark {
            255 - u16::from(c)
        } else {
            u16::from(c)
        };
        let by = u8::try_from(far * step / 50).unwrap_or(u8::MAX);
        if dark { c + by } else { c - by }
    };
    (0..=50)
        .map(|step| {
            (
                toward(ink.0, step),
                toward(ink.1, step),
                toward(ink.2, step),
            )
        })
        .find(|ink| grounds.iter().all(|ground| contrast(*ink, *ground) >= 7.0))
        .unwrap_or(if dark { (255, 255, 255) } else { (0, 0, 0) })
}

/// The lines of `palette` for a dark or light terminal: all of one that names
/// its kind once, or those from that kind on to the next.
fn part_of(palette: &str, dark: bool) -> Vec<&str> {
    let kind = |line: &str| line.strip_prefix("MODE=").map(|m| m.trim() == "dark");
    let lines: Vec<&str> = palette.lines().collect();
    let kinds: Vec<usize> = (0..lines.len())
        .filter(|i| kind(lines[*i]).is_some())
        .collect();
    let Some(at) = kinds.iter().position(|i| kind(lines[*i]) == Some(dark)) else {
        return Vec::new();
    };
    let from = if at == 0 { 0 } else { kinds[at] };
    let to = kinds.get(at + 1).copied().unwrap_or(lines.len());
    lines[from..to].to_vec()
}

/// The colour of `key` in the lines of a palette.
fn value(part: &[&str], key: &str) -> Option<Rgb> {
    let mut of_key = part
        .iter()
        .filter_map(|l| l.strip_prefix(key)?.strip_prefix('='));
    of_key.next().and_then(|v| rgb(v.trim()))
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
        let palette = "THEME=x\nMODE=dark\nBG=#000000\nRAISED=#111111\nACCENT=#c1c2c3\nERROR=red\n";
        let of = |r, g, b| Style::new().foreground(Color::Rgb(r, g, b));
        let ours = |dark| Theme::new(dark, "");
        assert_eq!(Theme::new(true, palette).accent, of(0xC1, 0xC2, 0xC3));
        assert_eq!(Theme::new(false, palette).accent, ours(false).accent);
        assert_eq!(
            Theme::new(true, palette).bad,
            of(0xFF, 0x9B, 0x99),
            "no colour, so ours, which can be read on this black"
        );
        assert_eq!(ours(true).accent, of(0xAE, 0xB1, 0xFF), "that of the file");
    }

    #[test]
    fn a_palette_may_hold_both_kinds() {
        let of = |r, g, b| Style::new().foreground(Color::Rgb(r, g, b));
        let (dark, light) = (Theme::new(true, BEONUX), Theme::new(false, BEONUX));
        assert_eq!(
            [dark.accent, dark.bad],
            [of(0xAC, 0xB2, 0xFF), of(0xFF, 0x8D, 0x80)]
        );
        assert_eq!(
            [light.accent, light.bad],
            [of(0x3E, 0x42, 0x9A), of(0x96, 0x1F, 0x17)]
        );
        assert_eq!(
            [dark.muted, light.muted],
            [of(0xB4, 0xB4, 0xCE), of(0x4A, 0x40, 0x3A)]
        );
        let ground = Style::new().background(Color::Rgb(0xFF, 0xFF, 0xFF));
        assert_eq!(light.raised, ground.foreground(Color::Rgb(0, 0, 0)));
        // A palette that names its kind late is still one palette.
        assert_eq!(
            Theme::new(true, "ACCENT=#f1f2f3\nMODE=dark").accent,
            of(0xF1, 0xF2, 0xF3)
        );
    }

    /// Each ink of the theme with the ground that is not the terminal's own.
    fn worst(theme: &Theme, ground: Rgb) -> f64 {
        let of = |style: Style, at: &str| {
            let painted = style.paint("x");
            let from = painted.find(at).map(|from| &painted[from + at.len()..]);
            let end = |c: char| !c.is_ascii_digit() && c != ';';
            let part = from.and_then(|p| p.split(end).next()).unwrap();
            let bytes: Vec<u8> = part.split(';').map(|n| n.parse().unwrap()).collect();
            (bytes[0], bytes[1], bytes[2])
        };
        let raised = of(theme.raised, "48;2;");
        let inks = [
            theme.muted,
            theme.accent,
            theme.good,
            theme.warning,
            theme.bad,
        ];
        let inks = inks.into_iter().chain(theme.projects);
        inks.map(|ink| contrast(of(ink, "38;2;"), raised).min(contrast(of(ink, "38;2;"), ground)))
            .fold(21.0, f64::min)
    }

    #[test]
    fn every_ink_can_be_read_whatever_the_palette_says() {
        for (dark, grounds) in [
            (true, [(0, 0, 0), (0x28, 0x2A, 0x36)]),
            (false, [(0xFF, 0xFF, 0xFF), (0xEF, 0xF1, 0xF5)]),
        ] {
            for ground in grounds {
                let found = worst(&Theme::new(dark, ""), ground);
                assert!(found >= 7.0, "our own on {ground:?}: {found}");
            }
        }
        for (dark, ground) in [(true, (0x0D, 0x0D, 0x15)), (false, (0xFB, 0xF8, 0xF3))] {
            let found = worst(&Theme::new(dark, BEONUX), ground);
            assert!(found >= 7.0, "Beonux on {ground:?}: {found}");
        }
        // The green of a block, which is at 2:1 as text on the theme's ground.
        let theme = "MODE=light\nBG=#e9f4fa\nSUCCESS=#34c759\nRAISED=#808080\n";
        assert_eq!(
            Theme::new(false, theme).good,
            Style::new().foreground(Color::Rgb(0, 0, 0))
        );
        let theme = theme.replace("RAISED=#808080", "RAISED=#dce5ea");
        let found = worst(&Theme::new(false, &theme), (0xE9, 0xF4, 0xFA));
        assert!((7.0..8.0).contains(&found), "{found}");
    }

    #[test]
    fn text_on_raised_ground_does_not_take_the_ink_of_the_terminal() {
        // The terminal may have turned dark since, and its ink white.
        for (dark, palette) in [(true, ""), (false, ""), (true, BEONUX), (false, BEONUX)] {
            let theme = Theme::new(dark, palette);
            for style in [theme.text, theme.strong] {
                let painted = style.inherit(theme.raised).paint("x");
                assert!(painted.contains("38;2;"), "no ink of ours: {painted:?}");
            }
        }
        let faint = Theme::new(false, "MODE=light\nFG=#eeeeee\nRAISED=#ffffff");
        assert!(
            worst_of(faint.raised) >= 7.0,
            "an ink too faint is made darker"
        );
    }

    /// The contrast of the ink and the ground of one style.
    fn worst_of(style: Style) -> f64 {
        let painted = style.paint("x");
        let numbers: Vec<u8> = painted
            .split(|c: char| !c.is_ascii_digit())
            .filter_map(|n| n.parse().ok())
            .collect();
        let after = |kind: u8| {
            let at = numbers.windows(2).position(|w| w == [kind, 2]).unwrap() + 2;
            (numbers[at], numbers[at + 1], numbers[at + 2])
        };
        contrast(after(38), after(48))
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

    #[test]
    fn a_project_has_the_same_colour_every_time() {
        let theme = Theme::new(true, "");
        for (project, letters, colour) in [("dotfiles", "DO", 2), ("shell", "SH", 1)] {
            let wanted = theme.projects[colour].paint(letters);
            assert_eq!(theme.badge(project, Style::new()), wanted);
        }
    }

    #[test]
    fn a_colour_has_six_digits() {
        assert_eq!(rgb("#0102ff"), Some((1, 2, 255)));
        for other in ["#12345", "#a\u{e9}bcd", "010203", "#01020g"] {
            assert_eq!(rgb(other), None, "{other}");
        }
    }
}
