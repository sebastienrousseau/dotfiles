// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
//
// Palette + lipgloss styles for dot-ui.
//
// Text and labels keep the terminal's own foreground, the one colour sure to
// suit its background. The others come from the active wallpaper theme through
// the DOT_UI_* environment variables (exported by lib/dot/ui.sh from the
// palette.v1 contract, ~/.config/dotfiles/palette.env). Where a variable is
// unset or not a valid hex colour, and where the terminal is light while the
// theme is dark or the reverse (an ssh session, a terminal we do not theme),
// a fixed pair is used: one colour for light backgrounds, one for dark.
// contrast_test.go computes that each reads at 4.5:1 or better.
package main

import (
	"math"
	"os"
	"regexp"
	"strconv"
	"strings"

	"github.com/charmbracelet/lipgloss"
)

// hexRe matches #rgb and #rrggbb.
var hexRe = regexp.MustCompile(`^#[0-9a-fA-F]{3}([0-9a-fA-F]{3})?$`)

// Palette holds the resolved colors used across every dot-ui view.
type Palette struct {
	Accent  lipgloss.TerminalColor // primary highlight: spinner, header chip, selection
	Success lipgloss.TerminalColor // ✓
	Warning lipgloss.TerminalColor // ⚠
	Error   lipgloss.TerminalColor // ✗
	Info    lipgloss.TerminalColor // · / muted detail
	Panel   lipgloss.TerminalColor // panel background
	Border  lipgloss.TerminalColor // borders
	Bg      lipgloss.TerminalColor // background ("" = terminal default)
}

// fallback is the fixed signature palette (violet family), used per-field
// whenever the matching DOT_UI_* env var is missing or invalid.
var fallback = Palette{
	Accent:  lipgloss.AdaptiveColor{Light: "#6A3FE8", Dark: "#A58BFA"},
	Success: lipgloss.AdaptiveColor{Light: "#15702C", Dark: "#56D364"},
	Warning: lipgloss.AdaptiveColor{Light: "#8A5A00", Dark: "#F2C14E"},
	Error:   lipgloss.AdaptiveColor{Light: "#B42318", Dark: "#FF7B7B"},
	Info:    lipgloss.AdaptiveColor{Light: "#5A5A75", Dark: "#A0A0BC"},
	Panel:   lipgloss.AdaptiveColor{Light: "#E4E0F2", Dark: "#322A4A"},
	Border:  lipgloss.AdaptiveColor{Light: "#7D7D92", Dark: "#7D7D92"},
	Bg:      lipgloss.NoColor{},
}

// darkTerminal reports whether the terminal's background is dark. Swapped in
// tests.
var darkTerminal = lipgloss.HasDarkBackground

// parseColor validates v as a #rgb / #rrggbb hex color and returns it, or
// the fallback when v is empty or malformed.
func parseColor(v string, fb lipgloss.TerminalColor) lipgloss.TerminalColor {
	if v != "" && hexRe.MatchString(v) {
		return lipgloss.Color(v)
	}
	return fb
}

// envColor returns a validated hex color from env, or the fallback.
func envColor(key string, fb lipgloss.TerminalColor) lipgloss.TerminalColor {
	return parseColor(os.Getenv(key), fb)
}

// suitsTerminal reports whether a theme with this background is of the
// terminal's kind, light or dark. A terminal that cannot say which it is
// (inside tmux or screen) or a theme that does not is taken to suit.
func suitsTerminal(bg string) bool {
	term := os.Getenv("TERM")
	if strings.HasPrefix(term, "tmux") || strings.HasPrefix(term, "screen") || !hexRe.MatchString(bg) {
		return true
	}
	return (luminance(bg) < 0.18) == darkTerminal()
}

// luminance is the WCAG 2 relative luminance of a #rgb or #rrggbb colour.
func luminance(hex string) float64 {
	h := strings.TrimPrefix(hex, "#")
	if len(h) == 3 {
		h = string([]byte{h[0], h[0], h[1], h[1], h[2], h[2]})
	}
	n, _ := strconv.ParseUint(h, 16, 32)
	lum := 0.0
	for i, weight := range []float64{0.0722, 0.7152, 0.2126} { // blue, green, red
		c := float64(n>>(8*i)&0xff) / 255
		if c <= 0.04045 {
			c /= 12.92
		} else {
			c = math.Pow((c+0.055)/1.055, 2.4)
		}
		lum += weight * c
	}
	return lum
}

// LoadPalette resolves the palette from DOT_UI_* env vars with per-field
// fallback. Bg is allowed to be empty (terminal default) even in fallback.
func LoadPalette() Palette {
	if !suitsTerminal(os.Getenv("DOT_UI_BG")) {
		return fallback
	}
	return Palette{
		Accent:  envColor("DOT_UI_ACCENT", fallback.Accent),
		Success: envColor("DOT_UI_SUCCESS", fallback.Success),
		Warning: envColor("DOT_UI_WARNING", fallback.Warning),
		Error:   envColor("DOT_UI_ERROR", fallback.Error),
		Info:    envColor("DOT_UI_INFO", fallback.Info),
		Panel:   envColor("DOT_UI_PANEL", fallback.Panel),
		Border:  envColor("DOT_UI_BORDER", fallback.Border),
		Bg:      envColor("DOT_UI_BG", fallback.Bg),
	}
}

// Styles bundles the lipgloss styles derived from a Palette.
type Styles struct {
	Logo    lipgloss.Style // logo chip (the terminal's background on accent)
	Title   lipgloss.Style // header title
	Sub     lipgloss.Style // header subtitle
	Ok      lipgloss.Style // ✓ symbol
	Skip    lipgloss.Style // · symbol
	Fail    lipgloss.Style // ✗ symbol
	Warn    lipgloss.Style // ⚠ symbol
	Spin    lipgloss.Style // spinner frame
	Label   lipgloss.Style // text: the terminal's own foreground
	Detail  lipgloss.Style // step detail (dim)
	Summary lipgloss.Style // final summary line
	BarFull lipgloss.Style // progress bar filled
	BarRest lipgloss.Style // progress bar empty
}

// NewStyles builds the style set for a palette.
func NewStyles(p Palette) Styles {
	return Styles{
		Logo:    lipgloss.NewStyle().Bold(true).Reverse(true).Foreground(p.Accent).Padding(0, 1),
		Title:   lipgloss.NewStyle().Bold(true),
		Sub:     lipgloss.NewStyle().Foreground(p.Info),
		Ok:      lipgloss.NewStyle().Bold(true).Foreground(p.Success),
		Skip:    lipgloss.NewStyle().Foreground(p.Info),
		Fail:    lipgloss.NewStyle().Bold(true).Foreground(p.Error),
		Warn:    lipgloss.NewStyle().Bold(true).Foreground(p.Warning),
		Spin:    lipgloss.NewStyle().Foreground(p.Accent),
		Label:   lipgloss.NewStyle(),
		Detail:  lipgloss.NewStyle().Foreground(p.Info),
		Summary: lipgloss.NewStyle().Bold(true).Foreground(p.Success),
		BarFull: lipgloss.NewStyle().Foreground(p.Accent),
		BarRest: lipgloss.NewStyle().Foreground(p.Border),
	}
}
