// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// homeWithAVault is a folder with a vault and a project; the real path, so that only
// the links a test makes are links.
func homeWithAVault(t *testing.T) (home, project string) {
	t.Helper()
	home, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	project = filepath.Join(home, "src", "project")
	for _, dir := range []string{filepath.Join(home, ".vault"), project} {
		if err := os.MkdirAll(dir, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	for _, file := range []string{filepath.Join(home, ".vault", "coin"), filepath.Join(project, "a.go")} {
		if err := os.WriteFile(file, []byte("x"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	return home, project
}

func link(t *testing.T, to, at string) {
	t.Helper()
	if err := os.Symlink(to, at); err != nil {
		t.Fatal(err)
	}
}

func TestADeniedFileIsDeniedByEachOfItsNames(t *testing.T) {
	home, project := homeWithAVault(t)
	link(t, filepath.Join(home, ".vault", "coin"), filepath.Join(project, "file"))
	link(t, "../../.vault", filepath.Join(project, "folder"))
	link(t, "folder", filepath.Join(project, "twice"))
	link(t, filepath.Join(home, ".vault", "new"), filepath.Join(project, "to-be"))
	link(t, "loop", filepath.Join(project, "loop"))
	r := Rules{Tools: []string{"*"}, PathsDeny: []string{"~/.vault/**"}}
	decide := func(p string) string {
		return Decide(r, Call{Tool: "Read", Input: map[string]any{"file_path": p}, Cwd: project}, home)
	}
	for _, p := range []string{
		"~/.vault/coin", " " + home + "/.vault/coin", "\t~/.vault/coin\n", "/proc/self/root" + home + "/.vault/coin",
		"/proc/./self//root" + home + "/.vault/coin", "/proc/thread-self/root" + home + "/.vault/coin",
		"/proc/1/task/1/root" + home + "/.vault/coin", "/proc/self/cwd/../../.vault/coin",
		"file", "folder/coin", "twice/coin", "to-be", project + "/folder/coin", "folder/../.vault/coin",
		"~/.VAULT/coin", home + "/.Vault/Coin", "FOLDER/../../../.vault/x", ".//../../.vault//coin",
	} {
		if why := decide(p); !strings.Contains(why, "is denied") {
			t.Errorf("%q: got %q, want a denial", p, why)
		}
	}
	for _, p := range []string{"a.go", "~/src/project/a.go", "loop", "loop/x", ".vault", "~x", "/proc/self/status", "/proc/cpuinfo"} {
		if why := decide(p); why != "" {
			t.Errorf("%q: denied: %s", p, why)
		}
	}
}

// What a pattern names may itself lie behind a link.
func TestAPatternReachesWhatItsPathLinksTo(t *testing.T) {
	home, project := homeWithAVault(t)
	link(t, ".vault", filepath.Join(home, ".keys"))
	r := Rules{Tools: []string{"*"}, PathsDeny: []string{"~/.keys/c*"}}
	if why := Decide(r, Call{Tool: "Read", Input: map[string]any{"path": home + "/.vault/coin"}, Cwd: project}, home); why == "" {
		t.Error("the folder behind the denied name was open")
	}
	// As /tmp is a link to /private/tmp on macOS.
	link(t, project, filepath.Join(home, "work"))
	r = Rules{Tools: []string{"*"}, PathsAllow: []string{"{cwd}/**"}}
	if why := Decide(r, Call{Tool: "Read", Input: map[string]any{"path": "a.go"}, Cwd: home + "/work"}, home); why != "" {
		t.Errorf("a folder allowed by a name that is a link: %s", why)
	}
	link(t, filepath.Join(home, ".vault"), filepath.Join(project, "out"))
	if why := Decide(r, Call{Tool: "Read", Input: map[string]any{"path": "out/coin"}, Cwd: home + "/work"}, home); !strings.Contains(why, "outside") {
		t.Errorf("a link out of the allowed folder: %q", why)
	}
}

func TestASearchThatReachesADeniedPathIsDenied(t *testing.T) {
	home, project := homeWithAVault(t)
	link(t, home, filepath.Join(project, "up"))
	r := Rules{Tools: []string{"*"}, PathsDeny: []string{
		"~/.vault/**", "~/.config/app/key.*", "/w/*/private/x", "{cwd}/secret/**", "**/.env", "/w/**/deep"}}
	search := func(tool, cwd string, input map[string]any) string {
		return Decide(r, Call{Tool: tool, Input: input, Cwd: cwd}, home)
	}
	for _, tc := range []struct {
		tool, cwd string
		input     map[string]any
	}{
		{"Grep", project, map[string]any{"path": home}},
		{"Grep", project, map[string]any{"path": "/"}},
		{"Grep", project, map[string]any{"path": "../.."}},
		{"Grep", project, map[string]any{"path": ".."}}, // {cwd}/secret is below it
		{"Grep", project, map[string]any{"path": "~/.config"}},
		{"Grep", project, map[string]any{"path": "~/.CONFIG/app"}},
		{"Grep", project, map[string]any{"path": "up"}},
		{"Grep", home, map[string]any{"pattern": "x"}},
		{"Grep", project, map[string]any{"path": "/w"}},
		{"Grep", project, map[string]any{"path": "/w/a"}},
		{"Grep", project, map[string]any{"glob": ".env"}},
		{"Grep", project, map[string]any{"path": "secret/a"}},
		{"Glob", project, map[string]any{"pattern": "~/**"}},
		{"Glob", project, map[string]any{"pattern": home + "/.v*/*"}},
		{"Glob", project, map[string]any{"pattern": "../../*/coin"}},
		{"Glob", project, map[string]any{"pattern": "**/.env"}},
		{"glob", project, map[string]any{"pattern": "{" + home + "/.vault/*,x}"}},
		{"search_file_content", project, map[string]any{"dir_path": home}},
		{"read_many_files", project, map[string]any{"paths": []any{"~/**"}}},
		{"read_many_files", project, map[string]any{"include": []any{"a", home + "/*"}}},
	} {
		if why := search(tc.tool, tc.cwd, tc.input); !strings.Contains(why, "denied") {
			t.Errorf("%s %v in %s: got %q, want a denial", tc.tool, tc.input, tc.cwd, why)
		}
	}
	for _, tc := range []struct {
		tool, cwd string
		input     map[string]any
	}{
		{"Grep", project, map[string]any{"pattern": "x"}},
		{"Grep", project, map[string]any{"pattern": "/.vault/", "path": project}},
		{"Grep", project, map[string]any{"path": "~/src/other"}},
		{"Grep", project, map[string]any{"path": "~/.config/editor"}},
		{"Grep", project, map[string]any{"path": "/w/a/b"}},
		{"Glob", project, map[string]any{"pattern": "**/*.go"}},
		{"Glob", home, map[string]any{"pattern": "src/**/*.go"}},
		{"Glob", project, map[string]any{"pattern": "*.go", "path": home + "/src/other"}},
		{"read_many_files", project, map[string]any{"paths": []any{"a.go", "docs/**"}}},
		{"Read", project, map[string]any{"file_path": home}},
		{"LS", project, map[string]any{"path": home}},
	} {
		if why := search(tc.tool, tc.cwd, tc.input); why != "" {
			t.Errorf("%s %v in %s: denied: %s", tc.tool, tc.input, tc.cwd, why)
		}
	}
}

func TestASearchOutsideTheAllowedPathsIsDenied(t *testing.T) {
	r := Rules{Tools: []string{"*"}, PathsAllow: []string{"{cwd}/**"}}
	for pattern, want := range map[string]string{"/w/other/*": "outside", "~/**": "outside", "../*": "outside", "**/*.go": "", "src/*": "", "/work/repo/a*": ""} {
		why := Decide(r, call("Glob", map[string]any{"pattern": pattern}), "/h/me")
		if (want == "") != (why == "") || !strings.Contains(why, want) {
			t.Errorf("Glob %s: got %q, want %q", pattern, why, want)
		}
	}
}
