// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"os/exec"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/charmbracelet/bubbles/cursor"
	tea "github.com/charmbracelet/bubbletea"
)

// These tests hold what the cockpit does for each key, slash command and
// message: the state it leaves, the text it shows and the command it runs.

// recordExec replaces execCommand and returns the argument lists it was
// called with, each joined by spaces.
func recordExec(t *testing.T) *[]string {
	t.Helper()
	orig := execCommand
	t.Cleanup(func() { execCommand = orig })
	calls := &[]string{}
	execCommand = func(name string, args ...string) *exec.Cmd {
		*calls = append(*calls, strings.Join(append([]string{name}, args...), " "))
		return exec.Command("true")
	}
	return calls
}

// selectTool puts the cursor on the named tool.
func selectTool(t *testing.T, m model, name string) model {
	t.Helper()
	m.cursor = slices.IndexFunc(m.tools, func(tl tool) bool { return tl.name == name })
	if m.cursor < 0 {
		t.Fatalf("no %s in the roster", name)
	}
	return m
}

// quits reports whether cmd ends the program. Commands that do anything
// else are not run.
func quits(m model, k string) bool {
	_, cmd := m.Update(key(k))
	if cmd == nil {
		return false
	}
	_, ok := cmd().(tea.QuitMsg)
	return ok
}

func lastLine(s string) string { return s[strings.LastIndex(s, "\n")+1:] }

// cockpit is what a key press may change.
type cockpit struct {
	tool, focus, input, status, aiModel string
	action                              int
	typing                              bool // the input has the cursor
}

func cockpitOf(m model) cockpit {
	return cockpit{tool: m.tools[m.cursor].name, focus: m.focus, input: m.input.Value(), status: m.status,
		aiModel: m.aiModel, action: m.actionIdx, typing: m.input.Focused()}
}

func TestRosterHotkeys(t *testing.T) {
	on := func(tool string) cockpit { return cockpit{tool: tool, focus: "roster", action: 3} }
	jumped := func(tool string) cockpit {
		return cockpit{tool: tool, focus: "roster", status: tool + " control centre · refreshing…"}
	}
	for _, tc := range []struct {
		name, tool, key string
		gatewayUp       bool
		want            cockpit
		ran             []string
		idle            bool // the key starts no command
	}{
		{name: "enter opens an agent", tool: "codex", key: "enter", want: on("codex"), ran: []string{"dot ai start codex"}},
		{name: "slash prefills the input", tool: "claude", key: "/", want: cockpit{tool: "claude", focus: "input", input: "/", action: 3, typing: true}},
		{name: "p leaves the input empty", tool: "claude", key: "p", want: cockpit{tool: "claude", focus: "input", action: 3, typing: true}},
		{name: "c", tool: "claude", key: "c", want: jumped("corralctl")},
		{name: "v", tool: "claude", key: "v", want: jumped("passmcp")},
		{name: "d", tool: "claude", key: "d", want: jumped("draft")},
		{name: "r", tool: "claude", key: "r", want: cockpit{tool: "claude", focus: "roster", status: "refreshing…", action: 3}},
		{name: "i", tool: "aider", key: "i", want: on("aider"), ran: []string{"dot ai install aider"}},
		{name: "m", tool: "claude", key: "m", want: cockpit{tool: "claude", focus: "roster", status: "model → opus", aiModel: "opus", action: 3}, idle: true},
		{name: "s starts the gateway", tool: "claude", key: "s", want: on("claude"), ran: []string{"dot ai gateway serve"}},
		{name: "s stops the gateway", tool: "claude", key: "s", gatewayUp: true, want: on("claude"), ran: []string{"dot ai gateway serve stop"}},
		{name: "an unused key", tool: "claude", key: "z", want: on("claude"), idle: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ran := recordExec(t)
			m := selectTool(t, sized(), tc.tool)
			m.actionIdx, m.gatewayUp = 3, tc.gatewayUp
			mm, cmd := m.Update(key(tc.key))
			if got := cockpitOf(mm.(model)); got != tc.want {
				t.Errorf("cockpit %+v, want %+v", got, tc.want)
			}
			if !slices.Equal(*ran, tc.ran) || (cmd == nil) != tc.idle {
				t.Errorf("ran %q, no command: %v", *ran, cmd == nil)
			}
		})
	}
}

