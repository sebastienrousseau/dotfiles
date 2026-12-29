// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func TestModelPicker(t *testing.T) {
	// roster 'm' cycles the model + sets status
	m := sized()
	m = upd(m, key("m"))
	if m.aiModel != "opus" || !strings.Contains(m.status, "model") {
		t.Fatalf("m key: model=%q status=%q", m.aiModel, m.status)
	}
	// header shows the model
	if !strings.Contains(m.View(), "opus") {
		t.Fatal("header missing model")
	}
	// slash: /model list, set, clear
	for _, step := range []struct{ cmd, want string }{
		{"/model", "opus"}, {"/model sonnet", "sonnet"}, {"/model default", ""},
	} {
		mm, _ := m.handleSlash(step.cmd)
		if m = mm.(model); m.aiModel != step.want {
			t.Fatalf("%s: model %q, want %q", step.cmd, m.aiModel, step.want)
		}
	}
}

func TestModelCycle(t *testing.T) {
	if modelLabel("") != "default" || modelLabel("opus") != "opus" {
		t.Fatal("modelLabel")
	}
	for cur, want := range map[string]string{"": "opus", "haiku": "", "bogus": ""} {
		if got := nextModel(cur); got != want {
			t.Fatalf("after %q comes %q, want %q", cur, got, want)
		}
	}
}

func TestSessionPersistence(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	if loadSession() != nil {
		t.Fatal("no file → nil")
	}
	want := []line{{who: "you", text: "hi"}, {who: "claude", text: "yo\nthere"}}
	saveSession(want)
	if got := loadSession(); !slices.Equal(got, want) {
		t.Fatalf("round-trip: %+v", got)
	}
}

// A chat that cannot be saved, as on a full disk, leaves the one saved before
// and no file of its own. Before, the old file was emptied first.
func TestFailedSaveKeepsTheLastChat(t *testing.T) {
	if os.Getuid() == 0 {
		t.Skip("root writes to every folder")
	}
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	want := []line{{who: "you", text: "the chat to keep"}}
	saveSession(want)
	dir := filepath.Dir(sessionPath())
	if err := os.Chmod(dir, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(dir, 0o700) })
	saveSession([]line{{who: "you", text: "new"}})
	if got := loadSession(); !slices.Equal(got, want) {
		t.Fatalf("the saved chat is gone: %+v", got)
	}
	if err := os.Chmod(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	saveSession([]line{{who: "you", text: "new"}})
	files, _ := os.ReadDir(dir)
	info, err := os.Stat(sessionPath())
	if err != nil || len(files) != 1 || info.Mode().Perm() != 0o600 {
		t.Fatalf("want one private file, got %v, %v, %v", files, info, err)
	}
}

// writeWhole takes its half-written file away when p cannot be replaced.
func TestFailedReplaceLeavesNoFile(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "session.json")
	if err := os.MkdirAll(filepath.Join(p, "in the way"), 0o700); err != nil {
		t.Fatal(err)
	}
	writeWhole(p, []byte("[]"))
	if files, _ := os.ReadDir(dir); len(files) != 1 {
		t.Fatalf("a part file stayed: %v", files)
	}
}

// /save writes the transcript and /resume brings it back, with a note.
func TestSaveAndResumeCommands(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	m := sized()
	mm, _ := m.handleSlash("/resume")
	if got := mm.(model).transcript; len(got) != 1 || got[0].who != "sys" {
		t.Fatalf("/resume with nothing saved must restore nothing: %+v", got)
	}
	want := []line{{who: "you", text: "hi"}, {who: "claude", text: "yo\nthere"}}
	m.transcript = slices.Clone(want)
	m.handleSlash("/save")
	m.transcript = nil
	mm, _ = m.handleSlash("/resume")
	if got := mm.(model).transcript; len(got) != 3 || !slices.Equal(got[:2], want) {
		t.Fatalf("/resume should restore the saved lines: %+v", got)
	}
}

func TestNotifyAndDoneHook(t *testing.T) {
	orig := execCommand
	defer func() { execCommand = orig }()
	execCommand = func(name string, args ...string) *exec.Cmd { return exec.Command("true") }
	notify("dot ai", "done") // current-GOOS branch
	// streamMsg done with a long runStart → saveSession + notify path
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	m := sized()
	m.transcript = []line{{who: "you", text: "q"}, {who: "claude", text: "answer"}}
	m.running = true
	m.runStart = nowUnix() - 20 // ≥8s elapsed → triggers notify
	m = upd(m, streamMsg{done: true})
	if m.running || m.runStart != 0 {
		t.Fatal("done should clear running + runStart")
	}
	if loadSession() == nil {
		t.Fatal("done should have saved the session")
	}
}
