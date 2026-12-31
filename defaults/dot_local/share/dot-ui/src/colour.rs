// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Colours from `#rgb` and `#rrggbb`, and the nearest one a terminal with
//! fewer colours has.

use crate::hsluv::{distance, linear};
use crate::terminal::Profile;
use petitcarnets::style;

/// A colour, its red, green and blue from 0 to 1.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Colour([f64; 3]);

/// The six levels of a channel in the 256 colours.
const LEVELS: [u8; 6] = [0x00, 0x5F, 0x87, 0xAF, 0xD7, 0xFF];

/// From which value on a channel is nearest to each level but the first.
const STEPS: [f64; 5] = [48.0, 115.0, 155.0, 195.0, 235.0];

/// The first grey of the 256 colours, 232, the only one ever nearer than the
/// others: the Go program knew no other, and the greys of a theme look as they
/// did.
const DARKEST_GREY: (u8, [u8; 3]) = (232, [8; 3]);

/// The 16 colours, as a terminal has them before its theme changes them.
const SIXTEEN: [[u8; 3]; 16] = [
    [0x00, 0x00, 0x00],
    [0x80, 0x00, 0x00],
    [0x00, 0x80, 0x00],
    [0x80, 0x80, 0x00],
    [0x00, 0x00, 0x80],
    [0x80, 0x00, 0x80],
    [0x00, 0x80, 0x80],
    [0xC0, 0xC0, 0xC0],
    [0x80, 0x80, 0x80],
    [0xFF, 0x00, 0x00],
    [0x00, 0xFF, 0x00],
    [0xFF, 0xFF, 0x00],
    [0x00, 0x00, 0xFF],
    [0xFF, 0x00, 0xFF],
    [0x00, 0xFF, 0xFF],
    [0xFF, 0xFF, 0xFF],
];

impl Colour {
    /// The colour of these bytes.
    #[must_use]
    pub fn new(channels: [u8; 3]) -> Self {
        Self(channels.map(|c| f64::from(c) * (1.0 / 255.0)))
    }

    /// The colour `#rgb` or `#rrggbb` names; `None` for anything else.
    ///
    /// ```
    /// use dot_ui::colour::Colour;
    ///
    /// assert!(Colour::parse("#1a7f7a").is_some());
    /// assert!(Colour::parse("teal").is_none());
    /// ```
    #[must_use]
    pub fn parse(hex: &str) -> Option<Self> {
        let digits: Vec<f64> = hex
            .strip_prefix('#')?
            .chars()
            .map(|c| c.to_digit(16).map(f64::from))
            .collect::<Option<_>>()?;
        match digits[..] {
            [r, g, b] => Some(Self([r, g, b].map(|c| c * (1.0 / 15.0)))),
            [r1, r2, g1, g2, b1, b2] => Some(Self(
                [(r1, r2), (g1, g2), (b1, b2)].map(|(a, b)| (a * 16.0 + b) * (1.0 / 255.0)),
            )),
            _ => None,
        }
    }

