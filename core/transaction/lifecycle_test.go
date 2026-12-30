//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func terminalFixture(t *testing.T, stage, rollback bool) (*Engine, Plan, [][]byte, string) {
	t.Helper()
	e, p, data := setup(t)
	if stage {
		if err := e.Root.Mkdir(".dot-stage", 0700); err != nil {
			t.Fatal(err)
		}
		r, err := privateRoot(e.Root, ".dot-stage")
		if err != nil {
			t.Fatal(err)
		}
		defer r.Close()
		for i, o := range p.Operations {
			if err = write(r, o.Name, data[i], 0600); err != nil {
				t.Fatal(err)
			}
		}
	}
	id, err := e.Prepare(p, data)
	if err != nil {
		t.Fatal(err)
	}
	if err = e.Commit(); err != nil {
		t.Fatal(err)
	}
	if rollback {
		if err = e.Recover(true); err != nil {
			t.Fatal(err)
		}
	}
	return e, p, data, id
}

func TestArchiveFreesTheRootForANewPlan(t *testing.T) {
	for _, rollback := range []bool{false, true} {
		t.Run(fmt.Sprint(rollback), func(t *testing.T) {
			e, p, data, id := terminalFixture(t, true, rollback)
			if got, err := e.PlanID(); err != nil || got != id {
				t.Fatal(got, err)
			}
			if err := e.Ready(); err == nil {
				t.Fatal("silently discarded terminal transaction")
			}
			must(t, e.Archive(id))
			if err := e.Archive(id); err != nil {
				t.Fatal("not idempotent", err)
			}
			wantStatus(t, e, "IDLE")
			if _, err := os.Stat(filepath.Join(e.Root.Name(), ".dot-history", id, "stage", "hello.txt")); err != nil {
				t.Fatal("stage evidence lost", err)
			}
			archiveSecond(t, e, p, data, id)
		})
	}
}

// archiveSecond runs a second generation and archives it by its own ID only.
func archiveSecond(t *testing.T, e *Engine, p Plan, data [][]byte, first string) {
	t.Helper()
	p.Nonce = strings.Repeat("d", 64)
	for i, o := range p.Operations {
		before, err := e.Observe(o.Name)
		must(t, err)
		p.Operations[i].Before = before
	}
	second, err := e.Prepare(p, data)
	if err != nil || second == first {
		t.Fatal(second, err)
	}
	if err = e.Archive(first); err == nil {
		t.Fatal("old ID selected a new active transaction")
	}
	must(t, e.Commit())
	must(t, e.Archive(second))
}

func TestArchiveCrashBoundaries(t *testing.T) {
	for _, point := range []string{"archive-intent", "archive-stage", "archive-rename", "archive-durable", "archive-finished"} {
		for _, c := range []struct{ stage, rollback bool }{{false, false}, {false, true}, {true, false}, {true, true}} {
			t.Run(fmt.Sprintf("stage=%t/rollback=%t/%s", c.stage, c.rollback, point), func(t *testing.T) {
				archiveInterrupted(t, c.stage, c.rollback, point)
			})
		}
	}
}

// archiveInterrupted interrupts an archive at one point and requires the
// reopened root to finish it, twice over, with the evidence intact.
func archiveInterrupted(t *testing.T, stage, rollback bool, point string) {
	t.Helper()
	e, _, _, id := terminalFixture(t, stage, rollback)
	e.Fault = faultAt(point)
	if err := e.Archive(id); err == nil {
		t.Fatal("fault not reached")
	}
	e.Close()
	r := reopen(t, e)
	must(t, r.Recover(false))
	must(t, r.Recover(false))
	must(t, r.Ready())
	if rollback {
		restored(t, r)
	}
	if err := r.Archive(id); err != nil {
		t.Fatal("evidence not reusable", err)
	}
}

