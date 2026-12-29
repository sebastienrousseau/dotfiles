//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// TestArchiveRefusalReasons pins which check refuses, not only that one does.
func TestArchiveRefusalReasons(t *testing.T) {
	remove := func(name string) func(*testing.T, *Engine, string) {
		return func(t *testing.T, e *Engine, _ string) { must(t, os.RemoveAll(filepath.Join(e.Root.Name(), name))) }
	}
	edit := func(name string) func(*testing.T, *Engine, string) {
		return func(t *testing.T, e *Engine, _ string) { overwrite(t, e, name, "changed") }
	}
	for _, c := range []struct {
		name, want string
		change     func(t *testing.T, e *Engine, id string)
	}{
		{"artifact", "DOT_E_RECOVERY_REQUIRED: artifact evidence mismatch", edit(".dot-txn/artifact-1")},
		{"backup", "DOT_E_RECOVERY_REQUIRED: backup evidence mismatch", remove(".dot-txn/backup-0")},
		{"target", "DOT_E_CONFLICT: changed target; retain transaction", edit("welcome.txt")},
		{"stage entry missing", "DOT_E_RECOVERY_REQUIRED: unexpected stage entries", remove(".dot-stage/hello.txt")},
		{"stage content", "DOT_E_RECOVERY_REQUIRED: changed stage evidence", edit(".dot-stage/hello.txt")},
		{"history entry", "DOT_E_POLICY: unexpected history entry", func(t *testing.T, e *Engine, _ string) {
			must(t, e.Root.Mkdir(".dot-history", 0700))
			overwrite(t, e, ".dot-history/note.txt", "x")
		}},
		{"destination", "DOT_E_CONFLICT: archive destination exists", func(t *testing.T, e *Engine, id string) {
			must(t, e.Root.MkdirAll(".dot-history/"+id, 0700))
		}},
		{"history full", "DOT_E_POLICY: history full; retain evidence, no automatic pruning", func(t *testing.T, e *Engine, _ string) {
			fillHistory(t, e, MaxHistory)
		}},
		{"history overfull", "DOT_E_POLICY: directory entry limit", func(t *testing.T, e *Engine, _ string) {
			fillHistory(t, e, MaxHistory+1)
		}},
		{"stage in both places", "DOT_E_RECOVERY_REQUIRED: ambiguous stage state", retainStage},
		{"stage in both places on resume", "DOT_E_RECOVERY_REQUIRED: ambiguous stage state", func(t *testing.T, e *Engine, id string) {
			retainStage(t, e, id)
			overwrite(t, e, ".dot-archive", `{"plan_id":"`+id+`","stage":true}`)
		}},
		{"other archive", "DOT_E_CONFLICT: different archive in progress", func(t *testing.T, e *Engine, _ string) {
			overwrite(t, e, ".dot-archive", `{"plan_id":"`+strings.Repeat("a", 64)+`","stage":true}`)
		}},
		{"stage not in the intent", "DOT_E_RECOVERY_REQUIRED: ambiguous stage state", func(t *testing.T, e *Engine, id string) {
			overwrite(t, e, ".dot-archive", `{"plan_id":"`+id+`","stage":false}`)
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			e, _, _, id := terminalFixture(t, true, false)
			c.change(t, e, id)
			wantError(t, e.Archive(id), c.want)
			if _, err := e.Root.Lstat(".dot-txn"); err != nil {
				t.Fatal("active evidence lost", err)
			}
		})
	}
}

// retainStage puts a second copy of the stage where the archive moves it.
func retainStage(t *testing.T, e *Engine, _ string) {
	t.Helper()
	must(t, e.Root.Mkdir(".dot-txn/stage", 0700))
	overwrite(t, e, ".dot-txn/stage/hello.txt", "new\n")
	overwrite(t, e, ".dot-txn/stage/welcome.txt", "welcome\n")
}