    /// The relative luminance of WCAG 2, 0 for black and 1 for white.
    #[must_use]
    pub fn luminance(self) -> f64 {
        let [r, g, b] = self.0.map(linear);
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// How far apart two colours are for the eye, by WCAG 2: from 1 to 21.
    #[must_use]
    pub fn contrast(self, other: Self) -> f64 {
        let (a, b) = (self.luminance(), other.luminance());
        (a.max(b) + 0.05) / (a.min(b) + 0.05)
    }

    /// This colour, or the nearest to it on the way to white or black that can
    /// be read on each of `grounds`: at 7:1, the AAA of WCAG 2. Where none can,
    /// white or black.
    #[must_use]
    pub fn readable_on(self, grounds: &[Self]) -> Self {
        let is_dark = grounds.iter().all(|g| g.luminance() < 0.18);
        let end = if is_dark { 1.0 } else { 0.0 };
        let mixed = |step: u8| Self(self.0.map(|c| c + (end - c) * f64::from(step) / 50.0));
        (0..50)
            .map(mixed)
            .find(|ink| grounds.iter().all(|g| ink.contrast(*g) >= 7.0))
            .unwrap_or(Self([end; 3]))
    }

    /// The nearest colour a terminal of this profile shows, if any.
    #[must_use]
    pub fn nearest(self, profile: Profile) -> Option<style::Color> {
        match profile {
            Profile::Plain => None,
            Profile::Ansi => Some(style::Color::Ansi(self.nearest_of_16())),
            Profile::Ansi256 => Some(style::Color::Palette(self.nearest_of_256().0)),
            Profile::TrueColour => {
                let [r, g, b] = self.0.map(|c| whole(c * 255.0 + 0.5));
                Some(style::Color::Rgb(r, g, b))
            }
        }
    }

    /// The nearest of the 256 colours and what it looks like.
    fn nearest_of_256(self) -> (u8, Self) {
        let level = |c: f64| STEPS.iter().filter(|s| c * 255.0 >= **s).count();
        let [r, g, b] = self.0.map(level);
        let in_cube = Self::new([LEVELS[r], LEVELS[g], LEVELS[b]]);
        let grey = Self::new(DARKEST_GREY.1);
        if distance(self.0, in_cube.0) <= distance(self.0, grey.0) {
            let index = u8::try_from(16 + 36 * r + 6 * g + b).unwrap_or(u8::MAX);
            (index, in_cube)
        } else {
            (DARKEST_GREY.0, grey)
        }
    }

    /// The nearest of the 16 colours to the nearest of the 256.
    fn nearest_of_16(self) -> u8 {
        let from = self.nearest_of_256().1;
        let far = |n: u8| distance(from.0, Self::new(SIXTEEN[usize::from(n)]).0);
        (0..16)
            .min_by(|a, b| far(*a).total_cmp(&far(*b)))
            .unwrap_or_default()
    }
}

/// `v` without its fraction, from 0 to 255.
fn whole(v: f64) -> u8 {
    (1..=u8::MAX)
        .rev()
        .find(|n| f64::from(*n) <= v)
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use petitcarnets::style::Color;

    #[test]
    fn only_three_or_six_hex_digits_are_a_colour() {
        for hex in ["#abc", "#ABCDEF", "#1a2b3c"] {
            assert!(Colour::parse(hex).is_some(), "{hex}");
        }
        for hex in [
            "", "abc", "#ab", "#abcd", "#abcdefg", "#ggg", " #abc", "#abc\n", "#+12", "#é12",
        ] {
            assert_eq!(Colour::parse(hex), None, "{hex:?}");
        }
    }

    #[test]
    fn a_short_colour_is_its_doubled_long_one() {
        let shown = |hex: &str| Colour::parse(hex).unwrap().nearest(Profile::TrueColour);
        assert_eq!(shown("#fa0"), shown("#ffaa00"));
        assert_eq!(shown("#ffaa00"), Some(Color::Rgb(255, 170, 0)));
    }

    #[test]
    fn a_colour_comes_down_to_what_the_terminal_has() {
        let shown = |hex: &str, p| Colour::parse(hex).unwrap().nearest(p);
        assert_eq!(
            shown("#ff0000", Profile::Ansi256),
            Some(Color::Palette(196))
        );
        assert_eq!(
            shown("#080808", Profile::Ansi256),
            Some(Color::Palette(232))
        );
        assert_eq!(
            shown("#7d7d92", Profile::Ansi256),
            Some(Color::Palette(102))
        );
        assert_eq!(shown("#ff0000", Profile::Ansi), Some(Color::Ansi(9)));
        assert_eq!(shown("#ff0000", Profile::Plain), None);
    }

    #[test]
    fn white_is_21_times_as_bright_as_black() {
        let (black, white) = (Colour::new([0; 3]), Colour::new([255; 3]));
        let contrast = (white.luminance() + 0.05) / (black.luminance() + 0.05);
        assert!((contrast - 21.0).abs() < 0.01, "{contrast}");
    }
}
