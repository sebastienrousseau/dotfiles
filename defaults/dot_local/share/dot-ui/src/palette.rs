// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The colours of what is drawn.
//!
//! Text and labels keep the terminal's own foreground, the one colour sure to
//! suit its background. The others come from the active theme through the
//! `DOT_UI_*` variables, which `lib/dot/ui.sh` exports from
//! `~/.config/dotfiles/palette.env`. Where one is not set or no colour, and
//! where the terminal is light while the theme is dark or the reverse (an ssh
//! session, a terminal that has no theme of ours), a fixed pair is used: one
//! colour for light backgrounds, one for dark ones, each at 4.5:1 or better.

use crate::colour::Colour;
use crate::terminal::Profile;
use petitcarnets::style::Style;
use petitcarnets::{Environment, Rgb};

/// Whether a background is dark or light.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Background {
    /// Dark: light text reads on it.
    Dark,
    /// Light: dark text reads on it.
    Light,
}

impl Background {
    /// Which of the two `colour` is, by its lightness in HSL.
    #[must_use]
    pub fn of(colour: Rgb) -> Self {
        let channels = [colour.r, colour.g, colour.b].map(u16::from);
        let (least, most) = channels
            .iter()
            .fold((255, 0), |(least, most), c| (least.min(*c), most.max(*c)));
        if least + most < 255 {
            Self::Dark
        } else {
            Self::Light
        }
    }
}

/// A fixed colour for a light background and one for a dark one.
type Pair = [[u8; 3]; 2];

const ACCENT: Pair = [[0x6A, 0x3F, 0xE8], [0xA5, 0x8B, 0xFA]];
const SUCCESS: Pair = [[0x15, 0x70, 0x2C], [0x56, 0xD3, 0x64]];
const WARNING: Pair = [[0x8A, 0x5A, 0x00], [0xF2, 0xC1, 0x4E]];
const ERROR: Pair = [[0xB4, 0x23, 0x18], [0xFF, 0x7B, 0x7B]];
const INFO: Pair = [[0x5A, 0x5A, 0x75], [0xA0, 0xA0, 0xBC]];
/// One colour, which reads on both.
const BORDER: [u8; 3] = [0x7D, 0x7D, 0x92];

/// The colours in use.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Palette {
    /// The title, the spinner and the prompt.
    pub accent: Colour,
    /// What went well.
    pub success: Colour,
    /// What needs a look.
    pub warning: Colour,
    /// What failed.
    pub error: Colour,
    /// Details.
    pub info: Colour,
    /// Borders, and what is left of the progress bar.
    pub border: Colour,
}

impl Palette {
    /// The theme's colours, or the fixed ones where it has none for this
    /// background.
    #[must_use]
    pub fn load(environment: &Environment, background: Background) -> Self {
        let has_theme = suits(environment, background);
        let colour = |name: &str, [light, dark]: Pair| {
            let themed = has_theme.then(|| Colour::parse(environment.var(name)));
            themed.flatten().unwrap_or_else(|| {
                Colour::new(match background {
                    Background::Dark => dark,
                    Background::Light => light,
                })
            })
        };
        Self {
            accent: colour("DOT_UI_ACCENT", ACCENT),
            success: colour("DOT_UI_SUCCESS", SUCCESS),
            warning: colour("DOT_UI_WARNING", WARNING),
            error: colour("DOT_UI_ERROR", ERROR),
            info: colour("DOT_UI_INFO", INFO),
            border: colour("DOT_UI_BORDER", [BORDER; 2]),
        }
    }

    /// The colours of a table, whatever the background is: its border is the
    /// theme's, or else the fixed one, which reads on light and dark.
    #[must_use]
    pub fn for_table(environment: &Environment) -> Self {
        let border = Colour::parse(environment.var("DOT_UI_BORDER"));
        Self {
            border: border.unwrap_or_else(|| Colour::new(BORDER)),
            ..Self::load(environment, Background::Dark)
        }
    }
}

/// Whether the theme is for such a background. One that does not say, and a
/// terminal that cannot (inside tmux or screen), is taken to suit.
fn suits(environment: &Environment, background: Background) -> bool {
    let term = environment.var("TERM");
    let Some(theme) = Colour::parse(environment.var("DOT_UI_BG")) else {
        return true;
    };
    let is_dark = theme.luminance() < 0.18;
    term.starts_with("tmux")
        || term.starts_with("screen")
        || is_dark == (background == Background::Dark)
}

/// Text in `colour`, or plain where the profile has none.
#[must_use]
fn foreground(colour: Colour, profile: Profile) -> Style {
    colour
        .nearest(profile)
        .map_or_else(Style::new, |c| Style::new().foreground(c))
}

/// The styles of what is drawn, for one palette and one kind of terminal. The
/// default ones are for a terminal without colours: plain.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Styles {
    /// The title: the terminal's background on the accent.
    pub logo: Style,
    /// The spaces beside the title.
    pub logo_edge: Style,
    /// The spinner, the prompt and the full part of the progress bar.
    pub accent: Style,
    /// What went well.
    pub success: Style,
    /// What needs a look.
    pub warning: Style,
    /// What failed.
    pub error: Style,
    /// Details.
    pub detail: Style,
    /// The rest of the progress bar.
    pub border: Style,
    /// The chosen row.
    pub strong: Style,
}