func TestArchiveRefusesAnEditedTree(t *testing.T) {
	for kind, spoil := range map[string]func(t *testing.T, e *Engine){
		"target-edit": func(t *testing.T, e *Engine) { overwrite(t, e, "hello.txt", "user edit") },
		"stage-edit":  func(t *testing.T, e *Engine) { overwrite(t, e, ".dot-stage/hello.txt", "changed") },
		"extra-stage": func(t *testing.T, e *Engine) { overwrite(t, e, ".dot-stage/extra.txt", "extra") },
		"stage-symlink": func(t *testing.T, e *Engine) {
			must(t, e.Root.Rename(".dot-stage", "original-stage"))
			must(t, e.Root.Symlink("original-stage", ".dot-stage"))
		},
		"history-symlink": func(t *testing.T, e *Engine) { must(t, e.Root.Symlink(".dot-stage", ".dot-history")) },
		"history-full":    func(t *testing.T, e *Engine) { fillHistory(t, e, MaxHistory) },
		"destination": func(t *testing.T, e *Engine) {
			id, err := e.PlanID()
			must(t, err)
			must(t, e.Root.MkdirAll(".dot-history/"+id, 0700))
		},
		"backup": func(t *testing.T, e *Engine) { overwrite(t, e, ".dot-txn/backup-0", "changed") },
		"intent": func(t *testing.T, e *Engine) { overwrite(t, e, ".dot-archive", `{"plan_id":"broken"}`) },
	} {
		t.Run(kind, func(t *testing.T) {
			e, _, _, id := terminalFixture(t, true, false)
			spoil(t, e)
			refuseArchive(t, e, id)
		})
	}
	t.Run("wrong-id", func(t *testing.T) {
		e, _, _, _ := terminalFixture(t, true, false)
		refuseArchive(t, e, strings.Repeat("f", 64))
	})
}

func refuseArchive(t *testing.T, e *Engine, id string) {
	t.Helper()
	if err := e.Archive(id); err == nil {
		t.Fatal("unsafe archive accepted")
	}
	if _, err := e.Root.Lstat(".dot-txn"); err != nil {
		t.Fatal("active evidence lost", err)
	}
}

func TestArchiveBlocksIncompleteTransaction(t *testing.T) {
	e, p, data := setup(t)
	id, err := e.Prepare(p, data)
	if err != nil {
		t.Fatal(err)
	}
	if err = e.Archive(id); err == nil {
		t.Fatal("archived PREPARED transaction")
	}
	if err = e.Recover(false); err != nil {
		t.Fatal(err)
	}
	if err = e.Archive(id); err != nil {
		t.Fatal(err)
	}
}

func TestInterruptedArchiveConflicts(t *testing.T) {
	for _, point := range []string{"archive-intent", "archive-stage", "archive-rename"} {
		t.Run(point, func(t *testing.T) {
			e, _, _, id := terminalFixture(t, true, false)
			e.Fault = faultAt(point)
			if err := e.Archive(id); err == nil {
				t.Fatal("fault not reached")
			}
			e.Fault = nil
			wantStatus(t, e, "ARCHIVING")
			if e.Ready() == nil || e.Recover(true) == nil {
				t.Fatal("pending archive allowed apply/rollback")
			}
			overwrite(t, e, "hello.txt", "user edit")
			if err := e.Recover(false); err == nil {
				t.Fatal("concurrent edit not detected")
			}
			got, err := os.ReadFile(filepath.Join(e.Root.Name(), "hello.txt"))
			if err != nil || string(got) != "user edit" {
				t.Fatal("user edit overwritten", err)
			}
		})
	}
}

func TestArchiveProcessCrash(t *testing.T) {
	if root := os.Getenv("DOT_TEST_ARCHIVE_ROOT"); root != "" {
		e, err := Open(root)
		if err != nil {
			os.Exit(90)
		}
		id, err := e.PlanID()
		if err != nil {
			os.Exit(91)
		}
		e.Fault = func(point string) error {
			if point == "archive-rename" {
				os.Exit(77)
			}
			return nil
		}
		e.Archive(id)
		os.Exit(92)
	}
	e, _, _, _ := terminalFixture(t, true, false)
	root := e.Root.Name()
	e.Close()
	cmd := exec.Command(os.Args[0], "-test.run=^TestArchiveProcessCrash$")
	cmd.Env = append(os.Environ(), "DOT_TEST_ARCHIVE_ROOT="+root)
	err := cmd.Run()
	var exit *exec.ExitError
	if !errors.As(err, &exit) || exit.ExitCode() != 77 {
		t.Fatal(err)
	}
	r, err := Open(root)
	if err != nil {
		t.Fatal(err)
	}
	defer r.Close()
	if err = r.Recover(false); err != nil {
		t.Fatal(err)
	}
	if err = r.Ready(); err != nil {
		t.Fatal(err)
	}
}
