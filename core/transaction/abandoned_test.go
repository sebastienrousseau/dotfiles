//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func addAbandonedStage(t *testing.T, e *Engine) {
	t.Helper()
	if err := e.Root.Mkdir(".dot-stage", 0700); err != nil {
		t.Fatal(err)
	}
	r, err := privateRoot(e.Root, ".dot-stage")
	if err != nil {
		t.Fatal(err)
	}
	defer r.Close()
	if err = write(r, "hello.txt", []byte("staged\n"), 0600); err != nil {
		t.Fatal(err)
	}
}

func abandonPrepare(t *testing.T, point string) *Engine {
	t.Helper()
	e, p, data := setup(t)
	addAbandonedStage(t, e)
	e.Fault = func(where string) error {
		if where == point {
			return errors.New("power loss before durable prepare")
		}
		return nil
	}
	if _, err := e.Prepare(p, data); err == nil {
		t.Fatal("fault not reached")
	}
	e.Fault = nil
	return e
}

func TestDiscardAbandonedPrepareBoundaries(t *testing.T) {
	for _, point := range []string{"prepare-created", "prepare-artifact-0", "prepare-artifact-1", "prepare-sealed"} {
		t.Run(point, func(t *testing.T) {
			e := abandonPrepare(t, point)
			wantStatus(t, e, "ABANDONED")
			overwrite(t, e, "hello.txt", "user edit\n")
			must(t, e.DiscardAbandoned())
			if err := e.DiscardAbandoned(); err != nil {
				t.Fatal("discard is not idempotent", err)
			}
			wantStatus(t, e, "IDLE")
			got, err := os.ReadFile(filepath.Join(e.Root.Name(), "hello.txt"))
			if err != nil || string(got) != "user edit\n" {
				t.Fatal("managed target changed", string(got), err)
			}
			for _, name := range []string{".dot-stage", ".dot-txn"} {
				if _, err = e.Root.Lstat(name); !os.IsNotExist(err) {
					t.Fatal("abandoned directory retained", name, err)
				}
			}
		})
	}
}

func wantStatus(t *testing.T, e *Engine, want string) {
	t.Helper()
	if state, err := e.Status(); err != nil || state != want {
		t.Fatalf("status is %q, want %q (%v)", state, want, err)
	}
}

func TestDiscardAbandonedStageOnly(t *testing.T) {
	e, _, _ := setup(t)
	addAbandonedStage(t, e)
	if state, err := e.Status(); err != nil || state != "ABANDONED" {
		t.Fatal(state, err)
	}
	if err := e.DiscardAbandoned(); err != nil {
		t.Fatal(err)
	}
	if err := e.Ready(); err != nil {
		t.Fatal(err)
	}
}

func TestDiscardAbandonedPartialJournal(t *testing.T) {
	e, _, _ := setup(t)
	if err := e.Root.Mkdir(".dot-txn", 0700); err != nil {
		t.Fatal(err)
	}
	if err := write(e.Root, ".dot-txn/wal", []byte(`{"state":"PREP`), 0600); err != nil {
		t.Fatal(err)
	}
	if state, err := e.Status(); err != nil || state != "ABANDONED" {
		t.Fatal(state, err)
	}
	if err := e.DiscardAbandoned(); err != nil {
		t.Fatal(err)
	}
	if state, err := e.Status(); err != nil || state != "IDLE" {
		t.Fatal(state, err)
	}
	restored(t, e)
}

func TestDiscardAbandonedResumesAfterEveryBoundary(t *testing.T) {
	for _, point := range []string{"discard-stage-entries", "discard-stage", "discard-transaction-entries", "discard-transaction"} {
		t.Run(point, func(t *testing.T) {
			e := abandonPrepare(t, "prepare-sealed")
			e.Fault = func(where string) error {
				if where == point {
					return errors.New("power loss during discard")
				}
				return nil
			}
			if err := e.DiscardAbandoned(); err == nil {
				t.Fatal("fault not reached")
			}
			e.Fault = nil
			if err := e.DiscardAbandoned(); err != nil {
				t.Fatal("discard did not resume", err)
			}
			if state, err := e.Status(); err != nil || state != "IDLE" {
				t.Fatal(state, err)
			}
			restored(t, e)
		})
	}
}

