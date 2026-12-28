// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"encoding/json"
	"fmt"
	"os"
	"strconv"

	"github.com/sebastienrousseau/dot-core/protocol"
)

const maxEffectEntries = 256

type effectEntry struct {
	Index          int    `json:"index"`
	IdempotencyKey string `json:"idempotency_key"`
	State          string `json:"state"`
}

func effectKey(planID string, index int) string {
	return Digest([]byte(planID + ":commit:" + strconv.Itoa(index)))
}

func effectLedger(r *os.Root, sealed Sealed) ([]string, int, error) {
	states := make([]string, len(sealed.Plan.Effects))
	b, snapshot, err := read(r, "effects.wal")
	if err != nil || !snapshot.Exists {
		return states, 0, err
	}
	lines := completeEntries(b)
	if len(lines) > maxEffectEntries {
		return states, 0, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: effect WAL entry limit")
	}
	for _, line := range lines {
		if err = replayEffect(line, sealed.ID, states); err != nil {
			return states, 0, err
		}
	}
	return states, len(lines), nil
}

// replayEffect applies one ledger entry to the states of the effects.
func replayEffect(line []byte, planID string, states []string) error {
	var entry effectEntry
	if err := protocol.Strict(line, &entry); err != nil || entry.Index < 0 || entry.Index >= len(states) ||
		entry.IdempotencyKey != effectKey(planID, entry.Index) {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: corrupt effect WAL")
	}
	for _, earlier := range states[:entry.Index] {
		if earlier != "SUCCEEDED" {
			return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: effect order")
		}
	}
	if err := effectTransition(states[entry.Index], entry.State); err != nil {
		return err
	}
	states[entry.Index] = entry.State
	return nil
}

// effectTransition allows an attempt until the effect succeeded, and a
// result only right after an attempt.
func effectTransition(current, next string) error {
	switch next {
	case "ATTEMPTED":
		if current == "SUCCEEDED" {
			return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: effect after success")
		}
	case "FAILED", "SUCCEEDED":
		if current != "ATTEMPTED" {
			return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: effect result without attempt")
		}
	default:
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: unknown effect state")
	}
	return nil
}

func recordEffect(r *os.Root, entry effectEntry) error {
	b, snapshot, err := read(r, "effects.wal")
	if err != nil {
		return err
	}
	if snapshot.Exists && len(b) > MaxFile-256 {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: effect WAL limit")
	}
	if err = dropPartialEntry(r, "effects.wal", b); err != nil {
		return err
	}
	f, err := r.OpenFile("effects.wal", os.O_WRONLY|os.O_CREATE|os.O_APPEND, 0600)
	if err != nil {
		return err
	}
	line, err := json.Marshal(entry)
	if err == nil {
		_, err = f.Write(append(line, '\n'))
	}
	if err == nil {
		err = f.Sync()
	}
	f.Close()
	if err != nil {
		return err
	}
	return syncDir(r)
}

func effectsState(r *os.Root, sealed Sealed) (string, error) {
	if len(sealed.Plan.Effects) == 0 {
		_, snapshot, err := read(r, "effects.wal")
		if err != nil {
			return "", err
		}
		if snapshot.Exists {
			return "", fmt.Errorf("DOT_E_RECOVERY_REQUIRED: unexpected effect WAL")
		}
		return "COMMITTED", nil
	}
	states, _, err := effectLedger(r, sealed)
	if err != nil {
		return "", err
	}
	for _, state := range states {
		if state != "SUCCEEDED" {
			if state == "" {
				return "POST_COMMIT_PENDING", nil
			}
			return "POST_COMMIT_FAILED", nil
		}
	}
	return "COMMITTED", nil
}

// ApplyEffects retries sealed, core-allowlisted effects. A retry reuses the same
// idempotency key. The only hello effect is a root directory sync; no command,
// plugin callback, path, PID, or user-controlled argument is executed.
func (e *Engine) ApplyEffects() error {
	r, err := e.txn()
	if err != nil {
		return err
	}
	defer r.Close()
	sealed, state, err := load(r)
	if err != nil {
		return err
	}
	if sealed.Plan.RootID != e.ID || state != "COMMITTED" {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: effects require committed matching plan")
	}
	states, entries, err := effectLedger(r, sealed)
	if err != nil {
		return err
	}
	for i, effect := range sealed.Plan.Effects {
		if states[i] == "SUCCEEDED" {
			continue
		}
		if entries+2 > maxEffectEntries {
			return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: effect retry limit")
		}
		if err = e.applyEffect(r, effect, i, effectKey(sealed.ID, i)); err != nil {
			return err
		}
		entries += 2 // the attempt and its result
	}
	return nil
}

// applyEffect runs effect i between the records of its attempt and result.
func (e *Engine) applyEffect(r *os.Root, effect Effect, i int, key string) error {
	entry := effectEntry{Index: i, IdempotencyKey: key, State: "ATTEMPTED"}
	if err := recordEffect(r, entry); err != nil {
		return err
	}
	if err := e.runEffect(effect, i); err != nil {
		entry.State = "FAILED"
		if recordErr := recordEffect(r, entry); recordErr != nil {
			return recordErr
		}
		return fmt.Errorf("DOT_E_POST_COMMIT: effect %d failed: %w", i, err)
	}
	if err := e.hit(fmt.Sprintf("effect-executed-%d", i)); err != nil {
		return err
	}
	entry.State = "SUCCEEDED"
	if err := recordEffect(r, entry); err != nil {
		return err
	}
	return e.hit(fmt.Sprintf("effect-succeeded-%d", i))
}

func (e *Engine) runEffect(effect Effect, i int) error {
	if err := e.hit(fmt.Sprintf("effect-run-%d", i)); err != nil {
		return err
	}
	switch effect {
	case Effect{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}:
		return syncDir(e.Root)
	default:
		return fmt.Errorf("DOT_E_POLICY: unsupported effect")
	}
}
