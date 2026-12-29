// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// declaredCommands returns the commands in the CLI's own table.
func declaredCommands(t *testing.T) map[string]bool {
	t.Helper()
	table, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "lib", "dot", "data", "commands.txt"))
	if err != nil {
		t.Skipf("command table not reachable from this module: %v", err)
	}
	declared := map[string]bool{}
	for _, line := range strings.Split(string(table), "\n") {
		if f := strings.Split(line, "|"); len(f) > 1 && f[0] == "cmd" {
			declared[f[1]] = true
		}
	}
	return declared
}

// spelling returns the words of a `dot` action that name its command: the
// ones before the first flag or the tool's own name.
func spelling(act controlAction, toolName string) string {
	end := slices.IndexFunc(act.args, func(a string) bool { return strings.HasPrefix(a, "-") || a == toolName })
	if end < 0 {
		end = len(act.args)
	}
	return strings.Join(act.args[:end], " ")
}

// TestToolActionsRunDeclaredDotCommands: every Control Centre action that
// runs `dot` names a command the CLI declares (lib/dot/data/commands.txt).
// The cockpit used to run `dot ai mcp doctor`, which is not a command:
// dot ai handed "mcp doctor" to Claude as a prompt.
func TestToolActionsRunDeclaredDotCommands(t *testing.T) {
	declared := declaredCommands(t)
	for _, tl := range []tool{{name: "corralctl"}, {name: "passmcp"}, {name: "draft"}, {name: "claude", bin: "claude"}} {
		for _, act := range toolActions(tl) {
			words := spelling(act, tl.name)
			// corralctl's own words pass through `dot ai corral` unchanged.
			if act.bin != "dot" || strings.HasPrefix(words, "ai corral") {
				continue
			}
			if !declared[words] {
				t.Errorf("%s action %q runs `dot %s`, which is not a declared command", tl.name, act.label, words)
			}
		}
	}
}
