//go:build linux && (amd64 || arm64)

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"golang.org/x/sys/unix"

	"github.com/sebastienrousseau/dot-core/internal/failing"
)

// TestMain puts the tests on a disk in memory. Name asked for by Go's testing
// package.
func TestMain(m *testing.M) {
	failing.MemoryDisk()
	os.Exit(m.Run())
}

// fixture is a managed root whose hello.txt holds a person's text, and the
// plan that replaces it.
type fixture struct {
	path string
	plan Plan
	data [][]byte
	id   string
}

// at does the steps on a new root, all of which must succeed.
func at(t *testing.T, stage bool, steps ...func(*Engine, *fixture) error) *fixture {
	t.Helper()
	e, plan, data := setup(t)
	f := &fixture{path: e.Root.Name(), plan: plan, data: data}
	f.plan.Effects = []Effect{{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}}
	if stage {
		must(t, e.Root.Mkdir(".dot-stage", 0700))
		s, err := e.Root.OpenRoot(".dot-stage")
		must(t, err)
		defer s.Close()
		for i, o := range plan.Operations {
			must(t, write(s, o.Name, data[i], 0600))
		}
	}
	for _, step := range steps {
		must(t, step(e, f))
	}
	e.Close()
	return f
}

func prepare(e *Engine, f *fixture) (err error) {
	f.id, err = e.Prepare(f.plan, f.data)
	return err
}
func commit(e *Engine, _ *fixture) error   { return e.Commit() }
func effects(e *Engine, _ *fixture) error  { return e.ApplyEffects() }
func rollBack(e *Engine, _ *fixture) error { return e.Recover(true) }
func resume(e *Engine, _ *fixture) error   { return e.Recover(false) }
func archive(e *Engine, f *fixture) error  { return e.Archive(f.id) }
func discard(e *Engine, _ *fixture) error  { return e.DiscardAbandoned() }
func status(e *Engine, _ *fixture) error {
	_, err := e.Status()
	return err
}
func ready(e *Engine, _ *fixture) error { return e.Ready() }
func planID(e *Engine, _ *fixture) error {
	_, err := e.PlanID()
	return err
}

func withoutEffects(_ *Engine, f *fixture) error {
	f.plan.Effects = nil
	return nil
}

// leave is what a crash left in a file.
func leave(name, content string) func(*Engine, *fixture) error {
	return func(e *Engine, _ *fixture) error {
		return os.WriteFile(filepath.Join(e.Root.Name(), name), []byte(content), 0600)
	}
}

// stoppedAt is a step that a crash ends at one named point.
func stoppedAt(point string, step func(*Engine, *fixture) error) func(*Engine, *fixture) error {
	return func(e *Engine, f *fixture) error {
		e.Fault = faultAt(point)
		if err := step(e, f); err != errInterrupted {
			return err
		}
		return nil
	}
}

// outcome is what a person finds after a step: every file, and the state.
func (f *fixture) outcome(t *testing.T) string {
	t.Helper()
	state, err := ReadState(f.path)
	if err != nil {
		state = "none" // to say so is right when there is nothing to describe
	}
	text := string(mustRead(t, filepath.Join(f.path, "hello.txt")))
	return strings.ReplaceAll(files(t, f.path), f.id, "ID") + " " + state + " " + text
}

// settle does what the state asks for, and returns the text it leaves. Who
// wanted an archive asks for it again; others go back.
func (f *fixture) settle(t *testing.T, archived bool) string {
	t.Helper()
	e, err := Open(f.path)
	must(t, err)
	defer e.Close()
	state, err := e.Status()
	must(t, err)
	switch state {
	case "IDLE", "ROLLED_BACK":
	case "ABANDONED":
		must(t, e.DiscardAbandoned())
	case "ARCHIVING":
		must(t, e.Recover(false))
	default:
		if archived {
			must(t, e.Archive(f.id))
		} else {
			must(t, e.Recover(true))
		}
	}
	state, err = e.Status()
	must(t, err)
	if state != "IDLE" && state != "ROLLED_BACK" {
		t.Fatal("left in the state", state)
	}
	return string(mustRead(t, filepath.Join(f.path, "hello.txt")))
}

type failure struct {
	name   string
	stage  bool
	before []func(*Engine, *fixture) error
	step   func(*Engine, *fixture) error
	kept   string // the text once the failure is settled
}

// run does the step on a new root, with its nth file call failing.
func (c failure) run(t *testing.T, n int, forGood bool) (*fixture, int, error) {
	t.Helper()
	f := at(t, c.stage, c.before...)
	failed, err := failing.Nth(f.path, n, forGood, func() error {
		e, err := Open(f.path)
		if err != nil {
			return err
		}
		defer e.Close()
		return c.step(e, f)
	})
	return f, failed, err
}

