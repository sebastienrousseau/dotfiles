//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
)

// overwrite replaces a file of the managed root behind the engine's back.
func overwrite(t *testing.T, e *Engine, name, content string) {
	t.Helper()
	must(t, os.WriteFile(filepath.Join(e.Root.Name(), name), []byte(content), 0600))
}

func TestAnInvalidPlanSaysWhy(t *testing.T) {
	const bounds = "DOT_E_VALIDATION: plan bounds"
	const policy = "DOT_E_VALIDATION: artifact policy"
	const precondition = "DOT_E_VALIDATION: precondition"
	for _, c := range []struct {
		name, want string
		change     func(*Plan)
	}{
		{"root identity", "DOT_E_VALIDATION: root identity", func(p *Plan) { p.RootID = "x" }},
		{"version", bounds, func(p *Plan) { p.Version = 2 }},
		{"nonce", bounds, func(p *Plan) { p.Nonce = "x" }},
		{"plugin digest", bounds, func(p *Plan) { p.PluginDigest = "x" }},
		{"proposal", bounds, func(p *Plan) { p.ProposalID = "x" }},
		{"no operation", bounds, func(p *Plan) { p.Operations = nil }},
		{"too many operations", bounds, func(p *Plan) { p.Operations = make([]Operation, 17) }},
		{"duplicate", "DOT_E_PATH_ESCAPE: duplicate or invalid target", func(p *Plan) { p.Operations[1].Name = "hello.txt" }},
		{"after absent", policy, func(p *Plan) { p.Operations[0].After.Exists = false }},
		{"after mode", policy, func(p *Plan) { p.Operations[0].After.Mode = 0644 }},
		{"after digest", policy, func(p *Plan) { p.Operations[0].After.Digest = "x" }},
		{"before digest", precondition, func(p *Plan) { p.Operations[0].Before.Digest = "x" }},
		{"before mode bits", precondition, func(p *Plan) { p.Operations[0].Before.Mode = 01600 }},
		{"before shared", precondition, func(p *Plan) { p.Operations[0].Before.Mode = 0640 }},
		{"before unreadable", precondition, func(p *Plan) { p.Operations[0].Before.Mode = 0200 }},
		{"before absent", "DOT_E_VALIDATION: absent precondition", func(p *Plan) { p.Operations[1].Before.Mode = 0600 }},
		{"effect limit", "DOT_E_VALIDATION: effect limit", func(p *Plan) { p.Effects = make([]Effect, 5) }},
		{"effect", "DOT_E_POLICY: unsupported effect", func(p *Plan) { p.Effects = make([]Effect, 1) }},
	} {
		t.Run(c.name, func(t *testing.T) {
			_, plan, _ := setup(t)
			must(t, validate(plan))
			c.change(&plan)
			wantError(t, validate(plan), c.want)
		})
	}
}

func TestPrepareRefusesAPlanThatDoesNotFit(t *testing.T) {
	for _, c := range []struct {
		name, want string
		change     func(*testing.T, *Engine, *Plan, *[][]byte)
	}{
		{"foreign root", "DOT_E_POLICY: plan belongs to a different root", func(_ *testing.T, _ *Engine, p *Plan, _ *[][]byte) {
			p.RootID = strings.Repeat("e", 64)
		}},
		{"artifact count", "DOT_E_ARTIFACT_MISMATCH", func(_ *testing.T, _ *Engine, _ *Plan, data *[][]byte) {
			*data = (*data)[:1]
		}},
		{"artifact digest", "DOT_E_ARTIFACT_MISMATCH", func(_ *testing.T, _ *Engine, _ *Plan, data *[][]byte) {
			(*data)[1] = []byte("other\n")
		}},
		{"artifact owner", "DOT_E_ARTIFACT_MISMATCH: metadata", func(_ *testing.T, _ *Engine, p *Plan, _ *[][]byte) {
			p.Operations[0].After.UID++
		}},
		{"changed target", "DOT_E_CONFLICT: hello.txt", func(t *testing.T, e *Engine, _ *Plan, _ *[][]byte) {
			overwrite(t, e, "hello.txt", "user edit")
		}},
		{"existing transaction", "DOT_E_RECOVERY_REQUIRED: transaction already exists or cannot be created: mkdirat .dot-txn: file exists", func(t *testing.T, e *Engine, _ *Plan, _ *[][]byte) {
			must(t, e.Root.Mkdir(".dot-txn", 0700))
		}},
		{"archive in progress", "DOT_E_RECOVERY_REQUIRED: archive in progress", func(t *testing.T, e *Engine, _ *Plan, _ *[][]byte) {
			overwrite(t, e, ".dot-archive", `{"plan_id":"`+strings.Repeat("a", 64)+`"}`)
		}},
		{"broken archive", "DOT_E_RECOVERY_REQUIRED: invalid archive intent", func(t *testing.T, e *Engine, _ *Plan, _ *[][]byte) {
			overwrite(t, e, ".dot-archive", "{}")
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			e, plan, data := setup(t)
			c.change(t, e, &plan, &data)
			_, err := e.Prepare(plan, data)
			wantError(t, err, c.want)
		})
	}
}

