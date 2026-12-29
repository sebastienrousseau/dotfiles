// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"fmt"
	"os"
)

func (e *Engine) Commit() error {
	r, err := e.txn()
	if err != nil {
		return err
	}
	defer r.Close()
	s, state, err := e.loadOwned(r)
	if err != nil {
		return err
	}
	if state != "PREPARED" {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: expected PREPARED, got %s", state)
	}
	if err = e.unchangedTargets(s.Plan.Operations); err != nil {
		return err
	}
	if err = e.record(r, "COMMITTING"); err != nil {
		return err
	}
	if err = e.hit("committing"); err != nil {
		return err
	}
	for i, o := range s.Plan.Operations {
		if err = e.commitOp(r, o, i); err != nil {
			return err
		}
	}
	if err = e.record(r, "COMMITTED"); err != nil {
		return err
	}
	return e.hit("committed")
}

// unchangedTargets requires every target to be as it was when planned.
func (e *Engine) unchangedTargets(operations []Operation) error {
	for _, o := range operations {
		now, err := e.Observe(o.Name)
		if err != nil {
			return err
		}
		if now != o.Before {
			return fmt.Errorf("DOT_E_CONFLICT: %s", o.Name)
		}
	}
	return nil
}

// commitOp replaces the target of operation i with its retained artifact.
func (e *Engine) commitOp(r *os.Root, o Operation, i int) error {
	b, after, err := read(r, fmt.Sprintf("artifact-%d", i))
	if err != nil {
		return err
	}
	if after != o.After {
		return fmt.Errorf("DOT_E_ARTIFACT_MISMATCH")
	}
	if err = e.replace(o.Name, b, o.Before, o.After.Mode, i); err != nil {
		return err
	}
	return e.hit(fmt.Sprintf("renamed-%d", i))
}

func (e *Engine) replace(name string, b []byte, before Snapshot, mode uint32, index int) error {
	tmp := fmt.Sprintf(".dot-next-%d", index)
	// Recovery can encounter this name after a crash before rename. It is core-owned.
	if _, s, err := read(e.Root, tmp); err != nil {
		return err
	} else if s.Exists {
		if err = e.Root.Remove(tmp); err != nil {
			return err
		}
	}
	if err := write(e.Root, tmp, b, os.FileMode(mode)); err != nil {
		return err
	}
	if err := e.hit(fmt.Sprintf("flushed-%d", index)); err != nil {
		return err
	}
	now, err := e.Observe(name)
	if err != nil {
		return err
	}
	if now != before {
		return fmt.Errorf("DOT_E_CONFLICT: %s", name)
	}
	if err = e.Root.Rename(tmp, name); err != nil {
		return fmt.Errorf("DOT_E_COMMIT: %w", err)
	}
	return syncDir(e.Root)
}

// Recover always rolls an incomplete commit back; it never depends on a plugin.
// A third-party edit blocks recovery instead of being overwritten.
func (e *Engine) Recover(explicitRollback bool) error {
	if intent, pending, err := e.archiveIntent(); err != nil {
		return err
	} else if pending {
		return e.resumeArchive(intent, explicitRollback)
	}
	r, err := e.txn()
	if os.IsNotExist(err) {
		return e.Ready()
	}
	if err != nil {
		return err
	}
	defer r.Close()
	s, state, err := e.loadOwned(r)
	if err != nil {
		return err
	}
	if state == "ROLLED_BACK" {
		return nil
	}
	if state == "COMMITTED" && !explicitRollback {
		return e.ApplyEffects()
	}
	return e.rollBack(r, s.Plan.Operations, state)
}

// resumeArchive finishes an interrupted archive, which a rollback cannot do.
func (e *Engine) resumeArchive(intent archiveIntent, explicitRollback bool) error {
	if explicitRollback {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: finish archive before rollback")
	}
	return e.Archive(intent.PlanID)
}

// rollBack undoes the operations, last one first, between its two records.
func (e *Engine) rollBack(r *os.Root, operations []Operation, state string) error {
	if state != "ROLLING_BACK" {
		if err := e.record(r, "ROLLING_BACK"); err != nil {
			return err
		}
	}
	for i := len(operations) - 1; i >= 0; i-- {
		if err := e.undoOp(r, operations[i], i); err != nil {
			return err
		}
	}
	return e.record(r, "ROLLED_BACK")
}

// undoOp restores operation i to its before-state: it skips an operation
// that never ran, refuses one edited concurrently or whose backup does not
// match, and records each restore.
func (e *Engine) undoOp(r *os.Root, o Operation, i int) error {
	now, err := e.Observe(o.Name)
	if err != nil {
		return err
	}
	if now == o.Before {
		return nil
	}
	if now != o.After {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: concurrent edit to %s; preserve evidence", o.Name)
	}
	if o.Before.Exists {
		b, before, err := read(r, fmt.Sprintf("backup-%d", i))
		if err != nil {
			return err
		}
		if before != o.Before {
			return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: backup mismatch")
		}
		if err = e.replace(o.Name, b, now, o.Before.Mode, i); err != nil {
			return err
		}
	} else {
		if err = e.Root.Remove(o.Name); err != nil {
			return err
		}
		if err = syncDir(e.Root); err != nil {
			return err
		}
	}
	return e.hit(fmt.Sprintf("restored-%d", i))
}
