// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"os/exec"
	"strings"
	"testing"
)

// typed returns a cockpit whose chat input has the focus and holds s.
func typed(s string) model {
	m := upd(sized(), key("tab"))
	m.input.SetValue(s)
	return m
}

func TestUpdateInput(t *testing.T) {
	m := upd(typed(""), key("h"))
	if m.input.Value() != "h" {
		t.Fatalf("typing: %q", m.input.Value())
	}
	if m = upd(m, key("esc")); m.focus != "roster" {
		t.Fatal("esc to roster")
	}
	if m = upd(typed("/he"), key("esc")); m.input.Value() != "" || m.focus != "input" {
		t.Fatalf("esc must close the palette first: %q in %s", m.input.Value(), m.focus)
	}
}

func TestPaletteKeysMoveTheSelection(t *testing.T) {
	m := typed("/")
	for i, step := range []struct {
		key  string
		want int
	}{
		{"down", 1}, {"up", 0}, {"up", 0}, {"ctrl+n", 1}, {"ctrl+n", 2}, {"ctrl+p", 1},
	} {
		if m = upd(m, key(step.key)); m.palSel != step.want {
			t.Fatalf("step %d (%s): row %d, want %d", i, step.key, m.palSel, step.want)
		}
	}
	m = upd(typed("/sty"), key("tab"))
	if m.input.Value() != "/style " {
		t.Fatalf("tab complete: %q", m.input.Value())
	}
}

func TestPaletteEnterRunsTheSelectedCommand(t *testing.T) {
	m := typed("/clear")
	m.transcript = []line{{who: "you", text: "x"}}
	if m = upd(m, key("enter")); len(m.transcript) != 0 {
		t.Fatal("a cockpit command runs in the cockpit")
	}
	mm, c := typed("/compact").Update(key("enter"))
	got := mm.(model).transcript
	if c == nil || len(got) != 1 || got[0].text != "opening claude session — /compact works there" {
		t.Fatalf("a tool's own command opens its session: %+v", got)
	}
	// With an argument nothing in the palette matches: the line runs as typed.
	if m = upd(typed("/style architect"), key("enter")); m.style != "architect" {
		t.Fatal("direct slash with arg")
	}
}

func TestEnterSendsOnePromptAtATime(t *testing.T) {
	orig := execCommand
	execCommand = func(string, ...string) *exec.Cmd { return exec.Command("printf", "ok") }
	if _, c := typed("").Update(key("enter")); c != nil {
		t.Fatal("empty enter")
	}
	mm, c := typed("hello there").Update(key("enter"))
	m := mm.(model)
	if c == nil || !m.running {
		t.Fatal("normal send should stream")
	}
	m.input.SetValue("again")
	if _, c := m.Update(key("enter")); c != nil {
		t.Fatal("send while running ignored")
	}
	// The streaming goroutine reads execCommand, so it has to finish
	// before the stub is restored — otherwise the restore races it.
	drain(m.streamCh)
	execCommand = orig
}

// labels returns the palette's labels, and how many of them are a tool's own.
func labels(pal []paletteItem) (all string, own int) {
	names := make([]string, 0, len(pal))
	for _, it := range pal {
		names = append(names, it.label)
		if it.kind == "session" {
			own++
		}
	}
	return strings.Join(names, " "), own
}

// The slash palette must surface cockpit + the selected tool's commands,
// filter by prefix, switch with the tool, and hide outside the chat input.
func TestPalette(t *testing.T) {
	all, own := labels(typed("/").palette())
	if !strings.Contains(all, "/help") || !strings.Contains(all, "/compact") || own == 0 {
		t.Fatalf("palette missing cockpit or claude commands: %s", all)
	}
	for _, tc := range []struct {
		tool, typed, want string
		own               int
	}{
		{"claude", "/comp", "/compact", 1},
		{"aider", "/add", "/add", 1},
		{"copilot", "/clear", "/clear", 0}, // the cockpit's own shadows copilot's
	} {
		if got, own := labels(selectTool(t, typed(tc.typed), tc.tool).palette()); got != tc.want || own != tc.own {
			t.Errorf("%s in %s: %q (%d of the tool's own), want %q", tc.typed, tc.tool, got, own, tc.want)
		}
	}
	m := typed("/add")
	m.focus = "roster"
	if m.palette() != nil {
		t.Fatal("palette must be empty outside the chat input")
	}
}

func TestRenderPaletteMarksTheSelectedRow(t *testing.T) {
	m := sized()
	m.palSel = 1
	got := m.renderPalette([]paletteItem{{"/help", "h", "cockpit"}, {"/compact", "c", "session"}}, 60)
	if want := "  /help      h\n▌ /compact   c  → claude session"; got != want {
		t.Fatalf("palette:\n%s\nwant:\n%s", got, want)
	}
}