// Enter on an ecosystem tool runs the selected action inside the cockpit.
func TestEnterRunsTheSelectedEcosystemAction(t *testing.T) {
	m := selectTool(t, sized(), "corralctl")
	m.actionIdx = 5
	mm, cmd := m.Update(key("enter"))
	got := mm.(model)
	if !got.running || got.status != "running corralctl · Version…" || cmd == nil {
		t.Fatalf("running %v, status %q", got.running, got.status)
	}
}

func TestQuitKeys(t *testing.T) {
	m := sized()
	for _, k := range []string{"q", "esc", "ctrl+c"} {
		if !quits(m, k) {
			t.Errorf("%s must quit", k)
		}
	}
}

func TestSlashCommandEffects(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	for _, tc := range []struct {
		cmd  string
		says []string
		ran  []string
	}{
		{cmd: "/help", says: []string{
			"cockpit: /eco · /corral · /mcp · /draft · /model <name> · /style <name|off> · /tool <name> · /resume · /save · /serve · /cost · /clear · /exit",
			"keys: [1-6] run action · [←→/hl] select action · [c] corralctl · [v] passmcp · [d] draft · [b] btop deck"}},
		{cmd: "/resume", says: []string{"no saved session to resume"}},
		{cmd: "/corral status --all", ran: []string{"dot ai corral status --all"}},
		{cmd: "/mcp", ran: []string{"dot ai mcp "}}, // the empty argument is passed on
		{cmd: "/draft topic.md", ran: []string{"dot ai draft topic.md"}},
		{cmd: "/serve now", ran: []string{"dot ai gateway serve"}},
		{cmd: "/cost all", ran: []string{"dot ai cost"}},
		{cmd: "/model", says: []string{"models: opus sonnet haiku (blank = default) — current: sonnet"}},
		{cmd: "/model opus", says: []string{"model → opus"}},
		{cmd: "/model off", says: []string{"model → default"}},
		{cmd: "/style", says: []string{"style cleared"}},
		{cmd: "/style terse", says: []string{"style → terse"}},
		{cmd: "/tool codex", says: []string{"tool → codex"}},
		{cmd: "/tool nope", says: []string{"unknown tool: nope  (Tab to browse the roster)"}},
		{cmd: "/bogus x", says: []string{"unknown command: /bogus  (try /help)"}},
		{cmd: "/save", says: []string{"session saved"}},
	} {
		t.Run(tc.cmd, func(t *testing.T) {
			ran := recordExec(t)
			m := sized()
			m.aiModel = "sonnet"
			mm, cmd := m.handleSlash(tc.cmd)
			var says []string
			for _, l := range mm.(model).transcript {
				says = append(says, l.text)
			}
			if !slices.Equal(says, tc.says) {
				t.Errorf("says %q, want %q", says, tc.says)
			}
			if !slices.Equal(*ran, tc.ran) || (cmd != nil) != (len(tc.ran) > 0) {
				t.Errorf("ran %q, command %v, want %q", *ran, cmd != nil, tc.ran)
			}
		})
	}
}

// The settings commands change the model they return, not only the text.
func TestSlashSettingsChangeTheSession(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	saveSession([]line{{who: "you", text: "earlier"}})
	m := sized()
	m.actionIdx = 4
	for _, cmd := range []string{"/model opus", "/style terse", "/tool codex", "/resume"} {
		mm, _ := m.handleSlash(cmd)
		m = mm.(model)
	}
	if m.aiModel != "opus" || m.style != "terse" || m.tools[m.cursor].name != "codex" || m.actionIdx != 0 {
		t.Fatalf("model %q, style %q, tool %q, action %d", m.aiModel, m.style, m.tools[m.cursor].name, m.actionIdx)
	}
	want := []line{{who: "you", text: "earlier"}, {who: "sys", text: "resumed last session (1 lines)"}}
	if !slices.Equal(m.transcript, want) {
		t.Fatalf("transcript %+v", m.transcript)
	}
}

