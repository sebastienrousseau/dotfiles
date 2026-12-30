//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package host

import (
	"bufio"
	"context"
	"os"
	"path/filepath"
	"runtime/debug"
	"strings"
	"syscall"
	"testing"

	"golang.org/x/sys/unix"

	"github.com/sebastienrousseau/dot-core/protocol"
	"github.com/sebastienrousseau/dot-core/transaction"
)

func wantErrorWith(t *testing.T, err error, part string) {
	t.Helper()
	if err == nil || !strings.Contains(err.Error(), part) {
		t.Fatalf("got error %v, want one with %q", err, part)
	}
}

func TestAPluginThatStopsListeningIsRefused(t *testing.T) {
	for name, change := range map[string]func(*script){
		"before the plan":      func(s *script) { s.initialize = "exec 0<&-\n" + s.initialize + "sleep 1\n" },
		"before the artifacts": func(s *script) { s.plan = "exec 0<&-\n" + s.plan + "sleep 1\n" },
	} {
		t.Run(name, func(t *testing.T) {
			s := goodScript()
			change(&s)
			e := scripted(t, s)
			wantErrorWith(t, Apply(context.Background(), e, true), "broken pipe")
			wantUntouched(t, e)
		})
	}
}

func TestAPluginThatLeavesEarlyIsRefused(t *testing.T) {
	s := goodScript()
	s.validate = "exit 0\n"
	e := scripted(t, s)
	wantErrorWith(t, Apply(context.Background(), e, true), "DOT_E_PROTOCOL: header")
	wantUntouched(t, e)
}

func TestAGroupThatCannotBeStoppedIsRefused(t *testing.T) {
	_, in, err := os.Pipe()
	must(t, err)
	s := session{in: in, out: bufio.NewReader(strings.NewReader("")), stopGroup: func() error { return os.ErrPermission }}
	wantError(t, s.finish(), "DOT_E_POLICY: plugin group cleanup failed: permission denied")
}

func TestAStageThatIsGoneIsRefused(t *testing.T) {
	s := goodScript()
	s.end = "rm -r \"$DOT_STAGE_ROOT\"\n"
	e := scripted(t, s)
	wantErrorWith(t, Apply(context.Background(), e, true), ".dot-stage: no such file")
	wantUntouched(t, e)
}

func TestATargetThatIsNoFileIsKept(t *testing.T) {
	e := scripted(t, goodScript())
	must(t, e.Root.Mkdir("welcome.txt", 0700))
	if err := Apply(context.Background(), e, true); err == nil {
		t.Fatal("a folder in the place of a target was accepted")
	}
	if i, err := e.Root.Lstat("welcome.txt"); err != nil || !i.IsDir() {
		t.Fatal("the folder is gone", err)
	}
	if _, err := e.Root.Lstat("hello.txt"); !os.IsNotExist(err) {
		t.Fatal("the other target was written", err)
	}
}

func TestAnUnfinishedApplicationIsNotRepeated(t *testing.T) {
	e := scripted(t, goodScript())
	must(t, Apply(context.Background(), e, true))
	wantErrorWith(t, Apply(context.Background(), e, true), "DOT_E_RECOVERY_REQUIRED")
}

func TestARegistrationWithMoreBehindItIsRefused(t *testing.T) {
	e := scripted(t, goodScript())
	name := filepath.Join(e.Root.Name(), ".dot-plugin.json")
	manifest, err := os.ReadFile(name)
	must(t, err)
	must(t, os.WriteFile(name, append(manifest, " {}"...), 0600))
	wantErrorWith(t, Apply(context.Background(), e, true), "DOT_E_PROTOCOL: trailing JSON")
	wantUntouched(t, e)
}

