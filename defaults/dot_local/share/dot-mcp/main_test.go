// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// TestEachSubcommandHasItsExitCode covers every subcommand branch and the exit code each returns.
func TestEachSubcommandHasItsExitCode(t *testing.T) {
	tests := []struct {
		name     string
		args     []string
		stdin    string
		stdout   any // io.Writer override, nil for a buffer
		wantCode int
		wantOut  string
		wantErr  string
	}{
		{name: "no arguments", wantCode: 2, wantErr: "missing subcommand"},
		{name: "help", args: []string{"--help"}, wantOut: usage},
		{name: "help, short", args: []string{"-h"}, wantOut: usage},
		{name: "version", args: []string{"--version"}, wantOut: "dot-mcp " + version},
		{name: "version short flag", args: []string{"-v"}, wantOut: "dot-mcp " + version},
		{name: "version subcommand", args: []string{"version"}, wantOut: "dot-mcp " + version},
		{name: "unknown subcommand", args: []string{"listen"}, wantCode: 2, wantErr: "unsupported subcommand"},
		{
			name:    "serve answers a handshake",
			args:    []string{"serve"},
			stdin:   initFrame + "\n",
			wantOut: `"protocolVersion"`,
		},
		{name: "serve on an empty stream exits cleanly", args: []string{"serve"}},
		{name: "tools prints the manifest", args: []string{"tools"}, wantOut: `"dotfiles-mcp"`},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var out, errbuf strings.Builder
			code := dispatch(tc.args, strings.NewReader(tc.stdin), &out, &errbuf)
			if code != tc.wantCode {
				t.Fatalf("exit code = %d, want %d (stderr: %s)", code, tc.wantCode, errbuf.String())
			}
			if tc.wantOut != "" && !strings.Contains(out.String(), tc.wantOut) {
				t.Fatalf("stdout = %q, want it to contain %q", out.String(), tc.wantOut)
			}
			if tc.wantErr != "" && !strings.Contains(errbuf.String(), tc.wantErr) {
				t.Fatalf("stderr = %q, want it to contain %q", errbuf.String(), tc.wantErr)
			}
		})
	}
}

// TestDispatchReportsFailures covers the two error returns: a serve session
// whose peer has gone, and a manifest that cannot be written.
func TestDispatchReportsFailures(t *testing.T) {
	var errbuf strings.Builder
	code := dispatch([]string{"serve"}, strings.NewReader(initFrame+"\n"),
		errWriter{err: errors.New("broken pipe")}, &errbuf)
	if code != 1 || !strings.Contains(errbuf.String(), "dot-mcp serve:") {
		t.Fatalf("code = %d, stderr = %q", code, errbuf.String())
	}

	errbuf.Reset()
	code = dispatch([]string{"tools"}, strings.NewReader(""),
		errWriter{err: errors.New("broken pipe")}, &errbuf)
	if code != 1 || !strings.Contains(errbuf.String(), "dot-mcp tools:") {
		t.Fatalf("code = %d, stderr = %q", code, errbuf.String())
	}
}

// TestMainExitsWithTheDispatchCode covers main() through the exit seam, the
// one call that cannot run for real inside a test binary.
func TestMainExitsWithTheDispatchCode(t *testing.T) {
	origExit := exit
	t.Cleanup(func() { exit = origExit })
	got := -1
	exit = func(code int) { got = code }
	main() // no subcommand: the test binary's own arguments are not ours
	if got != 2 {
		t.Fatalf("exit code = %d, want 2", got)
	}
}

// TestVersionIsSemver pins the shape of the release string that reaches
// clients through initialize: the build injects dotfiles_version from
// defaults/.chezmoidata.toml, which must be a bare semver; a binary built
// without it says "dev".
func TestVersionIsSemver(t *testing.T) {
	semver := regexp.MustCompile(`^\d+\.\d+\.\d+$`)
	if version != "dev" && !semver.MatchString(version) {
		t.Fatalf("version = %q, want \"dev\" or a bare semver", version)
	}
	data, err := os.ReadFile(filepath.Join(repoRootFromTest(t), "defaults", ".chezmoidata.toml"))
	if err != nil {
		t.Fatal(err)
	}
	m := regexp.MustCompile(`(?m)^dotfiles_version = "([^"]+)"`).FindSubmatch(data)
	if m == nil || !semver.Match(m[1]) {
		t.Fatalf("dotfiles_version, which the build injects, is not a bare semver: %q", m)
	}
}
