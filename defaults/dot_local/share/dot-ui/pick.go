// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
//
// `dot-ui pick` — a themed, fuzzy-filterable list picker.
//
// Reads candidate lines on stdin (one row per line), shows an interactive
// list rendered to /dev/tty (so stdout stays clean for capture), and prints
// the selected line to stdout on Enter. Exits non-zero on cancel (Esc/Ctrl-C)
// with no output, so callers can `sel=$(… | dot-ui pick) || fallback`.
//
// Flags: --header <text>, --prompt <text>. DOT_UI_SNAPSHOT renders one frame.
package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"strings"
	"unicode/utf8"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

type pickModel struct {
	header, prompt string
	all            []string
	filtered       []string
	query          string
	cursor         int
	offset         int
	selected       string
	cancelled      bool
	st             Styles
	height         int
}

func newPickModel(st Styles, header, prompt string, items []string) pickModel {
	return pickModel{
		header:   header,
		prompt:   prompt,
		all:      items,
		filtered: items,
		st:       st,
		height:   15,
	}
}

// fuzzyMatch reports whether all runes of query appear in s in order
// (case-insensitive subsequence) — the same feel as fzf.
//
// Both sides are compared rune-by-rune: an earlier byte-vs-rune comparison
// meant any non-ASCII query (e.g. "é") could never match, not even itself
// (regression corpus: testdata/fuzz/FuzzFuzzyMatch).
func fuzzyMatch(s, query string) bool {
	if query == "" {
		return true
	}
	q := []rune(strings.ToLower(query))
	i := 0
	for _, r := range strings.ToLower(s) {
		if i < len(q) && q[i] == r {
			i++
		}
	}
	return i == len(q)
}

// refilter builds a fresh slice: filtered starts out aliasing all, so
// reusing its backing array would overwrite all's head with matches.
func (m *pickModel) refilter() {
	m.filtered = make([]string, 0, len(m.all))
	for _, it := range m.all {
		if fuzzyMatch(it, m.query) {
			m.filtered = append(m.filtered, it)
		}
	}
	m.cursor = 0
	m.offset = 0
}

func (m pickModel) Init() tea.Cmd { return nil }

func (m pickModel) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.height = msg.Height
	case tea.KeyMsg:
		if m.press(msg) {
			return m, tea.Quit
		}
	}
	m.clampScroll()
	return m, nil
}

// press applies a key and reports whether it ends the pick.
func (m *pickModel) press(msg tea.KeyMsg) bool {
	// Text comes first, however much of it arrives at once: a paste, or fast
	// typing over a slow line. Its String() can look like a key's name ("up").
	if len(msg.Runes) > 0 {
		m.query += clean(strings.NewReplacer("\r", "", "\n", "").Replace(string(msg.Runes)))
		m.refilter()
		return false
	}
	switch msg.String() {
	case "ctrl+c", "esc":
		m.cancelled = true
		return true
	case "enter":
		m.choose()
		return true
	case "up", "ctrl+p":
		m.cursor = max(m.cursor-1, 0)
	case "down", "ctrl+n":
		m.cursor = max(min(m.cursor+1, len(m.filtered)-1), 0)
	case "backspace":
		if m.query != "" {
			_, size := utf8.DecodeLastRuneInString(m.query)
			m.query = m.query[:len(m.query)-size]
			m.refilter()
		}
	}
	return false
}

// choose selects the row under the cursor; with no rows it cancels.
func (m *pickModel) choose() {
	if len(m.filtered) == 0 {
		m.cancelled = true
		return
	}
	m.selected = m.filtered[m.cursor]
}

// visibleRows is how many list rows fit below the header + prompt.
func (m pickModel) visibleRows() int {
	n := m.height - 4
	if n < 3 {
		n = 3
	}
	if n > 20 {
		n = 20
	}
	return n
}

func (m *pickModel) clampScroll() {
	rows := m.visibleRows()
	if m.cursor < m.offset {
		m.offset = m.cursor
	}
	if m.cursor >= m.offset+rows {
		m.offset = m.cursor - rows + 1
	}
}

func (m pickModel) View() string {
	var b strings.Builder
	if m.header != "" {
		b.WriteString("  " + m.st.Sub.Render(m.header) + "\n")
	}
	prompt := m.prompt
	if prompt == "" {
		prompt = "›"
	}
	b.WriteString("  " + m.st.Spin.Render(prompt) + " " + m.st.Label.Render(m.query) +
		m.st.Detail.Render("▏") + "\n")

	rows := m.visibleRows()
	end := m.offset + rows
	if end > len(m.filtered) {
		end = len(m.filtered)
	}
	for i := m.offset; i < end; i++ {
		cursor := "  "
		style := m.st.Label
		if i == m.cursor {
			cursor = m.st.Ok.Render("▸") + " "
			style = lipgloss.NewStyle().Bold(true).Foreground(m.st.Spin.GetForeground())
		}
		b.WriteString("  " + cursor + style.Render(strings.TrimSpace(m.filtered[i])) + "\n")
	}
	if len(m.filtered) == 0 {
		b.WriteString("  " + m.st.Detail.Render("no matches") + "\n")
	}
	b.WriteString("  " + m.st.Detail.Render(fmt.Sprintf("%d/%d · ↑↓ move · enter select · esc cancel",
		len(m.filtered), len(m.all))) + "\n")
	return b.String()
}

func readItems(in io.Reader) []string {
	var items []string
	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	for sc.Scan() {
		if strings.TrimSpace(sc.Text()) != "" {
			items = append(items, clean(sc.Text()))
		}
	}
	return items
}

// Pick outcomes — distinct so the bash caller can tell an intentional cancel
// (done, no selection) from an inability to run (fall back to fzf/gum).
const (
	pickSelected  = 0
	pickCancelled = 1
	pickNoTTY     = 2
)

// runPick reads items from `in`, drives the picker on `tty`, and returns the
// selected line plus an outcome code. Snapshot / no-TTY yield pickNoTTY.
func runPick(st Styles, header, prompt string, in io.Reader, tty *os.File, snapshot bool) (string, int) {
	items := readItems(in)
	m := newPickModel(st, header, prompt, items)
	if snapshot || tty == nil {
		return "", pickNoTTY // non-interactive: caller falls back
	}
	p := tea.NewProgram(m, tea.WithInput(tty), tea.WithOutput(tty))
	res, err := p.Run()
	if err != nil {
		return "", pickNoTTY
	}
	fm := res.(pickModel)
	if fm.cancelled || fm.selected == "" {
		return "", pickCancelled
	}
	return fm.selected, pickSelected
}
