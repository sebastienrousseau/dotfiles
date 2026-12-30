//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func committedEffectFixture(t *testing.T) (*Engine, string) {
	t.Helper()
	e, plan, artifacts := setup(t)
	plan.Effects = []Effect{{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}}
	id, err := e.Prepare(plan, artifacts)
	if err != nil {
		t.Fatal(err)
	}
	if err = e.Commit(); err != nil {
		t.Fatal(err)
	}
	return e, id
}

func TestEffectsRetryAndArchiveGate(t *testing.T) {
	e, id := committedEffectFixture(t)
	wantStatus(t, e, "POST_COMMIT_PENDING")
	if err := e.Archive(id); err == nil {
		t.Fatal("archived before required effect completed")
	}
	e.Fault = faultAt("effect-run-0")
	if err := e.ApplyEffects(); err == nil {
		t.Fatal("required effect failure ignored")
	}
	wantStatus(t, e, "POST_COMMIT_FAILED")
	e.Fault = nil
	must(t, e.ApplyEffects())
	wantLedger(t, e, id, 4)
	if err := e.ApplyEffects(); err != nil {
		t.Fatal("completed effect not idempotent", err)
	}
	wantLedger(t, e, id, 4)
	must(t, e.Archive(id))
}

// wantLedger requires one effect that succeeded after the given number of
// records, which all carry its one idempotency key.
func wantLedger(t *testing.T, e *Engine, id string, want int) {
	t.Helper()
	r := mustTxn(t, e)
	sealed, _, err := load(r)
	must(t, err)
	states, entries, err := effectLedger(r, sealed)
	if err != nil || entries != want || len(states) != 1 || states[0] != "SUCCEEDED" {
		t.Fatal(states, entries, err)
	}
	ledger, _, err := read(r, "effects.wal")
	must(t, err)
	for _, line := range bytes.Split(bytes.TrimSpace(ledger), []byte{'\n'}) {
		var entry effectEntry
		if err = json.Unmarshal(line, &entry); err != nil || entry.IdempotencyKey != effectKey(id, 0) {
			t.Fatal("effect retry did not retain its idempotency key", entry, err)
		}
	}
}

func TestEffectCrashAfterExecutionRecovers(t *testing.T) {
	e, _ := committedEffectFixture(t)
	e.Fault = func(point string) error {
		if point == "effect-executed-0" {
			return errors.New("crash after external effect")
		}
		return nil
	}
	if err := e.ApplyEffects(); err == nil {
		t.Fatal("fault not reached")
	}
	if state, err := e.Status(); err != nil || state != "POST_COMMIT_FAILED" {
		t.Fatal(state, err)
	}
	root := e.Root.Name()
	e.Close()
	reopened, err := Open(root)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	if err = reopened.Recover(false); err != nil {
		t.Fatal(err)
	}
	if state, err := reopened.Status(); err != nil || state != "COMMITTED" {
		t.Fatal(state, err)
	}
}

func TestEffectCrashAfterDurableSuccessIsComplete(t *testing.T) {
	e, _ := committedEffectFixture(t)
	e.Fault = func(point string) error {
		if point == "effect-succeeded-0" {
			return errors.New("crash after durable result")
		}
		return nil
	}
	if err := e.ApplyEffects(); err == nil {
		t.Fatal("fault not reached")
	}
	if state, err := e.Status(); err != nil || state != "COMMITTED" {
		t.Fatal(state, err)
	}
	e.Fault = nil
	if err := e.ApplyEffects(); err != nil {
		t.Fatal("durably completed effect was rerun", err)
	}
}

func TestPrepareRefusesAnUnlistedEffect(t *testing.T) {
	for kind, effects := range map[string][]Effect{
		"kind":           {{Kind: "shell", Target: "managed-root", FailurePolicy: "required"}},
		"target":         {{Kind: "sync", Target: "/tmp", FailurePolicy: "required"}},
		"failure-policy": {{Kind: "sync", Target: "managed-root", FailurePolicy: "ignore"}},
		"extra":          make([]Effect, 5),
	} {
		t.Run(kind, func(t *testing.T) {
			e, plan, artifacts := setup(t)
			plan.Effects = effects
			if _, err := e.Prepare(plan, artifacts); err == nil {
				t.Fatal("unsafe effect accepted")
			}
		})
	}
}

func TestEffectLedgerTamper(t *testing.T) {
	refused := func(t *testing.T, e *Engine, entry effectEntry) {
		t.Helper()
		must(t, recordEffect(mustTxn(t, e), entry))
		if _, err := e.Status(); err == nil {
			t.Fatal("tampered effect ledger accepted")
		}
		if _, err := os.Stat(filepath.Join(e.Root.Name(), "hello.txt")); err != nil {
			t.Fatal("committed target lost", err)
		}
	}
	t.Run("bad-key", func(t *testing.T) {
		e, _ := committedEffectFixture(t)
		refused(t, e, effectEntry{Index: 0, IdempotencyKey: Digest([]byte("wrong")), State: "ATTEMPTED"})
	})
	t.Run("result-without-attempt", func(t *testing.T) {
		e, id := committedEffectFixture(t)
		refused(t, e, effectEntry{Index: 0, IdempotencyKey: effectKey(id, 0), State: "SUCCEEDED"})
	})
	t.Run("unexpected-ledger", func(t *testing.T) {
		e, _, _, id := terminalFixture(t, false, false)
		refused(t, e, effectEntry{Index: 0, IdempotencyKey: effectKey(id, 0), State: "ATTEMPTED"})
	})
}

func mustTxn(t *testing.T, e *Engine) *os.Root {
	t.Helper()
	r, err := e.txn()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { r.Close() })
	return r
}
