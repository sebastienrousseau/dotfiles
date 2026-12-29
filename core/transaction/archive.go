// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"fmt"
	"os"

	"github.com/sebastienrousseau/dot-core/protocol"
)

// terminal loads a finished transaction and checks that its evidence, and
// its targets when asked, still match the plan.
func (e *Engine) terminal(r *os.Root, id string, targets bool) (Sealed, error) {
	s, state, err := load(r)
	if err != nil {
		return s, err
	}
	if err = e.finished(r, s, state, id); err != nil {
		return s, err
	}
	for i, o := range s.Plan.Operations {
		if err = matchEvidence(r, o, i); err != nil {
			return s, err
		}
		if !targets {
			continue
		}
		if err = e.matchTarget(o, state); err != nil {
			return s, err
		}
	}
	return s, nil
}

// finished requires the plan with this ID, committed with every effect
// applied, or rolled back.
func (e *Engine) finished(r *os.Root, s Sealed, state, id string) error {
	if s.ID != id || s.Plan.RootID != e.ID || (state != "COMMITTED" && state != "ROLLED_BACK") {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: archive requires matching terminal plan")
	}
	effectState, err := effectsState(r, s)
	if err != nil {
		return err
	}
	if state == "COMMITTED" && effectState != "COMMITTED" {
		return fmt.Errorf("DOT_E_POST_COMMIT: complete required effects before archive")
	}
	return nil
}

func matchEvidence(r *os.Root, o Operation, i int) error {
	_, a, err := read(r, fmt.Sprintf("artifact-%d", i))
	if err != nil || a != o.After {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: artifact evidence mismatch")
	}
	_, b, err := read(r, fmt.Sprintf("backup-%d", i))
	if err != nil || b != o.Before {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: backup evidence mismatch")
	}
	return nil
}

func (e *Engine) matchTarget(o Operation, state string) error {
	want := o.After
	if state == "ROLLED_BACK" {
		want = o.Before
	}
	now, err := e.Observe(o.Name)
	if err != nil || now != want {
		return fmt.Errorf("DOT_E_CONFLICT: changed target; retain transaction")
	}
	return nil
}

func checkStage(parent *os.Root, name string, p Plan) (bool, error) {
	r, err := privateRoot(parent, name)
	if os.IsNotExist(err) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	defer r.Close()
	names, err := entries(r, len(p.Operations))
	if err != nil || len(names) != len(p.Operations) {
		return true, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: unexpected stage entries")
	}
	for _, o := range p.Operations {
		_, s, err := read(r, o.Name)
		if err != nil || s != o.After {
			return true, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: changed stage evidence")
		}
	}
	return true, nil
}

// archiveRequest is one Archive call. When pending, intent is the durable
// intent of the interrupted archive that the call resumes.
type archiveRequest struct {
	id      string
	intent  archiveIntent
	pending bool
}

// Archive retains a terminal transaction by sealed ID. A durable intent covers
// the two renames; Recover resumes it. No target or backup content is deleted.
func (e *Engine) Archive(id string) error {
	q, err := e.requestArchive(id)
	if err != nil {
		return err
	}
	h, generations, err := e.openHistory()
	if err != nil {
		return err
	}
	defer h.Close()
	r, err := e.txn()
	if os.IsNotExist(err) {
		return e.confirmArchived(h, q)
	}
	if err != nil {
		return err
	}
	defer r.Close()
	stage, err := e.archivable(h, r, q, generations)
	if err != nil {
		return err
	}
	if !q.pending {
		if err = e.recordArchiveIntent(archiveIntent{PlanID: id, Stage: stage}); err != nil {
			return err
		}
	}
	return e.moveToHistory(h, r, id, stage)
}

func (e *Engine) requestArchive(id string) (archiveRequest, error) {
	if !hashPattern.MatchString(id) {
		return archiveRequest{}, fmt.Errorf("DOT_E_POLICY: exact --plan-id required")
	}
	intent, pending, err := e.archiveIntent()
	if err != nil {
		return archiveRequest{}, err
	}
	if pending && intent.PlanID != id {
		return archiveRequest{}, fmt.Errorf("DOT_E_CONFLICT: different archive in progress")
	}
	return archiveRequest{id: id, intent: intent, pending: pending}, nil
}

// openHistory opens the history, creating it when needed, and counts the
// generations it retains.
func (e *Engine) openHistory() (*os.Root, int, error) {
	if err := e.Root.Mkdir(".dot-history", 0700); err != nil && !os.IsExist(err) {
		return nil, 0, err
	}
	h, err := privateRoot(e.Root, ".dot-history")
	if err != nil {
		return nil, 0, err
	}
	generations, err := countGenerations(h)
	if err != nil {
		h.Close()
		return nil, 0, err
	}
	return h, generations, nil
}

