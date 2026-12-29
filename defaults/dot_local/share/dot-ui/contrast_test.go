// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"reflect"
	"testing"

	"github.com/charmbracelet/lipgloss"
)

// Backgrounds that people use: pure ones, and the common soft ones.
var (
	lightBackgrounds = []string{"#FFFFFF", "#EFF1F5", "#FDF6E3"}
	darkBackgrounds  = []string{"#000000", "#1E1E2E", "#282A36"}
)

// contrast is the WCAG 2 contrast ratio of two colours, 1 to 21.
func contrast(a, b string) float64 {
	la, lb := luminance(a), luminance(b)
	return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

func TestContrastFormula(t *testing.T) {
	if got := contrast("#000", "#ffffff"); got < 20.99 || got > 21.01 {
		t.Errorf("black on white = %.2f, want 21", got)
	}
	if got := contrast("#767676", "#fff"); got < 4.53 || got > 4.55 {
		t.Errorf("#767676 on white = %.2f, want 4.54", got)
	}
}

// TestFallbackContrast: what is read is at 4.5:1 or better on light and on
// dark backgrounds; the border, which is not text, is at 3:1.
func TestFallbackContrast(t *testing.T) {
	for name, want := range map[string]float64{
		"Accent": 4.5, "Success": 4.5, "Warning": 4.5, "Error": 4.5, "Info": 4.5, "Border": 3,
	} {
		pair, ok := reflect.ValueOf(fallback).FieldByName(name).Interface().(lipgloss.AdaptiveColor)
		if !ok {
			t.Errorf("%s has no pair for light and dark backgrounds", name)
			continue
		}
		for _, bg := range lightBackgrounds {
			if got := contrast(pair.Light, bg); got < want {
				t.Errorf("%s %s on %s = %.2f, want %.1f", name, pair.Light, bg, got, want)
			}
		}
		for _, bg := range darkBackgrounds {
			if got := contrast(pair.Dark, bg); got < want {
				t.Errorf("%s %s on %s = %.2f, want %.1f", name, pair.Dark, bg, got, want)
			}
		}
	}
}

// TestTextKeepsTheTerminalForeground: text and headings carry no colour.
func TestTextKeepsTheTerminalForeground(t *testing.T) {
	st := NewStyles(LoadPalette())
	for name, s := range map[string]lipgloss.Style{"Label": st.Label, "Title": st.Title} {
		if s.GetForeground() != (lipgloss.NoColor{}) {
			t.Errorf("%s has the colour %v, want the terminal's own", name, s.GetForeground())
		}
	}
}

// TestPaletteOfTheOtherKind: a dark theme's colours are not used on a light
// terminal, nor a light theme's on a dark one.
func TestPaletteOfTheOtherKind(t *testing.T) {
	old := darkTerminal
	defer func() { darkTerminal = old }()
	t.Setenv("DOT_UI_SUCCESS", "#123456")
	for _, tc := range []struct {
		name, bg, term string
		dark, theme    bool
	}{
		{"dark theme, dark terminal", "#101010", "xterm-256color", true, true},
		{"light theme, light terminal", "#fafafa", "xterm-256color", false, true},
		{"dark theme, light terminal", "#101010", "xterm-256color", false, false},
		{"light theme, dark terminal", "#fafafa", "xterm-256color", true, false},
		{"a theme that does not say", "", "xterm-256color", false, true},
		{"tmux cannot say", "#fafafa", "tmux-256color", true, true},
	} {
		t.Setenv("DOT_UI_BG", tc.bg)
		t.Setenv("TERM", tc.term)
		darkTerminal = func() bool { return tc.dark }
		if got := LoadPalette().Success == lipgloss.Color("#123456"); got != tc.theme {
			t.Errorf("%s: theme colours used = %v, want %v", tc.name, got, tc.theme)
		}
	}
}
