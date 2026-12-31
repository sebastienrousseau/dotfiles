// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The colours of what is drawn.
//!
//! Text and labels keep the terminal's own foreground, the one colour sure to
//! suit its background. The others come from the active theme through the
//! `DOT_UI_*` variables, which `lib/dot/ui.sh` exports from
//! `~/.config/dotfiles/palette.env`. Where one is not set or no colour, and
//! where the terminal is light while the theme is dark or the reverse (an ssh
//! session, a terminal that has no theme of ours), those of `src/colours` are
//! used, which every program of `dot` has: Apple's system colours, or on a
//! Beonux its own. Each has a value for light and one for dark, held to 7:1
//! like every other ink ([`Colour::readable_on`]).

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

/// The colours where no theme is applied: Apple's system colours, at 7:1.
const OURS: &str = include_str!("colours/dot.env");
/// The colours of a Beonux.
const BEONUX: &str = include_str!("colours/beonux.env");
/// The variable that says that this is a Beonux (`lib/dot/ui.sh`).
const ON_BEONUX: &str = "DOT_UI_BEONUX";

/// The colour of `key` for `background` in a palette that has both kinds.
fn fixed(environment: &Environment, key: &str, background: Background) -> Option<Colour> {
    let text = if environment.var(ON_BEONUX) == "1" {
        BEONUX
    } else {
        OURS
    };
    let kind = match background {
        Background::Dark => "MODE=dark",
        Background::Light => "MODE=light",
    };
    text.lines()
        .skip_while(|line| *line != kind)
        .filter_map(|line| line.split_once('='))
        .find(|(name, _)| *name == key)
        .and_then(|(_, value)| Colour::parse(value))
}

