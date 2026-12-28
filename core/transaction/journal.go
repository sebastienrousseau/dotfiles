// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"slices"

	"github.com/sebastienrousseau/dot-core/protocol"
)

// nextStates lists the states that may follow each state in the journal.
// The empty state is a journal without an entry.
var nextStates = map[string][]string{
	"":             {"PREPARED"},
	"PREPARED":     {"COMMITTING", "ROLLING_BACK"},
	"COMMITTING":   {"COMMITTED", "ROLLING_BACK"},
	"COMMITTED":    {"ROLLING_BACK"},
	"ROLLING_BACK": {"ROLLING_BACK", "ROLLED_BACK"},
	"ROLLED_BACK":  {},
}

// completeEntries returns the newline-terminated entries of a journal. A
// partial last entry never became durable, so it does not count.
func completeEntries(b []byte) [][]byte {
	return bytes.Split(b, []byte{'\n'})[:bytes.Count(b, []byte{'\n'})]
}

// dropPartialEntry durably cuts the journal, whose content is b, back to its
// last complete entry.
func dropPartialEntry(r *os.Root, name string, b []byte) error {
	if len(b) == 0 || b[len(b)-1] == '\n' {
		return nil
	}
	f, err := r.OpenFile(name, os.O_WRONLY, 0)
	if err != nil {
		return err
	}
	defer f.Close()
	if err = f.Truncate(int64(bytes.LastIndexByte(b, '\n') + 1)); err != nil {
		return err
	}
	return f.Sync()
}

func (e *Engine) record(r *os.Root, state string) error {
	// Transaction dir is private, core-owned, and no plugin remains alive here.
	b, _, err := read(r, "wal")
	if err != nil {
		return err
	}
	if len(b) > MaxFile-128 {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: WAL limit")
	}
	if err = dropPartialEntry(r, "wal", b); err != nil {
		return err
	}
	f, err := r.OpenFile("wal", os.O_WRONLY|os.O_CREATE|os.O_APPEND, 0600)
	if err != nil {
		return err
	}
	defer f.Close()
	b, _ = json.Marshal(struct {
		State string `json:"state"`
	}{state})
	b = append(b, '\n')
	if _, err = f.Write(b); err != nil {
		return err
	}
	if err = f.Sync(); err != nil {
		return err
	}
	return syncDir(r)
}

func load(r *os.Root) (Sealed, string, error) {
	s, err := loadPlan(r)
	if err != nil {
		return s, "", err
	}
	b, _, err := read(r, "wal")
	if err != nil {
		return s, "", err
	}
	state, err := replay(b)
	return s, state, err
}

// loadOwned loads the transaction and requires it to belong to this root.
func (e *Engine) loadOwned(r *os.Root) (Sealed, string, error) {
	s, state, err := load(r)
	if err == nil && s.Plan.RootID != e.ID {
		return Sealed{}, "", fmt.Errorf("DOT_E_RECOVERY_REQUIRED: root identity mismatch")
	}
	return s, state, err
}

// loadPlan reads the sealed plan and checks its policy and its seal.
func loadPlan(r *os.Root) (Sealed, error) {
	var s Sealed
	b, _, err := read(r, "plan.json")
	if err != nil {
		return s, err
	}
	if err = protocol.Strict(b, &s); err != nil {
		return s, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: invalid sealed plan")
	}
	if err = validate(s.Plan); err != nil {
		return s, err
	}
	want, err := Seal(s.Plan)
	if err != nil || want.ID != s.ID {
		return s, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: plan seal mismatch")
	}
	return s, nil
}

// replay follows the journal entries and returns the state they lead to.
func replay(b []byte) (string, error) {
	state := ""
	for _, line := range completeEntries(b) {
		var entry struct {
			State string `json:"state"`
		}
		if err := protocol.Strict(line, &entry); err != nil {
			return "", fmt.Errorf("DOT_E_RECOVERY_REQUIRED: corrupt WAL")
		}
		if !slices.Contains(nextStates[state], entry.State) {
			return "", fmt.Errorf("DOT_E_RECOVERY_REQUIRED: illegal transition")
		}
		state = entry.State
	}
	if state == "" {
		return "", fmt.Errorf("DOT_E_RECOVERY_REQUIRED: no durable prepare")
	}
	return state, nil
}