// TestATamperedTransactionTouchesNoTarget: every reader of the sealed plan and the journal
// must report the same refusal and must not touch a target.
func TestATamperedTransactionTouchesNoTarget(t *testing.T) {
	const wal = ".dot-txn/wal"
	const illegal = "DOT_E_RECOVERY_REQUIRED: illegal transition"
	for _, c := range []struct{ name, file, content, want string }{
		{"plan syntax", ".dot-txn/plan.json", "[]x", "DOT_E_RECOVERY_REQUIRED: invalid sealed plan"},
		{"plan policy", ".dot-txn/plan.json", "{}", "DOT_E_VALIDATION: root identity"},
		{"journal syntax", wal, "{\"state\":\"PREPARED\"}\nnoise\n", "DOT_E_RECOVERY_REQUIRED: corrupt WAL"},
		{"skipped state", wal, "{\"state\":\"PREPARED\"}\n{\"state\":\"COMMITTED\"}\n", illegal},
		{"empty state", wal, "{\"state\":\"PREPARED\"}\n{\"state\":\"\"}\n", illegal},
		{"joined state", wal, "{\"state\":\"PREPARED\"}\n{\"state\":\"COMMITTING|ROLLING_BACK\"}\n", illegal},
		{"after the end", wal, "{\"state\":\"PREPARED\"}\n{\"state\":\"ROLLING_BACK\"}\n{\"state\":\"ROLLED_BACK\"}\n{\"state\":\"PREPARED\"}\n", illegal},
	} {
		t.Run(c.name, func(t *testing.T) {
			e, plan, data := setup(t)
			_, err := e.Prepare(plan, data)
			must(t, err)
			overwrite(t, e, c.file, c.content)
			_, statusErr := e.Status()
			_, planErr := e.PlanID()
			for _, err := range []error{statusErr, planErr, e.Commit(), e.Recover(true), e.ApplyEffects()} {
				wantError(t, err, c.want)
			}
			restored(t, e)
		})
	}
}

func TestSealAndRootIdentity(t *testing.T) {
	e, plan, data := setup(t)
	_, err := e.Prepare(plan, data)
	must(t, err)
	sealed, err := Seal(plan)
	must(t, err)

	sealed.ID = strings.Repeat("0", 64)
	b, err := json.Marshal(sealed)
	must(t, err)
	overwrite(t, e, ".dot-txn/plan.json", string(b))
	wantError(t, e.Commit(), "DOT_E_RECOVERY_REQUIRED: plan seal mismatch")

	plan.RootID = strings.Repeat("9", 64)
	sealed, err = Seal(plan)
	must(t, err)
	b, err = json.Marshal(sealed)
	must(t, err)
	overwrite(t, e, ".dot-txn/plan.json", string(b))
	const mismatch = "DOT_E_RECOVERY_REQUIRED: root identity mismatch"
	state, statusErr := e.Status()
	id, planErr := e.PlanID()
	for _, err := range []error{statusErr, planErr, e.Commit(), e.Recover(false)} {
		wantError(t, err, mismatch)
	}
	if state != "" || id != "" {
		t.Fatal("a foreign transaction was described", state, id)
	}
	wantError(t, e.ApplyEffects(), "DOT_E_RECOVERY_REQUIRED: effects require committed matching plan")
	wantError(t, e.Archive(sealed.ID), "DOT_E_RECOVERY_REQUIRED: archive requires matching terminal plan")
	restored(t, e)
}

func TestCommitRefusesAWrongState(t *testing.T) {
	e, plan, data := setup(t)
	if err := e.Commit(); !os.IsNotExist(err) {
		t.Fatal("commit without a transaction", err)
	}
	_, err := e.Prepare(plan, data)
	must(t, err)
	must(t, e.Commit())
	wantError(t, e.Commit(), "DOT_E_RECOVERY_REQUIRED: expected PREPARED, got COMMITTED")
	overwrite(t, e, "hello.txt", "user edit")
	wantError(t, e.Recover(true), "DOT_E_RECOVERY_REQUIRED: concurrent edit to hello.txt; preserve evidence")
}

