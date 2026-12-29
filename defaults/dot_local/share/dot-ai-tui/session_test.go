// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"os/exec"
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
