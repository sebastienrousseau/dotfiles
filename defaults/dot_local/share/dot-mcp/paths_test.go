// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"testing"
)

// fakeEnv builds an environment backed by literal maps: vars for lookups,
// files for stat. Nothing touches the real process environment, so the tests
// are order-independent and safe under -race.
func fakeEnv(vars map[string]string, files ...string) environment {
	present := map[string]bool{}
	for _, f := range files {
		present[f] = true
	}
	return environment{
		lookup: func(k string) (string, bool) { v, ok := vars[k]; return v, ok },
		home:   func() (string, error) { return vars["__home"], nil },
		stat: func(p string) (os.FileInfo, error) {
			if present[p] {
				return nil, nil
			}
			return nil, fs.ErrNotExist
		},
		lookPath: func(name string) (string, error) {
			if p, ok := vars["__path:"+name]; ok {
				return p, nil
			}
			return "", fs.ErrNotExist
		},
		isScript: func(p string) bool { _, ok := vars["__script:"+p]; return ok },
	}
}

// TestEnvironmentGetAndExists covers the two small accessors, including the
// empty-path short circuit that keeps a missing config from stat'ing "".
func TestEnvironmentGetAndExists(t *testing.T) {
	e := fakeEnv(map[string]string{"SET": "value"}, "/there")
	if got := e.get("SET"); got != "value" {
		t.Fatalf("get = %q", got)
	}
	if got := e.get("UNSET"); got != "" {
		t.Fatalf("unset key returned %q", got)
	}
	if !e.exists("/there") {
		t.Fatal("existing path reported missing")
	}
	if e.exists("/elsewhere") {
		t.Fatal("missing path reported present")
	}
	if e.exists("") {
		t.Fatal("empty path reported present")
	}
}

// TestTheRootMustHoldItsMarker covers the only resolution strategy: DOT_MCP_REPO_ROOT, and
// only when it holds rootMarker. The working directory is never searched (a
// cloned repo carrying the marker would otherwise choose the tree served),
// and neither is the chezmoi source directory.
func TestTheRootMustHoldItsMarker(t *testing.T) {
	marker := func(root string) string { return filepath.Join(root, rootMarker) }
	tests := []struct {
		name  string
		vars  map[string]string
		files []string
		want  string
	}{
		{
			name:  "explicit env is used",
			vars:  map[string]string{"DOT_MCP_REPO_ROOT": "/repo", "__wd": "/other", "__home": "/u"},
			files: []string{marker("/repo"), marker("/other")},
			want:  "/repo",
		},
		{
			name:  "env without the marker is ignored",
			vars:  map[string]string{"DOT_MCP_REPO_ROOT": "/bogus", "__wd": "/repo/sub/dir", "__home": "/u"},
			files: []string{marker("/repo")},
			want:  "",
		},
		{
			name:  "the working directory is never searched",
			vars:  map[string]string{"__wd": "/repo/a/b/c", "__home": "/u"},
			files: []string{marker("/repo"), marker("/repo/a/b/c")},
			want:  "",
		},
		{
			name:  "the chezmoi source directory is not a fallback",
			vars:  map[string]string{"__wd": "/nowhere", "__home": "/u"},
			files: []string{"/u/.local/share/chezmoi", marker("/u/.local/share/chezmoi")},
			want:  "",
		},
		{
			name: "nothing resolvable",
			vars: map[string]string{"__wd": "/nowhere", "__home": "/u"},
			want: "",
		},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if got := fakeEnv(tc.vars, tc.files...).repoRoot(); got != tc.want {
				t.Fatalf("repoRoot = %q, want %q", got, tc.want)
			}
		})
	}
}

// TestRepoRootSurvivesBrokenSeams covers the error branch of home, which a
// real process hits when HOME is unset in a daemon environment.
func TestRepoRootSurvivesBrokenSeams(t *testing.T) {
	e := fakeEnv(nil)
	e.home = func() (string, error) { return "", errors.New("no home") }
	if got := e.repoRoot(); got != "" {
		t.Fatalf("repoRoot = %q, want empty", got)
	}
	if got := e.configPath("NOPE", "x.json"); got != "" {
		t.Fatalf("configPath = %q, want empty", got)
	}
}