// TestLeftoverTemporaryFile: a crash between the flush and the rename leaves
// the core-owned temporary file, which the next replace must drop.
func TestLeftoverTemporaryFile(t *testing.T) {
	e, plan, data := setup(t)
	_, err := e.Prepare(plan, data)
	must(t, err)
	overwrite(t, e, ".dot-next-0", "stale and longer than the new content")
	must(t, e.Commit())
	b, _, err := read(e.Root, "hello.txt")
	must(t, err)
	if string(b) != "new\n" {
		t.Fatalf("stale temporary content committed: %q", b)
	}
}

func TestEffectLedgerRefusals(t *testing.T) {
	const corrupt = "DOT_E_RECOVERY_REQUIRED: corrupt effect WAL"
	sealed := Sealed{ID: strings.Repeat("a", 64), Plan: Plan{Effects: make([]Effect, 2)}}
	line := func(index int, state string) string {
		b, _ := json.Marshal(effectEntry{index, effectKey(sealed.ID, index), state})
		return string(b) + "\n"
	}
	for _, c := range []struct{ name, ledger, want string }{
		{"syntax", "noise\n", corrupt},
		{"negative index", line(-1, "ATTEMPTED"), corrupt},
		{"index past the plan", line(2, "ATTEMPTED"), corrupt},
		{"order", line(1, "ATTEMPTED"), "DOT_E_RECOVERY_REQUIRED: effect order"},
		{"after success", line(0, "ATTEMPTED") + line(0, "SUCCEEDED") + line(0, "ATTEMPTED"), "DOT_E_RECOVERY_REQUIRED: effect after success"},
		{"no attempt", line(0, "FAILED"), "DOT_E_RECOVERY_REQUIRED: effect result without attempt"},
		{"unknown", line(0, "SKIPPED"), "DOT_E_RECOVERY_REQUIRED: unknown effect state"},
		{"limit", strings.Repeat("\n", maxEffectEntries+1), "DOT_E_RECOVERY_REQUIRED: effect WAL entry limit"},
	} {
		t.Run(c.name, func(t *testing.T) {
			e, _, _ := setup(t)
			overwrite(t, e, "effects.wal", c.ledger)
			_, entries, err := effectLedger(e.Root, sealed)
			wantError(t, err, c.want)
			if entries != 0 {
				t.Fatal("a refused ledger was counted", entries)
			}
		})
	}
	e, _, _ := setup(t)
	overwrite(t, e, "effects.wal", line(0, "ATTEMPTED")+line(0, "FAILED")+line(0, "ATTEMPTED")+line(0, "SUCCEEDED")+line(1, "ATTEMPTED")+`{"ind`)
	states, entries, err := effectLedger(e.Root, sealed)
	if err != nil || entries != 5 || strings.Join(states, " ") != "SUCCEEDED ATTEMPTED" {
		t.Fatal(states, entries, err)
	}
}

// TestPartialRecordIsDropped: an entry cut short by a crash never became
// durable, so the next record replaces it.
func TestPartialRecordIsDropped(t *testing.T) {
	e, id := committedEffectFixture(t)
	r := mustTxn(t, e)
	entry := effectEntry{Index: 0, IdempotencyKey: effectKey(id, 0), State: "ATTEMPTED"}
	must(t, recordEffect(r, entry))
	want, _, err := read(r, "effects.wal")
	must(t, err)
	for _, partial := range []string{`{"index":0,"ide`, string(want) + `{"index":0,"ide`} {
		overwrite(t, e, ".dot-txn/effects.wal", partial)
		must(t, recordEffect(r, entry))
		got, _, err := read(r, "effects.wal")
		must(t, err)
		if string(got) != partial[:strings.LastIndexByte(partial, '\n')+1]+string(want) {
			t.Fatalf("partial record kept: %q", got)
		}
	}
	overwrite(t, e, ".dot-txn/effects.wal", strings.Repeat("\n", MaxFile-255))
	wantError(t, recordEffect(r, entry), "DOT_E_RECOVERY_REQUIRED: effect WAL limit")
	overwrite(t, e, ".dot-txn/wal", strings.Repeat("\n", MaxFile-127))
	wantError(t, e.record(r, "COMMITTED"), "DOT_E_RECOVERY_REQUIRED: WAL limit")
}

