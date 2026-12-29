// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package host

import (
	"errors"
	"syscall"
	"testing"

	"golang.org/x/sys/unix"
)

func TestAGroupOfZombiesIsHarmless(t *testing.T) {
	if !onlyZombies(nil) {
		t.Fatal("absent group should be harmless")
	}
	for state := int8(0); state <= 7; state++ {
		group := make([]unix.KinfoProc, 2)
		group[0].Proc.P_stat = 5
		group[1].Proc.P_stat = state
		if got := onlyZombies(group); got != (state == 5) {
			t.Fatalf("state %d: got %v", state, got)
		}
	}
}

func TestGroupExitTransition(t *testing.T) {
	for _, c := range []struct {
		kind       string
		settles    bool
		permission bool
	}{
		{kind: "exiting", settles: true},
		{kind: "gone", settles: true},
		{kind: "live"},
		{kind: "unknown"},
		{kind: "query-error"},
		{kind: "permission-settles", settles: true, permission: true},
		{kind: "permission-live", permission: true},
	} {
		t.Run(c.kind, func(t *testing.T) {
			calls, signals, pauses := 0, 0, 0
			var signalErr error
			if c.permission {
				signalErr = syscall.EPERM
			}
			err := settleGroup(func() ([]unix.KinfoProc, error) {
				calls++
				return fakeGroup(c.kind, calls)
			}, func() error {
				signals++
				return signalErr
			}, func() { pauses++ })
			if (err == nil) != c.settles {
				t.Fatalf("unexpected result: %v", err)
			}
			wantSignals := calls
			if c.permission {
				wantSignals = 1
			}
			if calls != wantGroupQueries(c.kind) || pauses != calls-1 || signals != wantSignals {
				t.Fatalf("unexpected bound: %d queries, %d signals, %d pauses", calls, signals, pauses)
			}
		})
	}
}

// fakeGroup answers settleGroup's query for one scenario: a process group
// with one stopped member and one runnable one, which settles or vanishes
// on the third query in the scenarios that end.
func fakeGroup(kind string, calls int) ([]unix.KinfoProc, error) {
	if kind == "query-error" {
		return nil, errors.New("permission denied")
	}
	if kind == "gone" && calls == 3 {
		return nil, nil
	}
	group := make([]unix.KinfoProc, 2)
	group[0].Proc.P_stat = 5
	group[1].Proc.P_stat = 2 // Runnable, including an exit transition.
	if kind == "unknown" {
		group[1].Proc.P_stat = 0
	}
	if (kind == "exiting" || kind == "permission-settles") && calls == 3 {
		group[1].Proc.P_stat = 5
	}
	return group, nil
}

// wantGroupQueries is how many queries settleGroup makes in each scenario.
func wantGroupQueries(kind string) int {
	switch kind {
	case "exiting", "gone", "permission-settles":
		return 3
	case "query-error":
		return 1
	case "permission-live":
		return 1000
	}
	return 50
}
