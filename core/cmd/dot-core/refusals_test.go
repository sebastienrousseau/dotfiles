//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"flag"
	"path/filepath"
	"testing"
)

// TestAnInvalidCommandLineSaysWhy pins the message for each invalid command line, in the
// order the checks run.
func TestAnInvalidCommandLineSaysWhy(t *testing.T) {
	const explicit = "DOT_E_POLICY: command requires an explicit plugin or plan ID"
	const oneFlag = "DOT_E_POLICY: select exactly one assurance flag"
	const rootRequired = "DOT_E_POLICY: explicit root required"
	root := filepath.Join(t.TempDir(), "missing")
	for _, c := range []struct {
		want string
		args []string
	}{
		{"usage: dot-core init|register|apply|status|plan-id|recover|retry-effects|rollback|archive|discard-abandoned --root NEW_DEMO_DIRECTORY [--plugin ABSOLUTE_BINARY] [--assurance audit|process] [--allow-audit-plugin|--require-process-sandbox] [--plan-id SHA256]", nil},
		{`DOT_E_PROTOCOL: unknown command "remove"`, []string{"remove", "--root", root}},
		{`DOT_E_PROTOCOL: unknown command "--root"`, []string{"--root", root}},
		{"flag provided but not defined: -plugin", []string{"apply", "--root", root, "--plugin", "/x"}},
		{flag.ErrHelp.Error(), []string{"status", "--help"}},
		{rootRequired, []string{"status"}},
		{rootRequired, []string{"register"}},
		{rootRequired, []string{"status", "--root", root, "extra"}},
		{explicit, []string{"register", "--root", root}},
		{explicit, []string{"register", "--root", root, "--assurance", "none"}},
		{explicit, []string{"archive", "--root", root}},
		{"DOT_E_POLICY: unsupported assurance", []string{"register", "--root", root, "--plugin", "/x", "--assurance", "none"}},
		{oneFlag, []string{"apply", "--root", root}},
		{oneFlag, []string{"apply", "--root", root, "--allow-audit-plugin", "--require-process-sandbox"}},
		{"DOT_E_POLICY: absolute new directory required", []string{"init", "--root", "relative"}},
		{"DOT_E_POLICY: absolute root required", []string{"status", "--root", "relative"}},
	} {
		if err := run(c.args); err == nil || err.Error() != c.want {
			t.Errorf("%q: got error %v, want %q", c.args, err, c.want)
		}
	}
}