func TestEffectRetryLimit(t *testing.T) {
	e, id := committedEffectFixture(t)
	b, err := json.Marshal(effectEntry{0, effectKey(id, 0), "ATTEMPTED"})
	must(t, err)
	overwrite(t, e, ".dot-txn/effects.wal", strings.Repeat(string(b)+"\n", maxEffectEntries-1))
	wantError(t, e.ApplyEffects(), "DOT_E_RECOVERY_REQUIRED: effect retry limit")
}

func TestOnlyPrivateRegularFilesAreRead(t *testing.T) {
	const refused = "DOT_E_POLICY: not a private owned regular file"
	e, _, _ := setup(t)
	path := func(name string) string { return filepath.Join(e.Root.Name(), name) }
	must(t, syscall.Mkfifo(path("fifo.txt"), 0600))
	overwrite(t, e, "large.txt", strings.Repeat("x", MaxFile+1))
	overwrite(t, e, "shared.txt", "x")
	must(t, os.Chmod(path("shared.txt"), 0604))
	overwrite(t, e, "linked.txt", "x")
	must(t, os.Link(path("linked.txt"), path("other.txt")))
	for _, name := range []string{"fifo.txt", "large.txt", "shared.txt", "linked.txt"} {
		_, err := e.Observe(name)
		wantError(t, err, refused)
	}
	overwrite(t, e, "limit.txt", strings.Repeat("x", MaxFile))
	b, s, err := ReadArtifact(e.Root, "limit.txt")
	if err != nil || len(b) != MaxFile || s != (Snapshot{true, Digest(b), 0600, uint32(os.Getuid()), s.GID}) {
		t.Fatal("largest artifact refused", len(b), s, err)
	}
	_, _, err = ReadArtifact(e.Root, "../hello.txt")
	wantError(t, err, "DOT_E_PATH_ESCAPE")
	_, err = e.Observe(".dot-root")
	wantError(t, err, "DOT_E_PATH_ESCAPE")
}

func TestOpenRefusesAnUnsafeRoot(t *testing.T) {
	const uninitialized = "DOT_E_POLICY: not an initialized demo root"
	for _, c := range []struct {
		name, want string
		change     func(root string) error
	}{
		{"file", "DOT_E_POLICY: root must not be a symlink", func(root string) error {
			return os.WriteFile(root, nil, 0600)
		}},
		{"shared directory", "DOT_E_POLICY: root must be owned and mode 0700", func(root string) error { return os.Mkdir(root, 0755) }},
		{"no marker", uninitialized, func(root string) error { return os.Mkdir(root, 0700) }},
		{"short identity", uninitialized, func(root string) error {
			return writeMarker(root, "dot-hello-profile-v1:abc\n")
		}},
		{"other profile", uninitialized, func(root string) error { return writeMarker(root, strings.Repeat("a", 64)+"\n") }},
	} {
		t.Run(c.name, func(t *testing.T) {
			root := filepath.Join(t.TempDir(), "root")
			must(t, c.change(root))
			_, err := Open(root)
			wantError(t, err, c.want)
			_, err = ReadState(root)
			wantError(t, err, c.want)
		})
	}
	_, err := Open("relative")
	wantError(t, err, "DOT_E_POLICY: absolute root required")
	wantError(t, Init("relative"), "DOT_E_POLICY: absolute new directory required")
	e, _, _ := setup(t)
	_, err = Open(e.Root.Name())
	wantError(t, err, "DOT_E_CONFLICT: core already running")
}

func writeMarker(root, content string) error {
	if err := os.Mkdir(root, 0700); err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(root, ".dot-root"), []byte(content), 0600)
}

func TestCanonicalSortsKeysAndKeepsEmptyValues(t *testing.T) {
	type nested struct {
		List  []any          `json:"list"`
		Empty map[string]any `json:"empty"`
		None  []int          `json:"none"`
	}
	b, err := Canonical(nested{List: []any{true, false, nil, "a\"b\\", 0, []int{}}, Empty: map[string]any{}})
	if want := `{"empty":{},"list":[true,false,null,"a\"b\\",0,[]],"none":null}`; err != nil || string(b) != want {
		t.Fatalf("got %s, want %s (%v)", b, want, err)
	}
	for _, c := range []struct {
		value any
		want  string
	}{
		{"tab\t", "DOT_E_VALIDATION: hello profile requires printable ASCII"},
		{map[string]int{"é": 1}, "DOT_E_VALIDATION: hello profile requires printable ASCII"},
		{map[string]any{"a": []any{1.5}}, "DOT_E_VALIDATION: integer profile"},
		{make(chan int), "json: unsupported type: chan int"},
	} {
		_, err := Canonical(c.value)
		wantError(t, err, c.want)
	}
}
