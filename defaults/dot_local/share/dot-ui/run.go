// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
//
// `dot-ui run` — the step-runner view.
//
// Reads an NDJSON event stream on stdin and renders an inline (no alt-screen)
// live checklist: a braille spinner on running steps that flips to ✓/·/✗ on
// completion, an optional progress bar, and a final summary. Keyboard input is
// read from /dev/tty so stdin stays dedicated to the event stream.
//
// Event shapes (one JSON object per line):
//
//	{"t":"header","title":"dot theme","subtitle":"pulse"}
//	{"t":"step","id":"ghostty","label":"Ghostty","state":"run","detail":"reloading…"}
//	{"t":"step","id":"ghostty","state":"ok","detail":"reloaded"}   // ok|skip|fail|na
//	{"t":"progress","cur":3,"total":12}
//	{"t":"wait","label":"refreshing all Spaces…"}
//	{"t":"done","elapsed_ms":1618,"summary":"reloaded desktop, wallpaper"}
//
// A "na" step is dropped entirely (OS-aware filtering on the emitter side).
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"slices"
	"strings"
	"time"

	"github.com/charmbracelet/bubbles/spinner"
	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

// Event is the union of all NDJSON event fields.
type Event struct {
	T         string `json:"t"`
	Title     string `json:"title,omitempty"`
	Subtitle  string `json:"subtitle,omitempty"`
	ID        string `json:"id,omitempty"`
	Label     string `json:"label,omitempty"`
	State     string `json:"state,omitempty"`
	Detail    string `json:"detail,omitempty"`
	Cur       int    `json:"cur,omitempty"`
	Total     int    `json:"total,omitempty"`
	ElapsedMs int64  `json:"elapsed_ms,omitempty"`
	Summary   string `json:"summary,omitempty"`
}

// parseEvent decodes one NDJSON line. Blank lines yield ok=false.
func parseEvent(line string) (Event, bool) {
	line = strings.TrimSpace(line)
	if line == "" {
		return Event{}, false
	}
	var e Event
	if err := json.Unmarshal([]byte(line), &e); err != nil {
		return Event{}, false
	}
	for _, f := range []*string{&e.T, &e.Title, &e.Subtitle, &e.ID, &e.Label, &e.State, &e.Detail, &e.Summary} {
		*f = clean(*f)
	}
	return e, true
}

type step struct {
	id, label, state, detail string
}

// Bubble Tea messages.
type eventMsg Event
type streamDoneMsg struct{} // stdin reached EOF

// stepModel is the run view model.
type stepModel struct {
	title, subtitle string
	steps           []step
	index           map[string]int // step id -> position
	cur, total      int            // progress
	wait            string         // transient indeterminate line
	done            bool
	summary         string
	elapsedMs       int64
	labelW          int
	sp              spinner.Model
	st              Styles
	width           int
}

func newStepModel(st Styles) stepModel {
	sp := spinner.New()
	sp.Spinner = spinner.Spinner{
		Frames: []string{"⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"},
		FPS:    time.Second / 12,
	}
	sp.Style = st.Spin
	return stepModel{index: map[string]int{}, sp: sp, st: st, width: 80}
}

func (m stepModel) Init() tea.Cmd { return m.sp.Tick }

// apply folds an event into the model. Extracted from Update so snapshot mode
// (which has no Bubble Tea loop) can reuse the exact same reducer.
func (m *stepModel) apply(e Event) {
	switch e.T {
	case "header":
		m.title, m.subtitle = e.Title, e.Subtitle
	case "step":
		m.applyStep(e)
	case "progress":
		m.cur, m.total = e.Cur, e.Total
	case "wait":
		m.wait = e.Label
	case "done":
		m.done = true
		m.summary = e.Summary
		m.elapsedMs = e.ElapsedMs
		m.wait = ""
	}
}

// applyStep adds a step or updates one in place (including run→na, which
// hides it) and widens the label column for every visible step.
func (m *stepModel) applyStep(e Event) {
	m.wait = ""
	if i, ok := m.index[e.ID]; ok {
		m.steps[i].update(e)
	} else {
		if e.State == "na" { // never-applicable, never shown
			return
		}
		s := step{id: e.ID, label: e.Label, state: e.State, detail: e.Detail}
		if s.state == "" {
			s.state = "run"
		}
		m.index[e.ID] = len(m.steps)
		m.steps = append(m.steps, s)
	}
	if e.State != "na" {
		if w := lipgloss.Width(e.Label); w > m.labelW {
			m.labelW = w
		}
	}
}

// update copies the event's non-empty fields onto the step.
func (s *step) update(e Event) {
	if e.Label != "" {
		s.label = e.Label
	}
	if e.State != "" {
		s.state = e.State
	}
	if e.Detail != "" {
		s.detail = e.Detail
	}
}