func TestAnUnregisteredRootAppliesNothing(t *testing.T) {
	e := demoRoot(t)
	if err := Apply(context.Background(), e, true); !os.IsNotExist(err) {
		t.Fatal("got error", err)
	}
	must(t, os.WriteFile(filepath.Join(e.Root.Name(), ".dot-plugin.json"), []byte("{"), 0600))
	if err := Apply(context.Background(), e, true); err == nil {
		t.Fatal("half a registration was accepted")
	}
	wantUntouched(t, e)
}

func TestAPluginThatIsNoProgramIsRefused(t *testing.T) {
	e := demoRoot(t)
	source := filepath.Join(t.TempDir(), "plugin")
	must(t, os.WriteFile(source, []byte("no program\n"), 0700))
	must(t, Register(e, source))
	wantErrorWith(t, Apply(context.Background(), e, true), "exec format error")
	wantUntouched(t, e)
}

func TestProcessAssuranceNeedsItsRunner(t *testing.T) {
	e := demoRoot(t)
	source := filepath.Join(t.TempDir(), "plugin")
	must(t, os.WriteFile(source, []byte(goodScript().source()), 0700))
	must(t, RegisterWithAssurance(e, source, protocol.AssuranceProcess))
	// No dot-sandbox lies beside this test's own program.
	wantErrorWith(t, ApplyContained(context.Background(), e), "DOT_E_SANDBOX_UNAVAILABLE")
	wantUntouched(t, e)
	if _, _, err := pluginCommand(context.Background(), nil, "", "none"); err == nil {
		t.Fatal("an assurance that does not exist was accepted")
	}
}

func TestACommitAfterTheDeadlineIsNotBegun(t *testing.T) {
	e := demoRoot(t)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	wantErrorWith(t, commit(ctx, e, transaction.Plan{}, nil), "DOT_E_TIMEOUT: before transaction prepare")
	wantUntouched(t, e)
}

func TestStoppingWhatNeverStartedIsNoError(t *testing.T) {
	plugin, err := os.Open("/dev/null")
	must(t, err)
	defer plugin.Close()
	cmd, closeCommand, err := pluginCommand(context.Background(), plugin, "", protocol.AssuranceAudit)
	must(t, err)
	defer closeCommand()
	stop, err := configureProcess(cmd)
	must(t, err)
	must(t, stop())
}

func isOpen(fd uint64) bool {
	_, err := unix.FcntlInt(uintptr(fd), unix.F_GETFD, 0)
	return err == nil
}

// applyWith applies with room for that many more open files.
func applyWith(t *testing.T, e *transaction.Engine, more uint64) error {
	t.Helper()
	// The collector closes files that nobody holds any more: in the middle of
	// this, that would make room and pass over a step.
	defer debug.SetGCPercent(debug.SetGCPercent(-1))
	limit := uint64(0) // that many numbers below it are free, also between open files
	for free := uint64(0); free < more || isOpen(limit); limit++ {
		if !isOpen(limit) {
			free++
		}
	}
	var all syscall.Rlimit
	must(t, syscall.Getrlimit(syscall.RLIMIT_NOFILE, &all))
	few := all
	few.Cur = limit
	must(t, syscall.Setrlimit(syscall.RLIMIT_NOFILE, &few))
	defer func() { must(t, syscall.Setrlimit(syscall.RLIMIT_NOFILE, &all)) }()
	return Apply(context.Background(), e, true)
}

func TestAComputerOutOfFilesStartsNoPlugin(t *testing.T) {
	refused := map[string]bool{}
	for more := uint64(0); more < 64; more++ {
		e := scripted(t, goodScript())
		err := applyWith(t, e, more)
		state, statusErr := e.Status()
		e.Close()
		if err == nil {
			if len(refused) < 3 {
				t.Fatal("too few steps were refused:", refused)
			}
			return
		}
		refused[err.Error()] = true
		if statusErr != nil || state == "COMMITTED" {
			t.Fatalf("%d more files: state %s, error %v", more, state, statusErr)
		}
	}
	t.Fatal("no plugin started:", refused)
}
