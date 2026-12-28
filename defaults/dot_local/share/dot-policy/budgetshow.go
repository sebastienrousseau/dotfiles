// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os/exec"
	"sort"
	"strconv"
	"strings"
	"time"
)

const budgetSchema = "agent/budget.v1"

// budgetLine is one cap and what is spent of it. LimitUSD is nil without a
// cap, SpentUSD when the spend cannot be read.
type budgetLine struct {
	LimitUSD *float64 `json:"limit_usd"`
	SpentUSD *float64 `json:"spent_usd"`
	State    string   `json:"state"`
}

type sessionSpend struct {
	Agent    string  `json:"agent"`
	Session  string  `json:"session"`
	SpentUSD float64 `json:"spent_usd"`
	State    string  `json:"state"`
}

// budgetReport is `dot agent budget show --json`.
type budgetReport struct {
	Schema          string         `json:"schema"`
	Policy          string         `json:"policy"`
	Daily           budgetLine     `json:"daily"`
	SessionLimitUSD *float64       `json:"session_limit_usd"`
	Sessions        []sessionSpend `json:"sessions"`
}

// runBudget is `dot-policy budget [--json] [--policy F]`: the policy's caps,
// today's spend, and that of each session heard from today, judged as the
// prompt check judges them. 1 when a cap is set and the spend cannot be
// read, which is when prompts are blocked.
func runBudget(args []string, out, errw io.Writer, getenv func(string) string) int {
	var o opts
	fs := flag.NewFlagSet("budget", flag.ContinueOnError)
	fs.SetOutput(errw)
	asJSON := fs.Bool("json", false, "print "+budgetSchema)
	fs.StringVar(&o.policy, "policy", "", "policy file")
	if fs.Parse(args) != nil || fs.NArg() > 0 {
		return 2
	}
	path := policyPath(o, getenv)
	p, err := LoadPolicy(path)
	if errors.Is(err, ErrNoPolicy) {
		p, err = &Policy{}, nil
	}
	if err != nil {
		fmt.Fprintf(errw, "%s: %v\n", path, err)
		return 1
	}
	rep, spendErr := readBudget(p.Budget, path, getenv)
	if *asJSON {
		_ = json.NewEncoder(out).Encode(rep)
	} else {
		printBudget(out, rep)
	}
	if spendErr != nil {
		fmt.Fprintf(errw, "the spend could not be read: %v\n", spendErr)
		if p.Budget.set() {
			fmt.Fprintln(errw, "a budget is set, so prompts are blocked until it can")
			return 1
		}
	}
	return 0
}

func readBudget(b BudgetRules, path string, getenv func(string) string) (budgetReport, error) {
	rep := budgetReport{Schema: budgetSchema, Policy: path, Daily: budgetLine{LimitUSD: limitOf(b.DailyUSD), State: "unknown"},
		SessionLimitUSD: limitOf(b.SessionUSD), Sessions: []sessionSpend{}}
	s, err := spendOf(getenv, "-/-") // a session nobody has: only today's total
	if err != nil {
		return rep, err
	}
	rep.Daily.SpentUSD, rep.Daily.State = &s.Today, budgetState(b.DailyUSD, s.Today)
	rep.Sessions, err = sessionSpends(b.SessionUSD, getenv)
	return rep, err
}

func limitOf(usd float64) *float64 {
	if usd <= 0 {
		return nil
	}
	return &usd
}

// budgetState is what the prompt check would say of spent against limit:
// ok, warning or spent; none without a limit.
func budgetState(limit, spent float64) string {
	if limit <= 0 {
		return "none"
	}
	switch block, warn := DecideBudget(BudgetRules{DailyUSD: limit}, Spend{Today: spent}); {
	case block != "":
		return "spent"
	case warn != "":
		return "warning"
	}
	return "ok"
}

// sessionSpends is each session with spend today, and what it cost over the
// window the prompt check adds up (30 days), dearest first.
func sessionSpends(limit float64, getenv func(string) string) ([]sessionSpend, error) {
	out := []sessionSpend{}
	today, err := costBySession(getenv, "1")
	if err != nil {
		return out, err
	}
	all, err := costBySession(getenv, "30")
	if err != nil {
		return out, err
	}
	for key := range today {
		agent, session, _ := strings.Cut(key, "/")
		out = append(out, sessionSpend{agent, session, all[key], budgetState(limit, all[key])})
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].SpentUSD != out[j].SpentUSD {
			return out[i].SpentUSD > out[j].SpentUSD
		}
		return out[i].Agent+out[i].Session < out[j].Agent+out[j].Session
	})
	return out, nil
}

// costBySession runs dot-ai-tui cost --by session --tsv over the last days;
// a seam for tests.
var costBySession = func(getenv func(string) string, days string) (map[string]float64, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	var out bytes.Buffer
	cmd := exec.CommandContext(ctx, tuiBin(getenv), "cost", "--by", "session", "--days", days, "--tsv")
	cmd.Stdout = &out
	if err := cmd.Run(); err != nil {
		return nil, fmt.Errorf("%s: %w", tuiBin(getenv), err)
	}
	costs := map[string]float64{}
	for _, line := range strings.Split(strings.TrimSpace(out.String()), "\n") {
		key, usd, _ := strings.Cut(line, "\t")
		if f, err := strconv.ParseFloat(usd, 64); err == nil {
			costs[key] = f
		}
	}
	return costs, nil
}

func printBudget(out io.Writer, rep budgetReport) {
	fmt.Fprintf(out, "%-10s %s\n", "policy", rep.Policy)
	fmt.Fprintf(out, "%-10s %s\n", "today", budgetText(rep.Daily.LimitUSD, rep.Daily.SpentUSD, rep.Daily.State))
	if rep.SessionLimitUSD == nil {
		fmt.Fprintf(out, "%-10s no cap\n", "a session")
	} else {
		fmt.Fprintf(out, "%-10s capped at $%.2f\n", "a session", *rep.SessionLimitUSD)
	}
	for i := range rep.Sessions {
		s := &rep.Sessions[i]
		fmt.Fprintf(out, "  %s/%s  %s\n", s.Agent, s.Session, budgetText(rep.SessionLimitUSD, &s.SpentUSD, s.State))
	}
}

// budgetText is "$4.10 of $5.00 (82%, warning)", with what is not known or
// not capped said instead.
func budgetText(limit, spent *float64, state string) string {
	text := "spend unknown"
	if spent != nil {
		text = fmt.Sprintf("$%.2f", *spent)
	}
	switch {
	case limit == nil:
		return text + ", no cap"
	case spent == nil:
		return fmt.Sprintf("%s, cap $%.2f", text, *limit)
	}
	return fmt.Sprintf("%s of $%.2f (%.0f%%, %s)", text, *limit, 100**spent / *limit, state)
}