func (m stepModel) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.KeyMsg:
		if msg.String() == "ctrl+c" {
			return m, tea.Quit
		}
	case eventMsg:
		e := Event(msg)
		m.apply(e)
		if m.done {
			return m, tea.Quit
		}
		return m, nil
	case streamDoneMsg:
		// Emitter closed the stream without an explicit done — finish anyway.
		if !m.done {
			m.done = true
		}
		return m, tea.Quit
	case spinner.TickMsg:
		var cmd tea.Cmd
		m.sp, cmd = m.sp.Update(msg)
		return m, cmd
	}
	return m, nil
}

func (m stepModel) View() string {
	var b strings.Builder
	b.WriteString(m.renderHeader())
	for _, s := range m.steps {
		if s.state == "na" { // resolved not-applicable — hidden
			continue
		}
		b.WriteString(m.renderStep(s))
		b.WriteString("\n")
	}
	// Transient wait line
	if m.wait != "" {
		fmt.Fprintf(&b, "  %s  %s\n", m.sp.View(), m.st.Detail.Render(m.wait))
	}
	if m.done {
		b.WriteString("\n  " + m.renderSummary() + "\n")
	} else if m.total > 0 {
		b.WriteString("\n  " + m.renderBar() + "\n")
	}
	return b.String()
}

// renderHeader is the title block, or nothing without a title.
func (m stepModel) renderHeader() string {
	if m.title == "" {
		return ""
	}
	head := m.st.Logo.Render(m.title)
	if m.subtitle != "" {
		head += " " + m.st.Sub.Render("· "+m.subtitle)
	}
	return "\n  " + head + "\n\n"
}

// failed reports whether a step ended in failure.
func (m stepModel) failed() bool {
	return slices.ContainsFunc(m.steps, func(s step) bool { return s.state == "fail" })
}

// renderSummary is the closing line, not a green one when a step failed; the
// time is shown only with a summary.
func (m stepModel) renderSummary() string {
	label, style := "Done", m.st.Summary
	if m.failed() {
		label, style = "Finished with errors", m.st.Fail
	}
	if m.summary == "" {
		return style.Render(label)
	}
	if m.elapsedMs > 0 {
		label = fmt.Sprintf("%s in %dms", label, m.elapsedMs)
	}
	return style.Render(label) + " " + m.st.Detail.Render("· "+m.summary)
}

func (m stepModel) renderStep(s step) string {
	var sym string
	switch s.state {
	case "ok":
		sym = m.st.Ok.Render("✓")
	case "skip":
		sym = m.st.Skip.Render("·")
	case "fail":
		sym = m.st.Fail.Render("✗")
	case "warn":
		sym = m.st.Warn.Render("⚠")
	default: // run
		sym = m.sp.View()
	}
	label := lipgloss.NewStyle().Width(m.labelW + 2).Render(m.st.Label.Render(s.label))
	line := fmt.Sprintf("  %s  %s", sym, label)
	if s.detail != "" {
		line += m.st.Detail.Render(s.detail)
	}
	return strings.TrimRight(line, " ")
}

// renderBar draws the 24-cell progress bar. The filled width is clamped to
// [0, w] because an emitter can send cur < 0 or cur > total; a negative
// width used to panic strings.Repeat (regression corpus:
// testdata/fuzz/FuzzStepApply).
func (m stepModel) renderBar() string {
	const w = 24
	filled := 0
	if m.total > 0 {
		filled = m.cur * w / m.total
	}
	filled = max(0, min(filled, w))
	bar := m.st.BarFull.Render(strings.Repeat("━", filled)) +
		m.st.BarRest.Render(strings.Repeat("━", w-filled))
	return fmt.Sprintf("%s  %s", bar, m.st.Detail.Render(fmt.Sprintf("%d/%d", m.cur, m.total)))
}

// runStep executes the run view. When interactive is false (no /dev/tty), it
// falls back to snapshot rendering so it still produces useful output.
func runStep(st Styles, in io.Reader, tty io.Reader, out io.Writer, interactive bool) error {
	if !interactive {
		return snapshotStep(st, in, out)
	}
	m := newStepModel(st)
	opts := []tea.ProgramOption{tea.WithOutput(out)}
	if tty != nil {
		opts = append(opts, tea.WithInput(tty))
	}
	p := tea.NewProgram(m, opts...)

	go func() {
		sc := bufio.NewScanner(in)
		sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
		for sc.Scan() {
			if e, ok := parseEvent(sc.Text()); ok {
				p.Send(eventMsg(e))
			}
		}
		p.Send(streamDoneMsg{})
	}()

	_, err := p.Run()
	return err
}

// snapshotStep reads the whole stream and renders a single final frame — used
// for golden tests (DOT_UI_SNAPSHOT=1) and the no-TTY fallback.
func snapshotStep(st Styles, in io.Reader, out io.Writer) error {
	m := newStepModel(st)
	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	for sc.Scan() {
		if e, ok := parseEvent(sc.Text()); ok {
			m.apply(e)
		}
	}
	if !m.done {
		m.done = true
	}
	// Freeze any still-running steps as skipped for a clean static frame.
	for i := range m.steps {
		if m.steps[i].state == "run" || m.steps[i].state == "" {
			m.steps[i].state = "skip"
		}
	}
	_, err := fmt.Fprint(out, m.View())
	return err
}