// everyFailure has each file call of the step fail in turn. A step that says
// it is done must have done all of it, though Go's library asks for some
// things it can do without. After any other the person's text must be there.
func (c failure) everyFailure(t *testing.T, forGood bool) {
	whole, _, err := c.run(t, 1<<30, false)
	must(t, err)
	want := whole.outcome(t)
	for n, failed := 1, 0; failed != failing.None; n++ {
		var f *fixture
		if f, failed, err = c.run(t, n, forGood); err == nil {
			if failed == unix.SYS_FSYNC {
				t.Fatalf("file call %d did not reach the disk, and the step said nothing", n)
			}
			if got := f.outcome(t); got != want {
				t.Fatalf("file call %d failed, the step said nothing and left\n%s\nnot\n%s", n, got, want)
			}
		} else if text := f.settle(t, c.kept == "new\n"); text != c.kept {
			t.Fatalf("file call %d failed (%v), and hello.txt holds %q", n, err, text)
		}
	}
}

func TestAFailedDiskLosesNoFile(t *testing.T) {
	type steps = []func(*Engine, *fixture) error
	for _, c := range []failure{
		{"prepare", false, nil, prepare, "old\n"},
		{"commit", false, steps{prepare}, commit, "old\n"},
		{"effects", false, steps{prepare, commit}, effects, "old\n"},
		{"roll back", false, steps{prepare, commit}, rollBack, "old\n"},
		{"roll back a half", false, steps{prepare, stoppedAt("flushed-1", commit)}, rollBack, "old\n"},
		{"archive", true, steps{prepare, commit, effects}, archive, "new\n"},
		{"resume an archive", true, steps{prepare, commit, effects, stoppedAt("archive-stage", archive)}, resume, "new\n"},
		{"finish an archive", true, steps{prepare, commit, effects, stoppedAt("archive-rename", archive)}, resume, "new\n"},
		{"discard", true, steps{stoppedAt("prepare-sealed", prepare)}, discard, "old\n"},
		{"status", false, steps{prepare, commit}, status, "old\n"},
		{"status of a stage", true, nil, status, "old\n"},
		{"status of an unused root", false, nil, status, "old\n"},
		{"status without effects", false, steps{withoutEffects, prepare, commit}, status, "old\n"},
		{"ready", false, nil, ready, "old\n"},
		{"commit after a leftover", false, steps{prepare, leave(".dot-next-0", "half a tex")}, commit, "old\n"},
		{"commit after a cut journal", false, steps{prepare, leave(".dot-txn/wal", "{\"state\":\"PREPARED\"}\n{\"sta")}, commit, "old\n"},
		{"effects after a cut journal", false, steps{prepare, commit, leave(".dot-txn/effects.wal", "{\"ind")}, effects, "old\n"},
		{"plan ID", false, steps{prepare}, planID, "old\n"},
	} {
		for how, forGood := range map[string]bool{" once": false, " for good": true} {
			t.Run(c.name+how, func(t *testing.T) { t.Parallel(); c.everyFailure(t, forGood) })
		}
	}
}

func TestAFailedDiskLeavesNoHalfRoot(t *testing.T) {
	for n, failed := 1, 0; failed != failing.None; n++ {
		path := filepath.Join(t.TempDir(), "managed")
		var err error
		if failed, err = failing.Nth(path, n, true, func() error { return Init(path) }); err == nil {
			state, err := ReadState(path)
			if err != nil || state != "IDLE" {
				t.Fatalf("file call %d failed, Init said nothing and left %q %v", n, state, err)
			}
		}
	}
}

func TestAnEditDuringTheCommitIsKept(t *testing.T) {
	e, plan, data := setup(t)
	_, err := e.Prepare(plan, data)
	must(t, err)
	e.Fault = func(point string) error {
		if point == "flushed-0" {
			overwrite(t, e, "hello.txt", "mine\n")
		}
		return nil
	}
	wantError(t, e.Commit(), "DOT_E_CONFLICT: hello.txt")
	if got := string(mustRead(t, filepath.Join(e.Root.Name(), "hello.txt"))); got != "mine\n" {
		t.Fatalf("overwrote an edit with %q", got)
	}
}

func TestASharedLockFileIsRefused(t *testing.T) {
	e, _, _ := setup(t)
	path := e.Root.Name()
	e.Close()
	must(t, os.Chmod(filepath.Join(path, ".dot-lock"), 0644))
	_, err := Open(path)
	wantError(t, err, "DOT_E_POLICY: lock identity")
}

func TestAChangedBackupIsNotRestored(t *testing.T) {
	e, _ := committedEffectFixture(t)
	overwrite(t, e, ".dot-txn/backup-0", "other\n")
	wantError(t, e.Recover(true), "DOT_E_RECOVERY_REQUIRED: backup mismatch")
}

func TestUnknownWorkIsRefused(t *testing.T) {
	e, _, _ := setup(t)
	wantError(t, e.runEffect(Effect{Kind: "command"}, 0), "DOT_E_POLICY: unsupported effect")
	_, err := e.persistPlan(e.Root, Plan{Nonce: "\u00e9"})
	wantError(t, err, "DOT_E_VALIDATION: hello profile requires printable ASCII")
	_, err = replay(nil)
	wantError(t, err, "DOT_E_RECOVERY_REQUIRED: no durable prepare")
	if discardEntry("transaction", "notes") {
		t.Fatal("would delete a file the engine did not write")
	}
	overwrite(t, e, ".dot-txn", "a file")
	wantError(t, e.Commit(), "DOT_E_RECOVERY_REQUIRED: transaction type")
}

func mustRead(t *testing.T, path string) []byte {
	t.Helper()
	b, err := os.ReadFile(path)
	must(t, err)
	return b
}
