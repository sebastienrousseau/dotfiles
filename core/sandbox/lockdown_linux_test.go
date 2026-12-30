//go:build linux && (amd64 || arm64)

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package sandbox

import (
	"debug/elf"
	"encoding/binary"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"unsafe"

	"golang.org/x/sys/unix"
)

// A lockdown cannot be undone, so each case runs in a child: this test binary
// again, running only TestAChildSaysWhatItMayStillDo, with the case's name in its environment.
const childCase = "DOT_TEST_LOCKDOWN"

// TestAChildSaysWhatItMayStillDo prints what a process can still do after a case. The
// thread stays locked, so that it ends with the test: the lockdown is of one
// thread, and the others still have to write the coverage.
func TestAChildSaysWhatItMayStillDo(t *testing.T) {
	name, stage := os.Getenv(childCase), os.Getenv("DOT_STAGE_ROOT")
	if name == "" {
		return // this is the parent; its other tests start the child
	}
	runtime.LockOSThread()
	fmt.Println(lockdowns[name]("/proc/self/fd/4", stage))
	fmt.Println("outside:", os.WriteFile(filepath.Join(filepath.Dir(stage), "outside"), nil, 0600))
	fmt.Println("stage:", os.WriteFile(filepath.Join(stage, "inside"), []byte("ok"), 0600))
	_, err := unix.Socket(unix.AF_INET, unix.SOCK_STREAM, 0)
	fmt.Println("socket:", err)
}

var lockdowns = map[string]func(plugin, stage string) error{
	"whole": Run,
	"a second time": func(plugin, stage string) error {
		return errors.Join(Run(plugin, stage), Run(plugin, stage))
	},
	"without its parent": func(string, string) error {
		return dieWithParent(func() int { return 1 })()
	},
	"when its parent ends": func(string, string) error {
		calls := 100
		return dieWithParent(func() int { calls++; return calls })()
	},
	"under a lower limit": func(string, string) error {
		return errors.Join(unix.Setrlimit(unix.RLIMIT_CPU, &unix.Rlimit{Cur: 1, Max: 1}), limits())
	},
	"without a free descriptor": func(plugin, stage string) error {
		var before unix.Rlimit
		err := errors.Join(unix.Getrlimit(unix.RLIMIT_NOFILE, &before),
			unix.Setrlimit(unix.RLIMIT_NOFILE, &unix.Rlimit{Cur: 0, Max: before.Max}),
			restrictPaths(plugin, stage))
		return errors.Join(err, unix.Setrlimit(unix.RLIMIT_NOFILE, &before))
	},
	"on a kernel without Landlock": func(plugin, stage string) error {
		return errors.Join(answerLandlock(unix.ENOSYS), restrictPaths(plugin, stage))
	},
	"on a kernel with an old Landlock": func(plugin, stage string) error {
		return errors.Join(answerLandlock(0), restrictPaths(plugin, stage))
	},
}

// answerLandlock has the kernel give this answer to who asks for its Landlock:
// an error, or with 0 the version 0.
func answerLandlock(answer syscall.Errno) error {
	filter := []unix.SockFilter{
		{Code: unix.BPF_LD | unix.BPF_W | unix.BPF_ABS, K: 0},
		{Code: unix.BPF_JMP | unix.BPF_JEQ | unix.BPF_K, Jf: 1, K: unix.SYS_LANDLOCK_CREATE_RULESET},
		{Code: unix.BPF_RET | unix.BPF_K, K: unix.SECCOMP_RET_ERRNO | uint32(answer)},
		{Code: unix.BPF_RET | unix.BPF_K, K: unix.SECCOMP_RET_ALLOW},
	}
	program := unix.SockFprog{Len: uint16(len(filter)), Filter: &filter[0]}
	return errors.Join(unix.Prctl(unix.PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0),
		unix.Prctl(unix.PR_SET_SECCOMP, unix.SECCOMP_MODE_FILTER, uintptr(unsafe.Pointer(&program)), 0, 0))
}

// elfFile is a program for a machine that does not exist. As an executable
// without an interpreter it passes every check, and only the kernel refuses
// it, once all rights are gone.
func elfFile(kind elf.Type, segment elf.ProgType) []byte {
	head := make([]byte, 64+56)
	copy(head, "\x7fELF\x02\x01\x01")
	binary.LittleEndian.PutUint16(head[16:], uint16(kind))
	binary.LittleEndian.PutUint16(head[18:], 0xfffe) // no such machine
	binary.LittleEndian.PutUint32(head[20:], 1)
	binary.LittleEndian.PutUint64(head[32:], 64) // where the one segment is
	binary.LittleEndian.PutUint16(head[52:], 64)
	binary.LittleEndian.PutUint16(head[54:], 56)
	binary.LittleEndian.PutUint16(head[56:], 1)
	binary.LittleEndian.PutUint32(head[64:], uint32(segment))
	return head
}

