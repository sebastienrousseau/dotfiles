// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
//
// dot-ai — the `dot ai` cockpit & btop-grade agentic control plane. Unifies
// the AI roster with corralctl (multi-forge workspace manager), passmcp (9-repo
// MCP security & risk-graph family), and draft (grounded research & C2PA
// synthesis). Every figure is sampled; energy and carbon read n/a.
package main

import (
	"fmt"
	"os"
	"os/exec"
	"strings"

	"github.com/charmbracelet/bubbles/cursor"
	"github.com/charmbracelet/bubbles/spinner"
	"github.com/charmbracelet/bubbles/textinput"
	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

type tool struct {
	name, bin, group string
	installed        bool
}

// The roster, in display order, is generated from plugins/ai/roster.toml:
// roster_gen.go.

// ── theme (Charm-flavoured) ─────────────────────────────────────────────────
var (
	// A colour for light backgrounds and one for dark, each at 4.5:1 or better
	// (contrast_test.go computes it). Text keeps the terminal's foreground.
	violet = lipgloss.AdaptiveColor{Light: "#6A3FE8", Dark: "#A58BFA"}
	mauve  = lipgloss.AdaptiveColor{Light: "#6B4BC4", Dark: "#B69CFF"}
	pink   = lipgloss.AdaptiveColor{Light: "#A8279B", Dark: "#EE6FF8"}
	green  = lipgloss.AdaptiveColor{Light: "#15702C", Dark: "#56D364"}
	amber  = lipgloss.AdaptiveColor{Light: "#8A5A00", Dark: "#F2C14E"}
	red    = lipgloss.AdaptiveColor{Light: "#B42318", Dark: "#FF7B7B"}
	muted  = lipgloss.AdaptiveColor{Light: "#5A5A75", Dark: "#A0A0BC"}
	faint  = lipgloss.AdaptiveColor{Light: "#64647C", Dark: "#9494AE"}
	border = lipgloss.AdaptiveColor{Light: "#7D7D92", Dark: "#7D7D92"}

	logoSt   = lipgloss.NewStyle().Bold(true).Reverse(true).Foreground(violet).Padding(0, 1)
	tagSt    = lipgloss.NewStyle().Foreground(mauve).Italic(true)
	titleSt  = lipgloss.NewStyle().Bold(true).Foreground(violet)
	chipOK   = lipgloss.NewStyle().Reverse(true).Foreground(green).Padding(0, 1).Bold(true)
	chipOff  = lipgloss.NewStyle().Reverse(true).Foreground(faint).Padding(0, 1)
	chipHold = lipgloss.NewStyle().Reverse(true).Foreground(red).Padding(0, 1).Bold(true)
	chipCost = lipgloss.NewStyle().Reverse(true).Foreground(amber).Padding(0, 1).Bold(true)
	groupSt  = lipgloss.NewStyle().Foreground(muted).Bold(true)
	okSt     = lipgloss.NewStyle().Foreground(green)
	offSt    = lipgloss.NewStyle().Foreground(faint)
	dimSt    = lipgloss.NewStyle().Foreground(muted)
	selSt    = lipgloss.NewStyle().Foreground(pink).Bold(true)
	youSt    = lipgloss.NewStyle().Foreground(mauve).Bold(true)
	botSt    = lipgloss.NewStyle().Foreground(green).Bold(true)
	errSt    = lipgloss.NewStyle().Foreground(red).Bold(true)
	bodySt   = lipgloss.NewStyle()
	panel    = lipgloss.NewStyle().Border(lipgloss.RoundedBorder()).BorderForeground(border).Padding(0, 1)
	panelHot = lipgloss.NewStyle().Border(lipgloss.RoundedBorder()).BorderForeground(violet).Padding(0, 1)
	keySt    = lipgloss.NewStyle().Foreground(mauve).Bold(true)
	keyDesc  = lipgloss.NewStyle().Foreground(faint)
)

// version is what `dot-ai-tui --version` prints. The build sets it to the
// framework version with -ldflags "-X main.version=<version>"
// (.chezmoitemplates/go-build-command). Unset, it is "dev".
var version = "dev"

const errPrefix = "error: "

type line struct {
	who  string
	text string
}

func clampi(v, lo, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

var execCommand = exec.Command

type refreshMsg struct {
	tools      []tool
	gatewayUp  bool
	gatewayMsg string
	costToday  string
	recent     []string
	ecoSnap    EcosystemSnapshot
}

type streamMsg struct {
	chunk string
	done  bool
	err   error
}

type model struct {
	tools         []tool
	cursor        int
	actionIdx     int
	gatewayUp     bool
	gatewayMsg    string
	costToday     string
	agents        agentsMsg
	recent        []string
	width, height int
	focus         string // "roster" | "input"
	input         textinput.Model
	spin          spinner.Model
	transcript    []line
	running       bool
	status        string
	style         string
	streamCh      chan streamMsg
	palSel        int
	aiModel       string
	runStart      int64
	hideBtop      bool
	refreshed     bool
	ecoSnap       EcosystemSnapshot
	cpuHist       []float64
	kill          pendingKill // armed by x, sent by a second x
	sessions      []AgentSession
	scanner       *sessionScanner
}

func newModel() model {
	t := make([]tool, len(roster))
	copy(t, roster)
	ti := textinput.New()
	ti.Placeholder = "ask the selected tool…  (/help · Tab to browse · 1-6 actions)"
	ti.Prompt = "❯ "
	ti.PromptStyle = lipgloss.NewStyle().Foreground(pink).Bold(true)
	ti.TextStyle = bodySt
	ti.PlaceholderStyle = lipgloss.NewStyle().Foreground(faint)
	ti.CharLimit = 2000
	if os.Getenv("DOTFILES_NO_MOTION") == "1" {
		ti.Cursor.SetMode(cursor.CursorStatic)
	}
	sp := newSpinner()
	sp.Style = lipgloss.NewStyle().Foreground(pink)
	snap := sampleEcosystem()
	hist := []float64{12, 24, 36, 28, 45, 32, 20, max(snap.TotalAICPU, 8)}
	return model{tools: t, focus: "roster", input: ti, spin: sp, ecoSnap: snap, cpuHist: hist, scanner: newSessionScanner()}
}

// Init starts the refresh, the session scan and the agent count; each
// sessionsMsg re-arms the tick.
func (m model) Init() tea.Cmd {
	return tea.Batch(refresh, textinput.Blink, scanSessions(m.scanner), loadAgents)
}

func (m model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.width, m.height = msg.Width, msg.Height
		m.input.Width = m.rightWidth() - 4
	case spinner.TickMsg:
		if m.running {
			var c tea.Cmd
			m.spin, c = m.spin.Update(msg)
			return m, c
		}
	case actionResultMsg:
		return m.handleActionResult(msg), nil
	case streamMsg:
		return m.handleStreamMsg(msg)
	case tea.KeyMsg:
		return m.handleKeyMsg(msg)
	default:
		return m.handleSample(msg)
	}
	return m, nil
}

func (m model) handleActionResult(msg actionResultMsg) model {
	m.running = false
	m.ecoSnap = sampleEcosystem()
	body := msg.output
	if body == "" && msg.err != nil {
		body = errPrefix + msg.err.Error()
	} else if body == "" {
		body = "(completed with no output)"
	}
	m.transcript = append(m.transcript,
		line{who: "sys", text: fmt.Sprintf("[%s · %s]", msg.tool, msg.label)},
		line{who: msg.tool, text: body},
	)
	m.status = msg.tool + " · " + msg.label + " done (press 0 to return to control centre)"
	return m
}

func (m model) handleStreamMsg(msg streamMsg) (tea.Model, tea.Cmd) {
	if len(m.transcript) == 0 {
		return m, nil
	}
	last := len(m.transcript) - 1
	if msg.err != nil {
		m.transcript[last].text = errPrefix + msg.err.Error()
		m.running, m.streamCh = false, nil
		return m, nil
	}
	if msg.chunk != "" {
		m.transcript[last].text += clean(msg.chunk)
	}
	if msg.done {
		m.transcript[last].text = strings.TrimSpace(m.transcript[last].text)
		if m.transcript[last].text == "" {
			m.transcript[last].text = "(no output — is the tool installed and authenticated?)"
		}
		m.running, m.streamCh = false, nil
		saveSession(m.transcript)
		if m.runStart > 0 && nowUnix()-m.runStart >= 8 {
			notify("dot ai · "+m.transcript[last].who, "reply ready")
		}
		m.runStart = 0
		return m, nil
	}
	return m, waitForChunk(m.streamCh)
}

func (m model) handleKeyMsg(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	switch msg.String() {
	case "ctrl+c":
		return m, tea.Quit
	case "tab":
		if m.focus == "roster" {
			return m.focusInput()
		}
		if len(m.palette()) > 0 {
			return m.updateInput(msg)
		}
		m.focus = "roster"
		m.input.Blur()
		return m, nil
	}
	if m.focus == "input" {
		return m.updateInput(msg)
	}
	return m.updateRoster(msg)
}

func (m model) updateRoster(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	k := msg.String()
	if m.kill.pid != 0 && k != "x" {
		m.kill = pendingKill{}
		m.status = "kill cancelled"
	}
	if nm, handled := m.updateRosterNav(k); handled {
		return nm, nil
	}
	if len(k) == 1 && k[0] >= '1' && k[0] <= '6' {
		idx := int(k[0] - '1')
		m.actionIdx = idx
		return m.triggerControlAction(idx)
	}
	return m.updateRosterHotkey(k)
}

func (m model) updateRosterNav(k string) (model, bool) {
	switch k {
	case "up", "k":
		if m.cursor > 0 {
			m.cursor--
			m.actionIdx = 0
		}
		return m, true
	case "down", "j":
		if m.cursor < len(m.tools)-1 {
			m.cursor++
			m.actionIdx = 0
		}
		return m, true
	case "left", "h":
		m.actionIdx = clampi(m.actionIdx-1, 0, 5)
		return m, true
	case "right", "l":
		m.actionIdx = clampi(m.actionIdx+1, 0, 5)
		return m, true
	case "0", "backspace":
		m.transcript = nil
		m.status = "console cleared → control centre"
		return m, true
	case "b":
		m.hideBtop = !m.hideBtop
		m.status = map[bool]string{true: "btop deck → hidden", false: "btop deck → visible"}[m.hideBtop]
		return m, true
	}
	return m, false
}

// jumpKeys are the roster keys that select an ecosystem tool.
var jumpKeys = map[string]string{"c": "corralctl", "v": "passmcp", "d": "draft"}

func (m model) updateRosterHotkey(k string) (tea.Model, tea.Cmd) {
	if name, ok := jumpKeys[k]; ok {
		return m.jumpToTool(name)
	}
	switch k {
	case "q", "esc":
		return m, tea.Quit
	case "enter":
		return m.openSelectedTool()
	case "/", "p":
		return m.startTyping(k)
	case "x":
		return m.terminateSelectedProcess()
	case "r":
		m.status = "refreshing…"
		return m, refresh
	case "i":
		return m, dotExec("install", m.tools[m.cursor].name)
	case "m":
		m.aiModel = nextModel(m.aiModel)
		m.status = "model → " + modelLabel(m.aiModel)
	case "s":
		return m, m.toggleGateway()
	}
	return m, nil
}

// openSelectedTool runs an ecosystem tool's selected action in the cockpit
// and hands the terminal to any other tool.
func (m model) openSelectedTool() (tea.Model, tea.Cmd) {
	t := m.tools[m.cursor]
	if t.group == "ecosystem" {
		return m.triggerControlAction(m.actionIdx)
	}
	return m, dotExec("start", t.name)
}

// startTyping focuses the chat input; "/" also opens the command palette.
func (m model) startTyping(k string) (tea.Model, tea.Cmd) {
	if k == "/" {
		m.input.SetValue("/")
	}
	return m.focusInput()
}

func (m model) focusInput() (tea.Model, tea.Cmd) {
	m.focus = "input"
	m.input.Focus()
	return m, textinput.Blink
}

func (m model) toggleGateway() tea.Cmd {
	if m.gatewayUp {
		return dotExec("gateway", "serve", "stop")
	}
	return dotExec("gateway", "serve")
}

func (m model) jumpToTool(name string) (tea.Model, tea.Cmd) {
	for i, t := range m.tools {
		if t.name == name {
			m.cursor = i
			m.actionIdx = 0
			break
		}
	}
	m.status = name + " control centre · refreshing…"
	return m, refresh
}

func (m model) triggerControlAction(idx int) (tea.Model, tea.Cmd) {
	t := m.tools[m.cursor]
	actions := toolActions(t)
	act := actions[clampi(idx, 0, len(actions)-1)]
	if act.focusInput {
		return m.focusInput()
	}
	if act.interactive {
		return m, dotExec("start", t.name)
	}
	m.running = true
	m.status = "running " + t.name + " · " + act.label + "…"
	return m, tea.Batch(startActionCmd(t.name, act), m.spin.Tick)
}

func (m model) updateInput(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	pal := m.palette()
	switch msg.String() {
	case "esc":
		if len(pal) > 0 {
			m.input.SetValue("")
			m.palSel = 0
			return m, nil
		}
		m.focus = "roster"
		m.input.Blur()
		return m, nil
	case "up", "ctrl+p":
		if len(pal) > 0 {
			m.palSel = clampi(m.palSel-1, 0, len(pal)-1)
			return m, nil
		}
	case "down", "ctrl+n":
		if len(pal) > 0 {
			m.palSel = clampi(m.palSel+1, 0, len(pal)-1)
			return m, nil
		}
	case "tab":
		if len(pal) > 0 {
			m.input.SetValue(pal[clampi(m.palSel, 0, len(pal)-1)].label + " ")
			m.palSel = 0
			return m, nil
		}
	case "enter":
		return m.submitInput(pal)
	}
	var c tea.Cmd
	m.input, c = m.input.Update(msg)
	m.palSel = 0
	return m, c
}

func (m model) submitInput(pal []paletteItem) (tea.Model, tea.Cmd) {
	if len(pal) > 0 {
		it := pal[clampi(m.palSel, 0, len(pal)-1)]
		m.input.SetValue("")
		m.palSel = 0
		if it.kind == "cockpit" {
			return m.handleSlash(it.label)
		}
		m.transcript = append(m.transcript, line{who: "sys",
			text: "opening " + m.tools[m.cursor].name + " session — " + it.label + " works there"})
		return m, dotExec("start", m.tools[m.cursor].name)
	}
	q := strings.TrimSpace(m.input.Value())
	if q == "" {
		return m, nil
	}
	m.input.SetValue("")
	if strings.HasPrefix(q, "/") {
		return m.handleSlash(q)
	}
	if m.running {
		return m, nil
	}
	t := m.tools[m.cursor]
	history := append([]line(nil), m.transcript...)
	m.transcript = append(m.transcript, line{who: "you", text: q}, line{who: t.name, text: ""})
	m.running, m.runStart = true, nowUnix()
	ch, cmd := startStream(t.name, m.style, m.aiModel, history, q)
	m.streamCh = ch
	return m, tea.Batch(cmd, m.spin.Tick)
}

func run() error {
	if len(os.Args) > 1 && os.Args[1] == "--version" {
		fmt.Println("dot-ai-tui", version)
		return nil
	}
	if len(os.Args) > 1 && os.Args[1] == "--log-event" {
		return logEventCLI(os.Args[2:])
	}
	if len(os.Args) > 1 && os.Args[1] == "watch" {
		return runWatch(os.Stdout)
	}
	if len(os.Args) > 1 && os.Args[1] == "cost" {
		return runCost(os.Args[2:], os.Stdout)
	}
	if os.Getenv("DOT_AI_SNAPSHOT") != "" {
		renderSnapshot()
		return nil
	}
	_, err := tea.NewProgram(newModel(), tea.WithAltScreen()).Run()
	return err
}

var (
	exit       = os.Exit
	runProgram = run
)

func main() {
	if err := runProgram(); err != nil {
		fmt.Fprintln(os.Stderr, "dot-ai-tui:", err)
		exit(1)
	}
}
