// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"encoding/json"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// runsDB: a run log with the columns named, one row per string of values.
func runsDB(t *testing.T, columns string, rows ...string) string {
	t.Helper()
	if _, err := exec.LookPath("sqlite3"); err != nil {
		t.Skip("sqlite3 is not installed")
	}
	db := filepath.Join(t.TempDir(), "dotfiles-ai.db")
	sql := "CREATE TABLE runs (id INTEGER PRIMARY KEY AUTOINCREMENT, " + columns + ");"
	for _, r := range rows {
		sql += "INSERT INTO runs (" + columns + ") VALUES (" + r + ");"
	}
	if out, err := exec.Command("sqlite3", "-batch", "-init", "/dev/null", db, sql).CombinedOutput(); err != nil {
		t.Fatalf("%v: %s", err, out)
	}
	return db
}

const fullRunLog = "ts, delegate, project, exit_code, timed_out, wrote_nothing, files_changed, duration_secs, cost_usd"

func runsFixture(t *testing.T) costRoots {
	rt := testRoots(t)
	rt.runlog = runsDB(t, fullRunLog,
		"'2026-11-09T08:00:00Z', 'vibe', 'site', 0, 0, 0, 3, 10, 0.25",
		"'2026-11-09T09:00:00Z', 'vibe', 'a|b'||char(10)||'c', 2, 0, 1, 0, 20, 0.05",
		"'2026-11-09T09:30:00Z', 'vibe', 'site', 124, 1, 0, 1, 60, 0",
		"'2026-11-09T09:45:00Z', 'claude', 'site', 0, 0, 0, 0, 4.5, 0",
		"'2026-09-01T09:00:00Z', 'vibe', 'old', 1, 0, 0, 9, 1, 9",
		"'not a time', 'vibe', 'x', 1, 0, 0, 9, 1, 9",
		"'2026-11-09T09:00:00Z', 'a b', 'x', 1, 0, 0, 9, 1, 9")
	return rt
}

func TestRunsReportSaysHowRunsWent(t *testing.T) {
	out, err := runReport(t, runsFixture(t), "--runs")
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{
		"vibe                3       2        1        1       4     30.0s      $0.30\n",
		"claude              1       0        0        0       0      4.5s      $0.00\n",
		"Latest runs that failed:\n  2026-11-09 09:30  vibe           timed out     60.0s  site\n" +
			"  2026-11-09 09:00  vibe           exit 2        20.0s  a|b c\n",
		"over the last 30 days",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("no %q in:\n%s", want, out)
		}
	}
	if strings.Contains(out, "old") || strings.Contains(out, "a b") {
		t.Errorf("a run that should not count:\n%s", out)
	}
}

func TestRunsReportAsJSON(t *testing.T) {
	out, err := runReport(t, runsFixture(t), "--runs", "--json")
	if err != nil {
		t.Fatal(err)
	}
	var rep costReportJSON
	if err := json.Unmarshal([]byte(out), &rep); err != nil {
		t.Fatal(err)
	}
	if rep.Runs == nil || len(rep.Runs.Agents) != 2 {
		t.Fatalf("runs: %s", out)
	}
	vibe := agentRunsJSON{Agent: "vibe", Runs: 3, Failed: 2, TimedOut: 1, WroteNothing: 1, FilesChanged: 4, Seconds: 90}
	vibe.CostUSD = rep.Runs.Agents[0].CostUSD
	if rep.Runs.Agents[0] != vibe {
		t.Errorf("vibe: %+v", rep.Runs.Agents[0])
	}
	second := failedRunJSON{Time: "2026-11-09T09:00:00Z", Agent: "vibe", Project: "a|b c", Exit: 2, Seconds: 20}
	if rep.Runs.Failed[1] != second {
		t.Errorf("failed: %+v", rep.Runs.Failed[1])
	}
}

func TestRunsAreReportedOnlyWhenAskedFor(t *testing.T) {
	if out, _ := runReport(t, runsFixture(t), "--json"); strings.Contains(out, `"runs"`) {
		t.Errorf("runs, though not asked for: %s", out)
	}
}

// The log that `dot ai run` itself makes has fewer columns.
func TestRunsReportReadsAShortLog(t *testing.T) {
	db := runsDB(t, "ts, delegate, project, exit_code, duration_secs", "'2026-11-09T09:00:00Z', 'kimi', 'p', 1, 2")
	runs := readRuns(db, "2026-11-01", time.UTC)
	if len(runs.Agents) != 1 || runs.Agents[0].Failed != 1 || runs.Agents[0].FilesChanged != 0 || runs.Failed[0].TimedOut {
		t.Errorf("%+v", runs)
	}
}

func TestRunsReportKeepsTheLatestFailures(t *testing.T) {
	rows := make([]string, 0, 12)
	for _, m := range strings.Fields("10 11 12 13 14 15 16 17 18 19 20 21") {
		rows = append(rows, "'2026-11-09T09:"+m+":00Z', 'vibe', 'p', 1, 1")
	}
	runs := readRuns(runsDB(t, "ts, delegate, project, exit_code, duration_secs", rows...), "2026-11-01", time.UTC)
	if len(runs.Failed) != maxFailedRuns || runs.Failed[0].Time != "2026-11-09T09:21:00Z" || runs.Agents[0].Failed != 12 {
		t.Errorf("%+v", runs)
	}
}

func TestNoRunsSaysSo(t *testing.T) {
	rt := testRoots(t)
	rt.runlog = filepath.Join(t.TempDir(), "missing.db")
	out, err := runReport(t, rt, "--runs", "--days", "1")
	if err != nil || out != "No runs in the run log in the last 1 day.\n" {
		t.Errorf("%v %q", err, out)
	}
	if got := readRuns(rt.runlog, "no date", time.UTC); len(got.Agents) != 0 {
		t.Errorf("a date that is none: %+v", got)
	}
}