func fillHistory(t *testing.T, e *Engine, n int) {
	t.Helper()
	must(t, e.Root.Mkdir(".dot-history", 0700))
	for i := range n {
		must(t, e.Root.Mkdir(fmt.Sprintf(".dot-history/%064x", i), 0700))
	}
}

// TestInterruptedArchiveEvidence: after the rename the archive may finish
// only when the retained evidence still matches the durable intent.
func TestInterruptedArchiveEvidence(t *testing.T) {
	for _, c := range []struct {
		name, want string
		change     func(t *testing.T, e *Engine, id string)
	}{
		{"stage lost", "DOT_E_RECOVERY_REQUIRED: archived stage mismatch", func(t *testing.T, e *Engine, id string) {
			must(t, os.RemoveAll(filepath.Join(e.Root.Name(), ".dot-history", id, "stage")))
		}},
		{"stage edited", "DOT_E_RECOVERY_REQUIRED: archived stage mismatch", func(t *testing.T, e *Engine, id string) {
			overwrite(t, e, ".dot-history/"+id+"/stage/hello.txt", "changed")
		}},
		{"new stage", "DOT_E_RECOVERY_REQUIRED: unexpected stage after archive rename", func(t *testing.T, e *Engine, _ string) {
			must(t, e.Root.Mkdir(".dot-stage", 0700))
		}},
		{"target", "DOT_E_CONFLICT: changed target; retain transaction", func(t *testing.T, e *Engine, _ string) {
			overwrite(t, e, "hello.txt", "user edit")
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			e, _, _, id := terminalFixture(t, true, false)
			e.Fault = faultAt("archive-rename")
			wantError(t, e.Archive(id), "interruption")
			e.Fault = nil
			c.change(t, e, id)
			wantError(t, e.Recover(false), c.want)
			wantError(t, e.Recover(true), "DOT_E_RECOVERY_REQUIRED: finish archive before rollback")
			if state, err := e.Status(); err != nil || state != "ARCHIVING" {
				t.Fatal(state, err)
			}
		})
	}
}

// TestFinishedArchiveIgnoresTargets: once the archive is complete, a retry
// checks the evidence only, because the targets may have moved on.
func TestFinishedArchiveIgnoresTargets(t *testing.T) {
	e, _, _, id := terminalFixture(t, false, false)
	must(t, e.Archive(id))
	overwrite(t, e, "hello.txt", "user edit")
	must(t, e.Archive(id))
	overwrite(t, e, ".dot-history/"+id+"/artifact-0", "changed")
	wantError(t, e.Archive(id), "DOT_E_RECOVERY_REQUIRED: artifact evidence mismatch")
	if err := e.Archive(strings.Repeat("a", 64)); !os.IsNotExist(err) {
		t.Fatal("archived an unknown plan", err)
	}
	wantError(t, e.Archive("short"), "DOT_E_POLICY: exact --plan-id required")
}

func TestDiscardRefusalReasons(t *testing.T) {
	e, plan, data := setup(t)
	addAbandonedStage(t, e)
	_, err := e.Prepare(plan, data)
	must(t, err)
	wantError(t, e.DiscardAbandoned(), "DOT_E_RECOVERY_REQUIRED: transaction reached durable PREPARED; use recover")

	e = abandonPrepare(t, "prepare-sealed")
	overwrite(t, e, ".dot-stage/not-allowed", "evidence")
	wantError(t, e.DiscardAbandoned(), "DOT_E_RECOVERY_REQUIRED: preserve unexpected abandoned stage entry")
	_, err = e.Status()
	must(t, err)
	if got := files(t, e.Root.Name()); !strings.Contains(got, ".dot-txn/plan.json") {
		t.Fatal("a refused stage still discarded the transaction:", got)
	}

	e, _, _ = setup(t)
	overwrite(t, e, ".dot-archive", `{"plan_id":"`+strings.Repeat("a", 64)+`"}`)
	wantError(t, e.DiscardAbandoned(), "DOT_E_RECOVERY_REQUIRED: finish interrupted archive first")
}
