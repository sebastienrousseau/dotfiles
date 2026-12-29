// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"strings"
	"testing"
)

func TestShowPrintsTheRulesInForce(t *testing.T) {
	f := newFixture(t, samplePolicy)
	f.env["DOT_AGENT_PROFILE"] = "apply"
	code, out, _ := f.run("", "show", "--agent", "codex")
	want := "policy          " + f.home + "/.config/dotfiles/ai-policy.toml\n" +
		"modes           apply, ask (default ask)\n" +
		"active          apply, for codex\n" +
		"tools           read, search, shell\n" +
		"tools_deny      mcp__github__*\n" +
		"paths_allow     {cwd}/**, /tmp/**\n" +
		"paths_deny      ~/.ssh/**, **/.env\n" +
		"hosts_allow     github.com, *.github.com\n" +
		"commands_deny   rm -rf *, git push --force*, sudo *\n"
	if code != 0 || out != want {
		t.Fatalf("apply for codex: %d\n%s\nwant\n%s", code, out, want)
	}
	if _, out, _ := f.run("", "show", "--mode", "ask"); !strings.Contains(out, "active          ask, for claude\ntools           read, search\n") {
		t.Fatalf("--mode: %q", out)
	}
}

func TestShowWithoutAPolicy(t *testing.T) {
	code, out, _ := newFixture(t, "").run("", "show")
	if code != 0 || !strings.HasSuffix(out, "ai-policy.toml: none, so nothing is enforced\n") {
		t.Fatalf("no policy: %d %q", code, out)
	}
}

func TestShowSaysWhyItCannot(t *testing.T) {
	for _, tc := range []struct {
		name, policy string
		args         []string
		code         int
		stderr       string
	}{
		{"an undefined mode", samplePolicy, []string{"--mode", "nope"}, 1, `mode "nope" has no rules`},
		{"invalid", "schema = \"x\"\n", nil, 1, `schema is "x"`},
		{"a bad flag", samplePolicy, []string{"--nope"}, 2, "nope"},
	} {
		code, _, errw := newFixture(t, tc.policy).run("", append([]string{"show"}, tc.args...)...)
		if code != tc.code || !strings.Contains(errw, tc.stderr) {
			t.Errorf("%s: %d %q, want %d and %q", tc.name, code, errw, tc.code, tc.stderr)
		}
	}
}
