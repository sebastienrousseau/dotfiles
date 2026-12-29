// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
//
// costruns.go — `dot ai cost show --runs`: how the runs in the run log went,
// per agent, and the latest ones that failed. Read with the sqlite3 CLI.
package main

import (
	"fmt"
	"io"
	"sort"
	"strconv"
	"strings"
	"time"
)

const maxFailedRuns = 10

// agentRunsJSON: the runs of one agent. FilesChanged and WroteNothing are
// what the agent's launcher logged; one that logs neither leaves 0.
type agentRunsJSON struct {
	Agent        string  `json:"agent"`
	Runs         int     `json:"runs"`
	Failed       int     `json:"failed"`
	TimedOut     int     `json:"timed_out"`
	WroteNothing int     `json:"wrote_nothing"`
	FilesChanged int     `json:"files_changed"`
	Seconds      float64 `json:"seconds"`
	CostUSD      float64 `json:"cost_usd"`
}

type failedRunJSON struct {
	Time     string  `json:"time"`
	Agent    string  `json:"agent"`
	Project  string  `json:"project"`
	Exit     int     `json:"exit"`
	TimedOut bool    `json:"timed_out"`
	Seconds  float64 `json:"seconds"`
}

type runsJSON struct {
	Agents []agentRunsJSON `json:"agents"`
	Failed []failedRunJSON `json:"failed"`
}

// runColumns: what a report needs of a run, in this order. The project comes
// last, so that a `|` in it splits nothing.
var runColumns = []string{"ts", "delegate", "exit_code", "timed_out", "wrote_nothing", "files_changed",
	"duration_secs", "cost_usd", "project"}

// runLogQuery: the runs from the day before start, newest first. A log that
// an older dot made lacks some columns: they read as 0.
func runLogQuery(db string, start time.Time) string {
	has := map[string]bool{}
	for _, name := range strings.Split(sqlite(db, "SELECT name FROM pragma_table_info('runs');"), "\n") {
		has[name] = true
	}
	cols := make([]string, len(runColumns))
	for i, name := range runColumns {
		cols[i] = "0"
		if has[name] {
			cols[i] = "replace(replace(COALESCE(" + name + ", 0), char(10), ' '), char(13), ' ')"
		}
	}
	return "SELECT " + strings.Join(cols, ", ") + " FROM runs WHERE ts >= '" +
		start.AddDate(0, 0, -1).UTC().Format("2006-01-02") + "' ORDER BY ts DESC, id DESC;"
}

// readRuns: how the runs on or after from (a local date) went.
func readRuns(db, from string, loc *time.Location) runsJSON {
	out := runsJSON{Agents: []agentRunsJSON{}, Failed: []failedRunJSON{}}
	start, err := time.ParseInLocation("2006-01-02", from, loc)
	if err != nil {
		return out
	}
	agents := map[string]*agentRunsJSON{}
	for _, ln := range strings.Split(sqlite(db, runLogQuery(db, start)), "\n") {
		f := strings.SplitN(ln, "|", len(runColumns))
		if len(f) != len(runColumns) || !plainAgent.MatchString(f[1]) {
			continue
		}
		t, err := time.Parse(time.RFC3339, f[0])
		if err != nil || t.In(loc).Format("2006-01-02") < from {
			continue
		}
		out.count(agents, f, t.In(loc))
	}
	for _, a := range agents {
		out.Agents = append(out.Agents, *a)
	}
	sort.Slice(out.Agents, func(i, j int) bool {
		a, b := out.Agents[i], out.Agents[j]
		return a.Runs > b.Runs || a.Runs == b.Runs && a.Agent < b.Agent
	})
	return out
}

// runsReport: how the logged runs went, or nil when that was not asked for.
func (o costOpts) runsReport(db, from string, loc *time.Location) *runsJSON {
	if !o.runs {
		return nil
	}
	runs := readRuns(db, from, loc)
	return &runs
}

// count adds one row of the log, made at t, to its agent and the failures.
func (r *runsJSON) count(agents map[string]*agentRunsJSON, f []string, t time.Time) {
	a := agents[f[1]]
	if a == nil {
		a = &agentRunsJSON{Agent: f[1]}
		agents[f[1]] = a
	}
	exit, timedOut, nothing := atoi(f[2]), atoi(f[3]) != 0, atoi(f[4]) != 0
	seconds, _ := strconv.ParseFloat(f[6], 64)
	usd, _ := strconv.ParseFloat(f[7], 64)
	a.Runs++
	a.FilesChanged += atoi(f[5])
	a.Seconds += seconds
	a.CostUSD += usd
	if timedOut {
		a.TimedOut++
	}
	if nothing {
		a.WroteNothing++
	}
	if exit == 0 && !timedOut {
		return
	}
	a.Failed++
	if len(r.Failed) < maxFailedRuns {
		r.Failed = append(r.Failed, failedRunJSON{Time: t.Format(time.RFC3339), Agent: f[1], Project: f[8],
			Exit: exit, TimedOut: timedOut, Seconds: seconds})
	}
}

// atoi: the number in s, 0 when it is none.
func atoi(s string) int {
	n, _ := strconv.Atoi(s)
	return n
}

func printRuns(out io.Writer, runs runsJSON, days int) {
	if len(runs.Agents) == 0 {
		fmt.Fprintf(out, "No runs in the run log in the %s.\n", span(days))
		return
	}
	cols := "%-14s %6s %7s %8s %8s %7s %9s %10s\n"
	fmt.Fprintf(out, cols, "AGENT", "RUNS", "FAILED", "TIMEOUT", "NO EDIT", "FILES", "AVERAGE", "LOGGED")
	for _, a := range runs.Agents {
		fmt.Fprintf(out, cols, padTo(a.Agent, 14), itoa(a.Runs), itoa(a.Failed), itoa(a.TimedOut), itoa(a.WroteNothing),
			itoa(a.FilesChanged), fmt.Sprintf("%.1fs", a.Seconds/float64(a.Runs)), money(a.CostUSD))
	}
	if len(runs.Failed) > 0 {
		fmt.Fprintf(out, "\nLatest runs that failed:\n")
	}
	for _, f := range runs.Failed {
		how := "exit " + itoa(f.Exit)
		if f.TimedOut {
			how = "timed out"
		}
		fmt.Fprintf(out, "  %s  %-14s %-10s %7.1fs  %s\n", strings.Replace(f.Time[:16], "T", " ", 1), padTo(f.Agent, 14), how,
			f.Seconds, oneLine(f.Project))
	}
	fmt.Fprintf(out, "\nFrom the run log, over the %s. LOGGED is the cost the agent's launcher wrote down.\n", span(days))
}

// span: the window in words.
func span(days int) string {
	if days == 1 {
		return "last 1 day"
	}
	return fmt.Sprintf("last %d days", days)
}
