//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

var errInterrupted = errors.New("interruption")

// faultAt interrupts the engine when it reaches one named point.
func faultAt(point string) func(string) error {
	return func(where string) error {
		if where == point {
			return errInterrupted
		}
		return nil
	}
}

// must fails the test on an error that the scenario does not expect.
func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

// wantError requires the exact refusal, not just any failure.
func wantError(t *testing.T, err error, want string) {
	t.Helper()
	if err == nil || err.Error() != want {
		t.Fatalf("got error %v, want %q", err, want)
	}
}

// journalStates lists the states a journal holds, oldest first.
func journalStates(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		t.Fatal(err)
	}
	var states []string
	for _, line := range strings.Split(string(b), "\n") {
		if _, rest, ok := strings.Cut(line, `"state":"`); ok {
			states = append(states, strings.TrimSuffix(rest, `"}`))
		}
	}
	return strings.Join(states, ">")
}

// files lists what the root holds, without the lock and the root marker.
func files(t *testing.T, root string) string {
	t.Helper()
	var names []string
	must(t, filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		name := strings.TrimPrefix(path, root+"/")
		if err == nil && !d.IsDir() && name != ".dot-lock" && name != ".dot-root" {
			names = append(names, name)
		}
		return err
	}))
	slices.Sort(names)
	return strings.Join(names, " ")
}

// observe records, at every point the engine passes, what a crash there would
// leave behind: the managed targets and the two journals.
func observe(t *testing.T, e *Engine) *[]string {
	t.Helper()
	var seen []string
	root := e.Root.Name()
	e.Fault = func(point string) error {
		hello, _ := os.ReadFile(filepath.Join(root, "hello.txt"))
		_, err := os.Stat(filepath.Join(root, "welcome.txt"))
		welcome := map[bool]string{true: "present", false: "absent"}[err == nil]
		txn := filepath.Join(root, ".dot-txn")
		seen = append(seen, strings.Join([]string{
			point, strings.TrimSpace(string(hello)), welcome,
			journalStates(t, filepath.Join(txn, "wal")), journalStates(t, filepath.Join(txn, "effects.wal")),
		}, "|"))
		return nil
	}
	return &seen
}

func wantOrder(t *testing.T, seen *[]string, want ...string) {
	t.Helper()
	if !slices.Equal(*seen, want) {
		t.Fatalf("order changed:\n got %s\nwant %s", strings.Join(*seen, "\n     "), strings.Join(want, "\n     "))
	}
	*seen = nil
}

// TestTheJournalIsWrittenBeforeTheRename pins the order of the journal records and the renames.
// A target may change only after COMMITTING, and COMMITTED may be recorded
// only after every target changed.
func TestTheJournalIsWrittenBeforeTheRename(t *testing.T) {
	e, plan, artifacts := setup(t)
	plan.Effects = []Effect{{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}}
	seen := observe(t, e)
	id, err := e.Prepare(plan, artifacts)
	must(t, err)
	wantOrder(t, seen,
		"prepare-created|old|absent||", "prepare-artifact-0|old|absent||", "prepare-artifact-1|old|absent||",
		"prepare-sealed|old|absent||", "prepared|old|absent|PREPARED|")
	if got := files(t, e.Root.Name()); got != ".dot-txn/artifact-0 .dot-txn/artifact-1 .dot-txn/backup-0 .dot-txn/plan.json .dot-txn/wal hello.txt" {
		t.Fatal("prepared evidence changed:", got)
	}

	must(t, e.Commit())
	wantOrder(t, seen,
		"committing|old|absent|PREPARED>COMMITTING|", "flushed-0|old|absent|PREPARED>COMMITTING|",
		"renamed-0|new|absent|PREPARED>COMMITTING|", "flushed-1|new|absent|PREPARED>COMMITTING|",
		"renamed-1|new|present|PREPARED>COMMITTING|", "committed|new|present|PREPARED>COMMITTING>COMMITTED|")

	must(t, e.ApplyEffects())
	const committed = "PREPARED>COMMITTING>COMMITTED"
	wantOrder(t, seen,
		"effect-run-0|new|present|"+committed+"|ATTEMPTED", "effect-executed-0|new|present|"+committed+"|ATTEMPTED",
		"effect-succeeded-0|new|present|"+committed+"|ATTEMPTED>SUCCEEDED")

	must(t, e.Recover(true))
	wantOrder(t, seen,
		"restored-1|new|absent|"+committed+">ROLLING_BACK|ATTEMPTED>SUCCEEDED",
		"flushed-0|new|absent|"+committed+">ROLLING_BACK|ATTEMPTED>SUCCEEDED",
		"restored-0|old|absent|"+committed+">ROLLING_BACK|ATTEMPTED>SUCCEEDED")
	if got := journalStates(t, filepath.Join(e.Root.Name(), ".dot-txn/wal")); got != committed+">ROLLING_BACK>ROLLED_BACK" {
		t.Fatal("rollback journal changed:", got)
	}

	must(t, e.Archive(id))
	wantOrder(t, seen,
		"archive-intent|old|absent|"+committed+">ROLLING_BACK>ROLLED_BACK|ATTEMPTED>SUCCEEDED",
		"archive-stage|old|absent|"+committed+">ROLLING_BACK>ROLLED_BACK|ATTEMPTED>SUCCEEDED",
		"archive-rename|old|absent||", "archive-durable|old|absent||", "archive-finished|old|absent||")
}

// TestFailedEffectIsRecorded pins that a failed effect leaves its result in
// the ledger before the error reaches the caller.
func TestFailedEffectIsRecorded(t *testing.T) {
	e, _ := committedEffectFixture(t)
	e.Fault = faultAt("effect-run-0")
	wantError(t, e.ApplyEffects(), "DOT_E_POST_COMMIT: effect 0 failed: interruption")
	if got := journalStates(t, filepath.Join(e.Root.Name(), ".dot-txn/effects.wal")); got != "ATTEMPTED>FAILED" {
		t.Fatal("effect ledger changed:", got)
	}
}