func TestRefreshReplacesTheSamples(t *testing.T) {
	m := sized()
	m.cpuHist, m.status = nil, "refreshing…"
	want := refreshMsg{tools: roster[:2], gatewayUp: true, gatewayMsg: "url", costToday: "$2.00",
		recent: []string{"r"}, ecoSnap: EcosystemSnapshot{NumCPU: 2, TotalAICPU: 7}}
	mm, cmd := m.Update(want)
	m = mm.(model)
	got := refreshMsg{tools: m.tools, gatewayUp: m.gatewayUp, gatewayMsg: m.gatewayMsg, costToday: m.costToday,
		recent: m.recent, ecoSnap: m.ecoSnap}
	if !reflect.DeepEqual(got, want) || cmd != nil {
		t.Errorf("stored %+v, want %+v", got, want)
	}
	if m.status != "" || !m.refreshed || !slices.Equal(m.cpuHist, []float64{7}) {
		t.Errorf("status %q, refreshed %v, history %v", m.status, m.refreshed, m.cpuHist)
	}
}

func TestSampleMessagesAreStored(t *testing.T) {
	m := sized()
	m.cpuHist = nil
	mm, cmd := m.Update(ecoMsg(EcosystemSnapshot{NumCPU: 2, TotalAICPU: 9}))
	if got := mm.(model).cpuHist; !slices.Equal(got, []float64{9}) || cmd != nil {
		t.Errorf("process sample: history %v", got)
	}
	mm, cmd = m.Update(agentsMsg{live: 4, blocked: 3})
	if got := mm.(model).agents; got != (agentsMsg{live: 4, blocked: 3}) || cmd != nil {
		t.Errorf("agent count: %+v", got)
	}
	if _, cmd = m.Update(btopTickMsg{}); cmd == nil {
		t.Error("a tick must start the next samples")
	}
	if _, cmd = m.Update("a message nothing handles"); cmd != nil {
		t.Error("an unknown message must do nothing")
	}
}

// With DOTFILES_NO_MOTION=1 (dot --no-motion) nothing turns or blinks.
func TestCockpitWithoutMotion(t *testing.T) {
	t.Setenv("DOTFILES_NO_MOTION", "1")
	m := newModel()
	m.running = true
	next, _ := m.Update(m.spin.Tick())
	if got := next.(model); got.spin.View() != m.spin.View() {
		t.Fatal("the spinner turned")
	}
	if m.input.Cursor.Mode() != cursor.CursorStatic {
		t.Fatal("the cursor blinks")
	}
}

// The spinner only turns, and only asks for its next frame, while a tool
// is running.
func TestSpinnerTurnsOnlyWhileRunning(t *testing.T) {
	m := sized()
	tick := m.spin.Tick()
	if mm, cmd := m.Update(tick); cmd != nil || mm.(model).spin.View() != m.spin.View() {
		t.Fatal("an idle cockpit must drop the tick")
	}
	m.running = true
	if mm, cmd := m.Update(tick); cmd == nil || mm.(model).spin.View() == m.spin.View() {
		t.Fatal("a running cockpit must turn the spinner")
	}
}

func TestFooterListsTheKeysOfTheFocusedPane(t *testing.T) {
	m := upd(newModel(), tea.WindowSizeMsg{Width: 200, Height: 30})
	roster := " ↑↓ tool · ←→ action · 1-6/⏎ start/run · x kill · c/v/d eco · b btop · g green · m model · s serve · r refresh · i install · tab chat · q quit"
	if got := lastLine(m.View()); got != roster {
		t.Errorf("roster footer %q", got)
	}
	m.status = "refreshing…"
	if got := lastLine(m.View()); got != " refreshing…"+roster {
		t.Errorf("status footer %q", got)
	}
	m.status, m.focus = "", "input"
	if got := lastLine(m.View()); got != " ⏎ send · /help cmds · esc roster · /exit quit" {
		t.Errorf("input footer %q", got)
	}
	m.focus, m.width = "roster", 40
	if got := lastLine(m.View()); got != " ↑↓ tool · ←→ action · 1-6/⏎ start/run …" {
		t.Errorf("narrow footer %q", got)
	}
}