func countGenerations(h *os.Root) (int, error) {
	names, err := entries(h, MaxHistory)
	if err != nil {
		return 0, err
	}
	for _, name := range names {
		if !name.IsDir() || !hashPattern.MatchString(name.Name()) {
			return 0, fmt.Errorf("DOT_E_POLICY: unexpected history entry")
		}
	}
	return len(names), nil
}

// confirmArchived handles a transaction that already left the root: either
// the rename completed before a crash or this is an idempotent retry.
func (e *Engine) confirmArchived(h *os.Root, q archiveRequest) error {
	r, err := privateRoot(h, q.id)
	if err != nil {
		return err
	}
	defer r.Close()
	s, err := e.terminal(r, q.id, q.pending)
	if err != nil {
		return err
	}
	stage, err := checkStage(r, "stage", s.Plan)
	if err != nil || (q.pending && stage != q.intent.Stage) {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: archived stage mismatch")
	}
	if !q.pending {
		return nil
	}
	if _, err := e.Root.Lstat(".dot-stage"); !os.IsNotExist(err) {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: unexpected stage after archive rename")
	}
	return e.finishArchive(h)
}

// archivable requires a terminal transaction and room for it in the history.
// It reports whether the stage still has to move into the transaction.
func (e *Engine) archivable(h, r *os.Root, q archiveRequest, generations int) (bool, error) {
	s, err := e.terminal(r, q.id, true)
	if err != nil {
		return false, err
	}
	if _, err = h.Lstat(q.id); !os.IsNotExist(err) {
		return false, fmt.Errorf("DOT_E_CONFLICT: archive destination exists")
	}
	if generations >= MaxHistory {
		return false, fmt.Errorf("DOT_E_POLICY: history full; retain evidence, no automatic pruning")
	}
	stage, err := checkStage(e.Root, ".dot-stage", s.Plan)
	if err != nil {
		return false, err
	}
	retained, err := checkStage(r, "stage", s.Plan)
	if err != nil {
		return false, err
	}
	if !q.explains(stage, retained) {
		return false, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: ambiguous stage state")
	}
	return stage, nil
}

// explains reports whether the places the stage was found in fit the
// request: a new archive has not moved it yet, and a resumed one has it in
// exactly one place if its intent recorded a stage, and in none otherwise.
func (q archiveRequest) explains(stage, retained bool) bool {
	if !q.pending {
		return !retained
	}
	return (!stage || !retained) && q.intent.Stage == (stage || retained)
}

// recordArchiveIntent gives the intent its name only once it is whole: half an
// intent would stop every later command, Recover as well.
func (e *Engine) recordArchiveIntent(intent archiveIntent) error {
	const next = ".dot-next-archive"
	if err := e.Root.Remove(next); err != nil && !os.IsNotExist(err) {
		return err
	}
	if err := write(e.Root, next, protocol.Value(intent), 0600); err != nil {
		return err
	}
	if err := e.Root.Rename(next, ".dot-archive"); err != nil {
		return err
	}
	if err := syncDir(e.Root); err != nil {
		return err
	}
	return e.hit("archive-intent")
}

// moveToHistory moves the stage into the transaction, makes that durable,
// and then moves the transaction into the history.
func (e *Engine) moveToHistory(h, r *os.Root, id string, stage bool) error {
	if stage {
		if err := e.Root.Rename(".dot-stage", ".dot-txn/stage"); err != nil {
			return err
		}
	}
	if err := syncDir(r); err != nil {
		return err
	}
	if err := syncDir(e.Root); err != nil {
		return err
	}
	if err := e.hit("archive-stage"); err != nil {
		return err
	}
	if err := e.Root.Rename(".dot-txn", ".dot-history/"+id); err != nil {
		return err
	}
	if err := e.hit("archive-rename"); err != nil {
		return err
	}
	return e.finishArchive(h)
}

func (e *Engine) finishArchive(history *os.Root) error {
	if err := syncDir(history); err != nil {
		return err
	}
	if err := syncDir(e.Root); err != nil {
		return err
	}
	if err := e.hit("archive-durable"); err != nil {
		return err
	}
	if err := e.Root.Remove(".dot-archive"); err != nil {
		return err
	}
	if err := syncDir(e.Root); err != nil {
		return err
	}
	return e.hit("archive-finished")
}