// TestAConfigIsFoundInEachLayout covers the override, both repository layouts, the deployed
// copy, and the fallback that names a canonical path for the error message.
func TestAConfigIsFoundInEachLayout(t *testing.T) {
	marker := filepath.Join("/repo", rootMarker)
	tests := []struct {
		name  string
		vars  map[string]string
		files []string
		want  string
	}{
		{
			name: "env override wins outright",
			vars: map[string]string{"MCP_POLICY_CONFIG": "/custom/policy.json", "__wd": "/", "__home": "/u"},
			want: "/custom/policy.json",
		},
		{
			name:  "checkout layout",
			vars:  map[string]string{"DOT_MCP_REPO_ROOT": "/repo", "__wd": "/", "__home": "/u"},
			files: []string{marker, "/repo/defaults/dot_config/dotfiles/mcp-policy.json"},
			want:  "/repo/defaults/dot_config/dotfiles/mcp-policy.json",
		},
		{
			name:  "chezmoi source layout",
			vars:  map[string]string{"DOT_MCP_REPO_ROOT": "/repo", "__wd": "/", "__home": "/u"},
			files: []string{marker, "/repo/dot_config/dotfiles/mcp-policy.json"},
			want:  "/repo/dot_config/dotfiles/mcp-policy.json",
		},
		{
			name:  "deployed home copy",
			vars:  map[string]string{"__wd": "/", "__home": "/u"},
			files: []string{"/u/.config/dotfiles/mcp-policy.json"},
			want:  "/u/.config/dotfiles/mcp-policy.json",
		},
		{
			name:  "nothing present falls back to the canonical path",
			vars:  map[string]string{"DOT_MCP_REPO_ROOT": "/repo", "__wd": "/", "__home": "/u"},
			files: []string{marker},
			want:  "/repo/defaults/dot_config/dotfiles/mcp-policy.json",
		},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got := fakeEnv(tc.vars, tc.files...).configPath("MCP_POLICY_CONFIG", "mcp-policy.json")
			if got != tc.want {
				t.Fatalf("configPath = %q, want %q", got, tc.want)
			}
		})
	}
}

// TestWellKnownPath covers both the resolvable and unresolvable roots.
func TestWellKnownPath(t *testing.T) {
	e := fakeEnv(map[string]string{"DOT_MCP_REPO_ROOT": "/repo", "__wd": "/", "__home": "/h"},
		filepath.Join("/repo", rootMarker))
	if got, want := e.wellKnownPath("mcp/server-card.json"), "/repo/.well-known/mcp/server-card.json"; got != want {
		t.Fatalf("wellKnownPath = %q, want %q", got, want)
	}
	if got := fakeEnv(map[string]string{"__wd": "/", "__home": "/h"}).wellKnownPath("x"); got != "" {
		t.Fatalf("wellKnownPath = %q, want empty", got)
	}
}

// TestDotIsNeverGraphviz covers the exported override, a script dot on PATH, and the
// fallbacks used when PATH holds another program's dot (Graphviz's binary).
func TestDotIsNeverGraphviz(t *testing.T) {
	root := "/r"
	marker := filepath.Join(root, rootMarker)
	cases := []struct {
		name  string
		vars  map[string]string
		files []string
		want  string
	}{
		{"override wins", map[string]string{"DOT_MCP_DOT_BIN": "/usr/local/bin/dot", "__path:dot": "/p/dot", "__script:/p/dot": ""}, nil, "/usr/local/bin/dot"},
		{"script on PATH", map[string]string{"__path:dot": "/p/dot", "__script:/p/dot": ""}, nil, "/p/dot"},
		{"binary on PATH, checkout served", map[string]string{"__path:dot": "/usr/bin/dot", "DOT_MCP_REPO_ROOT": root, "__home": "/h"}, []string{marker, "/r/bin/dot", "/h/.local/bin/dot"}, "/r/bin/dot"},
		{"binary on PATH, installed wrapper", map[string]string{"__path:dot": "/usr/bin/dot", "__home": "/h"}, []string{"/h/.local/bin/dot"}, "/h/.local/bin/dot"},
		{"checkout without bin/dot", map[string]string{"DOT_MCP_REPO_ROOT": root}, []string{marker}, "dot"},
		{"nothing found", nil, nil, "dot"},
	}
	for _, c := range cases {
		if got := fakeEnv(c.vars, c.files...).dotBinary(); got != c.want {
			t.Errorf("%s: dotBinary = %q, want %q", c.name, got, c.want)
		}
	}
}

// TestAScriptIsToldFromABinary covers the production check that tells the dotfiles CLI (a
// script) from Graphviz's dot (a binary).
func TestAScriptIsToldFromABinary(t *testing.T) {
	dir := t.TempDir()
	write := func(name, body string) string {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte(body), 0o755); err != nil {
			t.Fatal(err)
		}
		return p
	}
	for _, c := range []struct {
		path string
		want bool
	}{
		{write("script", "#!/usr/bin/env bash\n"), true},
		{write("elf", "\x7fELF\x02\x01"), false},
		{write("short", "#"), false},
		{filepath.Join(dir, "missing"), false},
	} {
		if got := isScript(c.path); got != c.want {
			t.Errorf("isScript(%s) = %v, want %v", filepath.Base(c.path), got, c.want)
		}
	}
}

// TestOSEnvironmentSeams exercises the production bodies once so the default
// wiring is covered rather than only its substitutes.
func TestOSEnvironmentSeams(t *testing.T) {
	e := osEnvironment()
	t.Setenv("DOT_MCP_PROBE", "probe-value")
	if got := e.get("DOT_MCP_PROBE"); got != "probe-value" {
		t.Fatalf("get = %q", got)
	}
	if _, err := e.home(); err != nil {
		t.Fatalf("home: %v", err)
	}
	if !e.exists(t.TempDir()) {
		t.Fatal("temp dir reported missing")
	}
	// The production repoRoot reads only DOT_MCP_REPO_ROOT.
	t.Setenv("DOT_MCP_REPO_ROOT", "")
	if root := e.repoRoot(); root != "" {
		t.Fatalf("repoRoot = %q with DOT_MCP_REPO_ROOT empty", root)
	}
}