func TestDeckIsShownOnlyWithRoom(t *testing.T) {
	for _, tc := range []struct {
		name, splash string
		height       int
		hide, want   bool
	}{
		{name: "tall", height: 20, want: true},
		{name: "short", height: 19},
		{name: "hidden", height: 30, hide: true},
		{name: "splash", height: 30, splash: "1"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("DOT_AI_SPLASH", tc.splash)
			m := upd(newModel(), tea.WindowSizeMsg{Width: 100, Height: tc.height})
			m.hideBtop = tc.hide
			out := m.View()
			if got := strings.Contains(out, "cpu/uma"); got != tc.want {
				t.Errorf("deck shown: %v", got)
			}
			if got := strings.Count(out, "\n") + 1; got > tc.height {
				t.Errorf("%d rows on a screen of %d", got, tc.height)
			}
		})
	}
}

func TestEmptyTranscriptShowsRecentRunsUnderTheSplash(t *testing.T) {
	m := sized()
	m.recent = []string{"one", "two", "three", "four"}
	out := m.renderTranscript(60, 20)
	if !strings.HasSuffix(out, "\nrecent\n  one\n  two\n  three") {
		t.Errorf("recent runs: %q", out)
	}
	if out = m.renderTranscript(60, 4); strings.Contains(out, "recent") {
		t.Errorf("no room for the runs, got %q", out)
	}
	// The Control Centre takes over after a refresh, and at once for an
	// ecosystem tool; the splash preview keeps it away.
	m.refreshed = true
	if out = m.renderTranscript(200, 20); !strings.Contains(out, "agent control centre") {
		t.Errorf("after a refresh: %q", out)
	}
	m = selectTool(t, sized(), "draft")
	if out = m.renderTranscript(200, 20); !strings.Contains(out, "draft · 5-phase") {
		t.Errorf("ecosystem tool: %q", out)
	}
	t.Setenv("DOT_AI_SPLASH", "1")
	if out = m.renderTranscript(200, 20); !strings.Contains(out, "the cockpit for your AI tools") {
		t.Errorf("splash preview: %q", out)
	}
}

func TestControlCentreFollowsTheSelectedTool(t *testing.T) {
	m := sized()
	m.ecoSnap = EcosystemSnapshot{NumCPU: 4}
	for _, tc := range []struct {
		tool, title string
		sessions    bool
	}{
		{"corralctl", "╭─ ²corralctl · multi-forge workspace", false},
		{"passmcp", "╭─ ²passmcp · 9-repo MCP security", false},
		{"draft", "╭─ ²draft · 5-phase grounded research", false},
		{"claude", "╭─ ²agent control centre · CLAUDE", true},
		{"codex", "╭─ ²agent control centre · CODEX", true},
		{"aider", "╭─ ²agent control centre · AIDER", false},
	} {
		rows := strings.Split(selectTool(t, m, tc.tool).renderEcosystemControlCentre(200, 40), "\n")
		out := strings.Join(rows, "\n")
		if len(rows) != 40 || !strings.HasPrefix(rows[0], tc.title) || !strings.Contains(out, "\n\n╭─ ³proc") {
			t.Errorf("%s: %d rows:\n%s", tc.tool, len(rows), out)
		}
		if got := strings.Contains(out, "no "+tc.tool+" sessions"); got != tc.sessions {
			t.Errorf("%s: session list shown: %v", tc.tool, got)
		}
	}
}

// A repository counts once, under the first of these that applies: needs
// fixing, worktree, in flight, dormant.
func TestCorralStateCountsEachRepoOnce(t *testing.T) {
	for in, want := range map[string]CorralSummary{
		`{"r":{"status":"error","worktree":true,"dirty":true,"archived":true}}`: {TotalRepos: 1, NeedsFix: 1},
		`{"r":{"status":"in_flight","worktree":true,"archived":true}}`:          {TotalRepos: 1, Worktree: 1},
		`{"r":{"status":"in_flight","archived":true}}`:                          {TotalRepos: 1, InFlight: 1},
		`{"r":{"status":"dormant","dirty":true}}`:                               {TotalRepos: 1, InFlight: 1},
		`{"r":{"status":"dormant"}}`:                                            {TotalRepos: 1, Dormant: 1},
		`{"r":{"status":"whatever"},"s":{}}`:                                    {TotalRepos: 2, Pristine: 2},
	} {
		if got := parseCorralState([]byte(in)); got != want {
			t.Errorf("%s: %+v, want %+v", in, got, want)
		}
	}
}