/// The border of a table, which stands on light and dark alike at 3:1.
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
        let own = Colour::parse(environment.var("DOT_UI_BG")).filter(|_| has_theme);
        let own = own.or_else(|| fixed(environment, "BG", background));
        let grounds = own.map_or_else(|| usual(background).to_vec(), |ground| vec![ground]);
        let colour = |variable: &str, key: &str| {
            let themed = has_theme.then(|| Colour::parse(environment.var(variable)));
            let found = themed
                .flatten()
                .or_else(|| fixed(environment, key, background));
            found.unwrap_or_else(|| Colour::new(BORDER))
        };
        let ink = |variable, key| colour(variable, key).readable_on(&grounds);
        Self {
            accent: ink("DOT_UI_ACCENT", "ACCENT"),
            success: ink("DOT_UI_SUCCESS", "SUCCESS"),
            warning: ink("DOT_UI_WARNING", "WARNING"),
            error: ink("DOT_UI_ERROR", "ERROR"),
            info: ink("DOT_UI_INFO", "INFO"),
            border: colour("DOT_UI_BORDER", "EDGE"),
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

/// The backgrounds that people use, where the theme does not say its own.
fn usual(background: Background) -> [Colour; 3] {
    match background {
        Background::Light => [[0xFF; 3], [0xEF, 0xF1, 0xF5], [0xFD, 0xF6, 0xE3]],
        Background::Dark => [[0x00; 3], [0x1E, 0x1E, 0x2E], [0x28, 0x2A, 0x36]],
    }
    .map(Colour::new)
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

    /// What is read is at 7:1 or better on the backgrounds people use; the
    /// border, which is no text, at 3:1.
    #[test]
    fn the_fixed_colours_read_on_light_and_dark_backgrounds() {
        for (kind, backgrounds) in [
            (Light, ["#FFFFFF", "#EFF1F5", "#FDF6E3"]),
            (Dark, ["#000000", "#1E1E2E", "#282A36"]),
        ] {
            let fixed = Palette::load(&Environment::default(), kind);
            for (name, colour) in NAMES.iter().zip(fields(&fixed)) {
                let least = if *name == "DOT_UI_BORDER" { 3.0 } else { 7.0 };
                for background in backgrounds {
                    let got = colour.contrast(Colour::parse(background).unwrap());
                    assert!(got >= least, "{name} on {background}: {got:.2}");
                }
            }
        }
    }

    /// What Beonux chose is shown as it chose it: none is moved to be read.
    #[test]
    fn a_beonux_has_its_own_colours_until_a_theme_is_applied() {
        let ours = Palette::load(&Environment::default(), Dark);
        for (kind, wanted) in [
            (
                Dark,
                [
                    "#ACB2FF", "#5AD08F", "#F2B451", "#FF8D80", "#B4B4CE", "#7E80A8",
                ],
            ),
            (
                Light,
                [
                    "#3E429A", "#175933", "#724300", "#961F17", "#4A403A", "#85776B",
                ],
            ),
        ] {
            let found = Palette::load(&environment(&[("DOT_UI_BEONUX", "1")]), kind);
            for (got, want) in fields(&found).into_iter().zip(wanted) {
                assert_eq!(Some(got), Colour::parse(want), "{kind:?}");
            }
            assert_ne!(found.accent, ours.accent);
        }
        let themed = [
            ("DOT_UI_BEONUX", "1"),
            ("DOT_UI_BG", "#000000"),
            ("DOT_UI_ERROR", "#ffb0b0"),
        ];
        let used = Palette::load(&environment(&themed), Dark);
        assert_eq!(Some(used.error), Colour::parse("#ffb0b0"));
    }

    #[test]
    fn each_variable_sets_its_own_colour() {
        let values = ["#bbb", "#ccc", "#ddd", "#eee", "#fff", "#666"];
        let pairs: Vec<(&str, &str)> = NAMES.into_iter().zip(values).collect();
        let themed = Palette::load(&environment(&pairs), Dark);
        for (got, want) in fields(&themed).into_iter().zip(values) {
            assert_eq!(Some(got), Colour::parse(want));
        }
    }

    #[test]
    fn a_variable_that_is_no_colour_is_left_out() {
        let fixed = Palette::load(&Environment::default(), Dark);
        let env = environment(&[("DOT_UI_ACCENT", "teal"), ("DOT_UI_ERROR", "#ffb0b0")]);
        let themed = Palette::load(&env, Dark);
        assert_eq!(themed.accent, fixed.accent);
        assert_eq!(Some(themed.error), Colour::parse("#ffb0b0"));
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
        // On a dark ground the ink is lighter than the theme has it.
        let is_used = |bg, term, background| {
            let used = Palette::load(&theme(bg, term), background).accent;
            used != Palette::load(&Environment::default(), background).accent
        };
        assert!(is_used("#1e1e2e", "xterm", Dark));
        assert!(!is_used("#1e1e2e", "xterm", Light));
        assert!(is_used("#fdf6e3", "xterm", Light));
        assert!(!is_used("#fdf6e3", "xterm", Dark));
        assert!(is_used("#1e1e2e", "tmux-256color", Light));
        assert!(is_used("#1e1e2e", "screen", Light));
        assert!(is_used("nope", "xterm", Light));
    }

    /// A theme's green for a block is at 2:1 as text on its light ground.
    #[test]
    fn a_theme_whose_colours_cannot_be_read_is_put_right() {
        for (ground, ink, kind) in [("#e9f4fa", "#34c759", Light), ("#121e25", "#224051", Dark)] {
            let env = environment(&[("DOT_UI_BG", ground), ("DOT_UI_SUCCESS", ink)]);
            let used = Palette::load(&env, kind).success;
            let got = used.contrast(Colour::parse(ground).unwrap());
            assert!((7.0..7.6).contains(&got), "{ink} on {ground}: {got:.2}");
        }
        let fine = environment(&[("DOT_UI_BG", "#e9f4fa"), ("DOT_UI_SUCCESS", "#005f08")]);
        let used = Palette::load(&fine, Light).success;
        assert_eq!(Some(used), Colour::parse("#005f08"), "one that can is left");
        let grey = Colour::parse("#777").unwrap();
        let white = grey.readable_on(&[grey]);
        assert_eq!(Some(white), Colour::parse("#000"), "as far as it goes");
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
        assert_eq!(styles.logo.paint("x"), "\x1b[1;7;38;2;174;177;255mx\x1b[0m");
        assert_eq!(styles.strong.paint("x"), "\x1b[1mx\x1b[0m");
    }
}
