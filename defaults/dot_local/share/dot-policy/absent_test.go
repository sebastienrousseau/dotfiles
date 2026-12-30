// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// unreachable makes, in dir, paths whose file cannot be read although
// nobody can say that there is none.
func unreachable(t *testing.T, dir string) map[string]string {
	t.Helper()
	must := func(err error) {
		if err != nil {
			t.Fatal(err)
		}
	}
	at := func(name string) string { return filepath.Join(dir, name) }
	must(os.Symlink(at("gone.toml"), at("link.toml")))
	must(os.Symlink(at("gone"), at("folder")))
	must(os.WriteFile(at("file"), nil, 0o600))
	paths := map[string]string{
		"a dangling link": at("link.toml"), "in a dangling folder": at("folder/a/p.toml"), "in a file": at("file/p.toml"),
	}
	if os.Getuid() != 0 { // root reads any folder
		must(os.Mkdir(at("closed"), 0o000))
		t.Cleanup(func() { _ = os.Chmod(at("closed"), 0o700) })
		paths["in a closed folder"] = at("closed/p.toml")
	}
	return paths
}

func TestOnlyAPolicyThatIsCertainlyNotThereIsNone(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{"none.toml", "no/such/folder/p.toml"} {
		if _, err := LoadPolicy(filepath.Join(dir, name)); !errors.Is(err, ErrNoPolicy) {
			t.Errorf("%s: %v, want ErrNoPolicy", name, err)
		}
	}
	for name, path := range unreachable(t, dir) {
		if _, err := LoadPolicy(path); err == nil || errors.Is(err, ErrNoPolicy) {
			t.Errorf("%s: %v, want an error", name, err)
		}
		f := newFixture(t, "")
		if r := reasonOf(t, mustOut(f.run(writeCall, "check", "--policy", path))); !strings.Contains(r, "is invalid") {
			t.Errorf("%s: %q", name, r)
		}
		if code, _, _ := f.run("", "gateway", "--model", "haiku", "--policy", path); code != 1 {
			t.Errorf("%s: the gateway let a request through (%d)", name, code)
		}
	}
}

func TestAnUnreadableModeFileIsNoMode(t *testing.T) {
	f := newFixture(t, samplePolicy)
	for name, path := range unreachable(t, f.home) {
		f.env["AGENT_STATE_FILE"] = path
		if r := reasonOf(t, mustOut(f.run(readCall, "check"))); !strings.Contains(r, "which says the agent mode") {
			t.Errorf("%s: %q", name, r)
		}
		for _, command := range []string{"validate", "show"} {
			if code, _, errw := f.run("", command); code != 1 || !strings.Contains(errw, "which says the agent mode") {
				t.Errorf("%s: %s: %d %q", name, command, code, errw)
			}
		}
		if _, out, _ := f.run(readCall, "check", "--mode", "ask"); out != "" {
			t.Errorf("%s: a mode given by name needs no file: %q", name, out)
		}
	}
	f.env["AGENT_STATE_FILE"] = filepath.Join(f.home, "no", "file")
	if _, out, _ := f.run(readCall, "check"); out != "" {
		t.Errorf("no mode file is the default mode: %q", out)
	}
}