impl Styles {
    /// The styles of `palette` where `profile` is shown.
    #[must_use]
    pub fn new(palette: &Palette, profile: Profile) -> Self {
        // Without colours there is no bold either: plain is plain.
        let shows_any = profile != Profile::Plain;
        let accent = foreground(palette.accent, profile);
        let strong = |colour| foreground(colour, profile).bold(shows_any);
        Self {
            logo: accent.bold(shows_any).reverse(shows_any),
            logo_edge: accent.reverse(shows_any),
            accent,
            success: strong(palette.success),
            warning: strong(palette.warning),
            error: strong(palette.error),
            detail: foreground(palette.info, profile),
            border: foreground(palette.border, profile),
            strong: Style::new().bold(shows_any),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use Background::{Dark, Light};

    fn environment(variables: &[(&str, &str)]) -> Environment {
        variables.iter().copied().collect()
    }

    fn contrast(a: Colour, b: Colour) -> f64 {
        let (a, b) = (a.luminance(), b.luminance());
        (a.max(b) + 0.05) / (a.min(b) + 0.05)
    }

    /// The fields in the order of [`Palette`].
    fn fields(p: &Palette) -> [Colour; 6] {
        [p.accent, p.success, p.warning, p.error, p.info, p.border]
    }

    const NAMES: [&str; 6] = [
        "DOT_UI_ACCENT",
        "DOT_UI_SUCCESS",
        "DOT_UI_WARNING",
        "DOT_UI_ERROR",
        "DOT_UI_INFO",
        "DOT_UI_BORDER",
    ];

    /// What is read is at 4.5:1 or better on the backgrounds people use; the
    /// border, which is no text, at 3:1.
    #[test]
    fn the_fixed_colours_read_on_light_and_dark_backgrounds() {
        for (kind, backgrounds) in [
            (Light, ["#FFFFFF", "#EFF1F5", "#FDF6E3"]),
            (Dark, ["#000000", "#1E1E2E", "#282A36"]),
        ] {
            let fixed = Palette::load(&Environment::default(), kind);
            for (name, colour) in NAMES.iter().zip(fields(&fixed)) {
                let least = if *name == "DOT_UI_BORDER" { 3.0 } else { 4.5 };
                for background in backgrounds {
                    let got = contrast(colour, Colour::parse(background).unwrap());
                    assert!(got >= least, "{name} on {background}: {got:.2}");
                }
            }
        }
    }

    #[test]
    fn each_variable_sets_its_own_colour() {
        let values = ["#111", "#222", "#333", "#444", "#555", "#666"];
        let pairs: Vec<(&str, &str)> = NAMES.into_iter().zip(values).collect();
        let themed = Palette::load(&environment(&pairs), Dark);
        for (got, want) in fields(&themed).into_iter().zip(values) {
            assert_eq!(Some(got), Colour::parse(want));
        }
    }

    #[test]
    fn a_variable_that_is_no_colour_is_left_out() {
        let fixed = Palette::load(&Environment::default(), Dark);
        let env = environment(&[("DOT_UI_ACCENT", "teal"), ("DOT_UI_ERROR", "#e01010")]);
        let themed = Palette::load(&env, Dark);
        assert_eq!(themed.accent, fixed.accent);
        assert_eq!(Some(themed.error), Colour::parse("#e01010"));
        assert_eq!(themed.success, fixed.success);
    }

    #[test]
    fn a_theme_of_the_other_kind_is_not_used() {
        let theme = |bg, term| {
            environment(&[
                ("DOT_UI_ACCENT", "#123456"),
                ("DOT_UI_BG", bg),
                ("TERM", term),
            ])
        };
        let is_used = |bg, term, background| {
            Some(Palette::load(&theme(bg, term), background).accent) == Colour::parse("#123456")
        };
        assert!(is_used("#1e1e2e", "xterm", Dark));
        assert!(!is_used("#1e1e2e", "xterm", Light));
        assert!(is_used("#fdf6e3", "xterm", Light));
        assert!(!is_used("#fdf6e3", "xterm", Dark));
        assert!(is_used("#1e1e2e", "tmux-256color", Light));
        assert!(is_used("#1e1e2e", "screen", Light));
        assert!(is_used("nope", "xterm", Light));
    }

    #[test]
    fn a_background_is_dark_below_half_its_lightness() {
        assert_eq!(Background::of(Rgb::new(30, 30, 46)), Dark);
        assert_eq!(Background::of(Rgb::new(253, 246, 227)), Light);
        assert_eq!(Background::of(Rgb::new(127, 127, 127)), Dark);
        assert_eq!(Background::of(Rgb::new(127, 128, 127)), Light);
        assert_eq!(Background::of(Rgb::new(128, 128, 128)), Light);
    }

    #[test]
    fn a_table_has_the_border_of_the_theme_on_any_background() {
        let border = |pairs: &[(&str, &str)]| Palette::for_table(&environment(pairs)).border;
        let light = [("DOT_UI_BG", "#FFFFFF"), ("DOT_UI_BORDER", "#010203")];
        assert_eq!(Some(border(&light)), Colour::parse("#010203"));
        assert_eq!(border(&light[..1]), Colour::new(BORDER));
    }

    #[test]
    fn plain_styles_change_nothing() {
        let palette = Palette::load(&Environment::default(), Dark);
        let styles = Styles::new(&palette, Profile::Plain);
        assert_eq!(styles.logo.paint("x") + &styles.strong.paint("y"), "xy");
        assert_eq!(styles.error.paint("x"), "x");
    }

    #[test]
    fn the_title_is_the_background_on_the_accent() {
        let palette = Palette::load(&Environment::default(), Dark);
        let styles = Styles::new(&palette, Profile::TrueColour);
        assert_eq!(styles.logo.paint("x"), "\x1b[1;7;38;2;165;139;250mx\x1b[0m");
        assert_eq!(styles.strong.paint("x"), "\x1b[1mx\x1b[0m");
    }
}
