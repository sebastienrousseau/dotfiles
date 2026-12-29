// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"math"
	"strconv"
	"strings"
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

// luminance is the WCAG 2 relative luminance of a #rrggbb colour.
func luminance(hex string) float64 {
	n, _ := strconv.ParseUint(strings.TrimPrefix(hex, "#"), 16, 32)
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

// assertReads fails when a colour of the pair is below want on a background
// of its kind.
func assertReads(t *testing.T, name string, pair lipgloss.AdaptiveColor, want float64) {
	t.Helper()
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

// TestThemeContrast: what is read is at 4.5:1 or better on light and on dark
// backgrounds; the border, which is not text, is at 3:1. The chips are drawn
// in reverse, so theirs is the same ratio.
func TestThemeContrast(t *testing.T) {
	if got := contrast("#767676", "#FFFFFF"); got < 4.53 || got > 4.55 {
		t.Fatalf("#767676 on white = %.2f, want 4.54", got)
	}
	for name, pair := range map[string]lipgloss.AdaptiveColor{
		"violet": violet, "mauve": mauve, "pink": pink, "green": green,
		"amber": amber, "red": red, "muted": muted, "faint": faint,
	} {
		assertReads(t, name, pair, 4.5)
	}
	assertReads(t, "border", border, 3)
	for name, st := range map[string]lipgloss.Style{
		"logo": logoSt, "ok chip": chipOK, "off chip": chipOff, "hold chip": chipHold, "cost chip": chipCost,
	} {
		if !st.GetReverse() {
			t.Errorf("the %s is not drawn in reverse, so its contrast is not checked", name)
		}
	}
}