// lockDown runs a case in a child and returns what it printed.
func lockDown(t *testing.T, name string) string {
	t.Helper()
	parent := t.TempDir()
	plugin, stage := filepath.Join(parent, "plugin"), filepath.Join(parent, "stage")
	must(t, os.WriteFile(plugin, elfFile(elf.ET_EXEC, elf.PT_NOTE), 0500))
	must(t, os.Mkdir(stage, 0700))
	cmd := exec.Command(os.Args[0], "-test.run=^TestAChildSaysWhatItMayStillDo$")
	if testing.CoverMode() != "" {
		cmd.Args = append(cmd.Args, "-test.gocoverdir="+flag.Lookup("test.gocoverdir").Value.String())
	}
	cmd.Env = append(os.Environ(), childCase+"="+name, "DOT_STAGE_ROOT="+stage)
	// Core passes the runner and the plugin, already checked, as 3 and 4.
	image, err := os.Open(plugin)
	must(t, err)
	defer image.Close()
	cmd.ExtraFiles = []*os.File{image, image}
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("%s: %v %s", name, err, out)
	}
	return string(out)
}

func wantOutput(t *testing.T, got string, want ...string) {
	t.Helper()
	for _, text := range want {
		if !strings.Contains(got, text) {
			t.Fatalf("no %q in:\n%s", text, got)
		}
	}
}

func TestALockedProcessKeepsOnlyItsStage(t *testing.T) {
	wantOutput(t, lockDown(t, "whole"),
		"DOT_E_SANDBOX_UNAVAILABLE: start the plugin: exec format error\n",
		"/outside: permission denied\n", "stage: <nil>\n", "socket: operation not permitted\n")
}

func TestAFailedLockdownStepStopsTheRest(t *testing.T) {
	for name, want := range map[string]string{
		"a second time":                    "DOT_E_SANDBOX_UNAVAILABLE: parent-death signal: operation not permitted\n",
		"without its parent":               "parent already exited\nout",
		"when its parent ends":             "parent already exited\nout",
		"under a lower limit":              "operation not permitted\nout",
		"without a free descriptor":        "ruleset: too many open files\nout",
		"on a kernel without Landlock":     "ABI 0 (need 3)\nfunction not implemented\nout",
		"on a kernel with an old Landlock": "ABI 0 (need 3)\nout",
	} {
		t.Run(name, func(t *testing.T) { wantOutput(t, lockDown(t, name), want) })
	}
}

func TestLandlockRefusesAPathItCannotHold(t *testing.T) {
	parent := t.TempDir()
	file, missing := filepath.Join(parent, "file"), filepath.Join(parent, "missing")
	must(t, os.WriteFile(file, nil, 0500))
	for _, c := range []struct{ plugin, stage, want string }{
		{missing, parent, "path: no such file or directory"},
		{file, missing, "path: no such file or directory"},
		{file, file, "rule: invalid argument"}, // a stage has to be a folder
	} {
		if err := restrictPaths(c.plugin, c.stage); err == nil || err.Error() != c.want {
			t.Fatalf("%v: got %v, want %q", c, err, c.want)
		}
	}
}

func TestOnlyAStaticProgramOfThisUserIsAPlugin(t *testing.T) {
	parent := t.TempDir()
	stage, plugin := filepath.Join(parent, "stage"), filepath.Join(parent, "plugin")
	must(t, os.Mkdir(stage, 0700))
	t.Setenv("DOT_STAGE_ROOT", stage)
	for _, c := range []struct {
		image []byte
		want  string
	}{
		{elfFile(elf.ET_REL, elf.PT_NOTE), "DOT_E_PLUGIN_IDENTITY: process-assured plugin has unsupported ELF type ET_REL"},
		{elfFile(elf.ET_DYN, elf.PT_INTERP), "DOT_E_PLUGIN_IDENTITY: process-assured plugin must be statically linked"},
	} {
		must(t, os.WriteFile(plugin, c.image, 0700))
		if err := Run(plugin, stage); err == nil || err.Error() != c.want {
			t.Fatalf("got %v, want %q", err, c.want)
		}
	}
	if os.Geteuid() == 0 {
		return // every file here is root's own
	}
	if err := validate("/etc/passwd", stage); err == nil || err.Error() != "DOT_E_POLICY: sandbox paths must be owned by the effective user" {
		t.Fatal("ran the program of another user:", err)
	}
}