func TestDiscardAbandonedProcessCrash(t *testing.T) {
	if root := os.Getenv("DOT_TEST_DISCARD_ROOT"); root != "" {
		discardAndExit(root, os.Getenv("DOT_TEST_DISCARD_POINT"))
	}
	for _, point := range []string{"discard-stage-entries", "discard-stage", "discard-transaction-entries", "discard-transaction"} {
		t.Run(point, func(t *testing.T) {
			e := abandonPrepare(t, "prepare-sealed")
			e.Close()
			cmd := exec.Command(os.Args[0], "-test.run=^TestDiscardAbandonedProcessCrash$/"+point+"$")
			cmd.Env = append(os.Environ(), "DOT_TEST_DISCARD_ROOT="+e.Root.Name(), "DOT_TEST_DISCARD_POINT="+point)
			err := cmd.Run()
			var exit *exec.ExitError
			if !errors.As(err, &exit) || exit.ExitCode() != 77 {
				t.Fatal("unexpected child result", err)
			}
			reopened := reopen(t, e)
			if err = reopened.DiscardAbandoned(); err != nil {
				t.Fatal("discard did not recover after process exit", err)
			}
			wantStatus(t, reopened, "IDLE")
			restored(t, reopened)
		})
	}
}

// discardAndExit is the child process: it exits with 77 inside the discard.
func discardAndExit(root, point string) {
	e, err := Open(root)
	if err != nil {
		os.Exit(90)
	}
	e.Fault = func(where string) error {
		if where == point {
			os.Exit(77)
		}
		return nil
	}
	e.DiscardAbandoned()
	os.Exit(91)
}

func TestDiscardAbandonedPreservesRecovery(t *testing.T) {
	refused := func(t *testing.T, e *Engine, evidence string) {
		t.Helper()
		if err := e.DiscardAbandoned(); err == nil {
			t.Fatal("recovery evidence discarded")
		}
		if _, err := e.Root.Lstat(evidence); err != nil {
			t.Fatal("recovery evidence lost", err)
		}
		must(t, e.Recover(false))
	}
	t.Run("prepared", func(t *testing.T) {
		e, p, data := setup(t)
		addAbandonedStage(t, e)
		_, err := e.Prepare(p, data)
		must(t, err)
		refused(t, e, ".dot-txn")
	})
	t.Run("archive-intent", func(t *testing.T) {
		e, _, _, id := terminalFixture(t, true, false)
		e.Fault = faultAt("archive-intent")
		if err := e.Archive(id); err == nil {
			t.Fatal("archive fault not reached")
		}
		e.Fault = nil
		refused(t, e, ".dot-archive")
	})
}

func TestDiscardAbandonedPreservesUnknownEvidence(t *testing.T) {
	for _, c := range []struct {
		name, evidence string
		leave          func(t *testing.T, e *Engine)
	}{
		{"complete-unknown-wal", ".dot-txn", func(t *testing.T, e *Engine) {
			must(t, e.Root.Mkdir(".dot-txn", 0700))
			must(t, write(e.Root, ".dot-txn/wal", []byte("{\"state\":\"UNKNOWN\"}\n"), 0600))
		}},
		{"unexpected-stage", ".dot-stage", func(t *testing.T, e *Engine) {
			must(t, e.Root.Mkdir(".dot-stage", 0700))
			must(t, write(e.Root, ".dot-stage/not-allowed", []byte("evidence"), 0600))
		}},
		{"stage-symlink", ".dot-stage", func(t *testing.T, e *Engine) {
			must(t, e.Root.Symlink(".dot-root", ".dot-stage"))
		}},
		{"unexpected-transaction", ".dot-txn", func(t *testing.T, e *Engine) {
			must(t, e.Root.Mkdir(".dot-txn", 0700))
			must(t, e.Root.Mkdir(".dot-txn/nested", 0700))
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			e, _, _ := setup(t)
			c.leave(t, e)
			if err := e.DiscardAbandoned(); err == nil {
				t.Fatal("unknown evidence discarded")
			}
			if _, err := e.Root.Lstat(c.evidence); err != nil {
				t.Fatal("unknown evidence lost", err)
			}
		})
	}
}
