// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"encoding/json"
	"errors"
	"os"
	"strings"
	"testing"
)

func withSessions(t *testing.T, byDays map[string]map[string]float64, err error) {
	t.Helper()
	old := costBySession
	costBySession = func(_ func(string) string, days string) (map[string]float64, error) { return byDays[days], err }
	t.Cleanup(func() { costBySession = old })
}

func TestBudgetShowJudgesAsThePromptCheckDoes(t *testing.T) {
	f := newFixture(t, budgetPolicy) // $5 a day, $2 a session
	withSpend(t, Spend{Today: 4.1}, nil)
	withSessions(t, map[string]map[string]float64{
		"1":  {"claude/a": 0.1, "codex/b": 3, "claude/c": 1},
		"30": {"claude/a": 1.7, "codex/b": 3, "claude/c": 1, "claude/old": 9},
	}, nil)
	code, out, errs := f.run("", "budget")
	want := "today      $4.10 of $5.00 (82%, warning)\n" +
		"a session  capped at $2.00\n" +
		"  codex/b  $3.00 of $2.00 (150%, spent)\n" +
		"  claude/a  $1.70 of $2.00 (85%, warning)\n" +
		"  claude/c  $1.00 of $2.00 (50%, ok)\n"
	if _, rest, _ := strings.Cut(out, "\n"); code != 0 || errs != "" || rest != want {
		t.Fatalf("%d %q\n%s", code, errs, out)
	}
	_, out, _ = f.run("", "budget", "--json")
	var rep budgetReport
	if err := json.Unmarshal([]byte(out), &rep); err != nil {
		t.Fatal(err)
	}
	if rep.Schema != "agent/budget.v1" || *rep.Daily.LimitUSD != 5 || *rep.SessionLimitUSD != 2 ||
		len(rep.Sessions) != 3 || rep.Sessions[0] != (sessionSpend{"codex", "b", 3, "spent"}) {
		t.Fatalf("%s", out)
	}
}

func TestBudgetShowWithoutAPolicyHasNoCaps(t *testing.T) {
	f := newFixture(t, "")
	withSpend(t, Spend{Today: 4.1}, nil)
	withSessions(t, map[string]map[string]float64{"1": {"claude/a": 1}, "30": {"claude/a": 2}}, nil)
	code, out, _ := f.run("", "budget")
	for _, want := range []string{"today      $4.10, no cap\n", "a session  no cap\n", "  claude/a  $2.00, no cap\n"} {
		if code != 0 || !strings.Contains(out, want) {
			t.Errorf("%d: missing %q in\n%s", code, want, out)
		}
	}
}

func TestSessionsThatCostTheSameStandByName(t *testing.T) {
	same := map[string]float64{"codex/b": 1, "claude/c": 1, "claude/a": 1, "aider/z": 2}
	withSessions(t, map[string]map[string]float64{"1": same, "30": same}, nil)
	got, err := sessionSpends(0, os.Getenv)
	names := ""
	for _, s := range got {
		names += s.Agent + "/" + s.Session + " "
	}
	if err != nil || names != "aider/z claude/a claude/c codex/b " {
		t.Fatalf("%q %v", names, err)
	}
}

func TestSessionsNeedTheReportOfBothSpans(t *testing.T) {
	old := costBySession
	t.Cleanup(func() { costBySession = old })
	for _, fails := range []string{"1", "30"} {
		costBySession = func(_ func(string) string, days string) (map[string]float64, error) {
			if days == fails {
				return nil, errors.New("no report")
			}
			return map[string]float64{"claude/a": 1}, nil
		}
		if got, err := sessionSpends(0, os.Getenv); err == nil || len(got) != 0 {
			t.Errorf("%s days: %v %v", fails, got, err)
		}
	}
}

func TestBudgetShowSaysWhenTheSpendIsUnread(t *testing.T) {
	f := newFixture(t, budgetPolicy)
	withSpend(t, Spend{}, errors.New("no such binary"))
	code, out, errs := f.run("", "budget")
	if code != 1 || !strings.Contains(out, "today      spend unknown, cap $5.00\n") ||
		!strings.Contains(errs, "no such binary") || !strings.Contains(errs, "prompts are blocked") {
		t.Fatalf("%d %q %q", code, out, errs)
	}
	_, out, _ = f.run("", "budget", "--json")
	if !strings.Contains(out, `"daily":{"limit_usd":5,"spent_usd":null,"state":"unknown"}`) ||
		!strings.Contains(out, `"sessions":[]`) {
		t.Fatalf("%s", out)
	}
}

func TestBudgetShowFailsOnlyWhenPromptsAreBlocked(t *testing.T) {
	withSpend(t, Spend{}, errors.New("no such binary"))
	// Without a cap nothing is blocked, so it is not a failure.
	if code, out, _ := newFixture(t, "").run("", "budget"); code != 0 || !strings.Contains(out, "today      spend unknown, no cap\n") {
		t.Fatalf("%d %q", code, out)
	}
	withSpend(t, Spend{Today: 1}, nil)
	withSessions(t, nil, errors.New("no sessions"))
	if code, _, errs := newFixture(t, budgetPolicy).run("", "budget"); code != 1 || !strings.Contains(errs, "no sessions") {
		t.Fatalf("%d %q", code, errs)
	}
}

func TestBudgetShowRefusesABadPolicyAndArguments(t *testing.T) {
	if code, _, errs := newFixture(t, "nonsense =").run("", "budget"); code != 1 || errs == "" {
		t.Fatalf("%d %q", code, errs)
	}
	for _, bad := range [][]string{{"budget", "--nope"}, {"budget", "word"}} {
		if code, _, _ := newFixture(t, "").run("", bad...); code != 2 {
			t.Errorf("%v: %d", bad, code)
		}
	}
}

func TestCostBySessionRunsTheCostReport(t *testing.T) {
	f := newFixture(t, "")
	bin := f.write("bin/dot-ai-tui", "#!/bin/sh\nprintf '%s\\n' \"$*\" >\"$0.args\"\nprintf 'claude/a\\t1.5\\nodd line\\n'\n")
	if err := os.Chmod(bin, 0o755); err != nil {
		t.Fatal(err)
	}
	f.env["DOT_AI_TUI_BIN"] = bin
	costs, err := costBySession(func(k string) string { return f.env[k] }, "1")
	if err != nil || len(costs) != 1 || costs["claude/a"] != 1.5 {
		t.Fatalf("%v %v", costs, err)
	}
	if args, _ := os.ReadFile(bin + ".args"); string(args) != "cost --by session --days 1 --tsv\n" {
		t.Fatalf("args: %q", args)
	}
	f.env["DOT_AI_TUI_BIN"] = bin + "-missing"
	if _, err := costBySession(func(k string) string { return f.env[k] }, "1"); err == nil {
		t.Fatal("a missing binary gave costs")
	}
}
