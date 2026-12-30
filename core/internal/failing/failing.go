//go:build linux && (amd64 || arm64)

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

// Package failing makes a chosen file call of the kernel fail, for tests that
// ask what is left of a person's files when a disk does.
package failing

import (
	"fmt"
	"os"
	"runtime"
	"slices"
	"strings"
	"syscall"
	"unsafe"

	"golang.org/x/sys/unix"
)

// calls are the ones that work on files. Close is left out: what it would
// report, Sync reported before.
var calls = []uint32{
	unix.SYS_OPENAT, unix.SYS_READ, unix.SYS_WRITE, unix.SYS_FSYNC, unix.SYS_FTRUNCATE,
	unix.SYS_RENAMEAT, unix.SYS_RENAMEAT2, unix.SYS_UNLINKAT, unix.SYS_MKDIRAT,
	unix.SYS_FSTAT, unix.SYS_NEWFSTATAT, unix.SYS_GETDENTS64, unix.SYS_FCHMOD, unix.SYS_FLOCK,
}

// onDescriptor are those of them that take an open file. Others than the
// work's own write as well: the Go runtime, to wake itself, and go test.
var onDescriptor = []uint32{unix.SYS_READ, unix.SYS_WRITE, unix.SYS_FSTAT}

// The kernel's own structures: struct seccomp_notif and seccomp_notif_resp.
type notice struct {
	id         uint64
	pid, flags uint32
	number     int32
	arch       uint32
	pointer    uint64
	args       [6]uint64
}

type answer struct {
	id    uint64
	value int64
	errno int32
	flags uint32
}

const (
	receive     = 0xc0502100 // SECCOMP_IOCTL_NOTIF_RECV
	send        = 0xc0182101 // SECCOMP_IOCTL_NOTIF_SEND
	letThrough  = 1          // SECCOMP_USER_NOTIF_FLAG_CONTINUE
	newListener = 1 << 3     // SECCOMP_FILTER_FLAG_NEW_LISTENER
)

// None says that the work made fewer calls.
const None = -1

// Nth does the work, in which the nth file call in dir fails with EIO, and all
// later ones too if forGood. It returns the work's error and the number of the
// system call that failed first, or None. The work must not hand its files to
// another goroutine.
func Nth(dir string, n int, forGood bool, work func() error) (failed int, err error) {
	listener, done, seen := make(chan int), make(chan struct{}), make(chan int)
	go func() {
		// The thread is never unlocked, so it ends with the goroutine: a
		// filter cannot be taken off.
		runtime.LockOSThread()
		listener <- listen()
		err = work()
		close(done)
	}()
	fd := <-listener
	defer unix.Close(fd)
	go func() { seen <- supervise(fd, dir, n, forGood, done) }()
	failed = <-seen
	return failed, err
}

// listen has the kernel ask before each of the calls on this thread.
func listen() int {
	filter := []unix.SockFilter{{Code: unix.BPF_LD | unix.BPF_W | unix.BPF_ABS, K: 0}}
	for _, number := range calls {
		filter = append(filter,
			unix.SockFilter{Code: unix.BPF_JMP | unix.BPF_JEQ | unix.BPF_K, Jf: 1, K: number},
			unix.SockFilter{Code: unix.BPF_RET | unix.BPF_K, K: unix.SECCOMP_RET_USER_NOTIF})
	}
	filter = append(filter, unix.SockFilter{Code: unix.BPF_RET | unix.BPF_K, K: unix.SECCOMP_RET_ALLOW})
	program := unix.SockFprog{Len: uint16(len(filter)), Filter: &filter[0]}
	must(unix.Prctl(unix.PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0))
	fd, _, errno := unix.Syscall(unix.SYS_SECCOMP, unix.SECCOMP_SET_MODE_FILTER, newListener, uintptr(unsafe.Pointer(&program)))
	must(problem(errno))
	return int(fd)
}

// problem is nil for the number that means none.
func problem(errno syscall.Errno) error {
	if errno == 0 {
		return nil
	}
	return errno
}

func must(err error) {
	if err != nil {
		panic(err)
	}
}

// supervisor answers for the kernel while the work runs.
type supervisor struct {
	listener int
	dir      string
	n        int
	forGood  bool
	count    int // of the calls that count, so far
	failed   int // the call it failed first, or None
}

// supervise answers until the work is done, and returns the call it failed
// first.
func supervise(listener int, dir string, n int, forGood bool, done <-chan struct{}) int {
	s := supervisor{listener: listener, dir: dir, n: n, forGood: forGood, failed: None}
	for {
		ready := []unix.PollFd{{Fd: int32(listener), Events: unix.POLLIN}}
		_, _ = unix.Poll(ready, 5) // no answer in 5 ms: see if the work is done
		if ready[0].Revents&unix.POLLIN != 0 {
			s.answerOne()
		} else if ended(done) {
			return s.failed
		}
	}
}

// answerOne lets the call that waits through, or fails it. A signal may take
// the call back before either request; the answer then goes to nobody, and the
// kernel asks again.
func (s *supervisor) answerOne() {
	var call notice
	_ = ask(s.listener, receive, unsafe.Pointer(&call)) // a call taken back leaves id 0, which has no answer
	counts := !slices.Contains(onDescriptor, uint32(call.number)) || within(s.dir, call.args[0])
	fails := counts && s.mustFail(s.count+1)
	reply := answer{id: call.id, flags: letThrough}
	if fails {
		reply = answer{id: call.id, errno: -int32(unix.EIO)}
	}
	if ask(s.listener, send, unsafe.Pointer(&reply)) != 0 || !counts {
		return
	}
	s.count++
	if fails && s.failed == None {
		s.failed = int(call.number)
	}
}

// mustFail reports whether the call with this number, from 1, is to fail.
func (s *supervisor) mustFail(number int) bool {
	return number == s.n || s.forGood && number > s.n
}

func ended(done <-chan struct{}) bool {
	select {
	case <-done:
		return true
	default:
		return false
	}
}

func ask(listener int, request uintptr, argument unsafe.Pointer) syscall.Errno {
	_, _, errno := unix.Syscall(unix.SYS_IOCTL, uintptr(listener), request, uintptr(argument))
	return errno
}

// within reports whether the open file with this number is in dir.
func within(dir string, fd uint64) bool {
	path, err := os.Readlink(fmt.Sprintf("/proc/self/fd/%d", fd))
	return err == nil && strings.HasPrefix(path, dir)
}

// MemoryDisk puts the folders t.TempDir makes from here on in memory where the
// system has a place for it: these tests sync thousands of files.
func MemoryDisk() {
	const memory = "/dev/shm"
	if unix.Access(memory, unix.W_OK) == nil {
		os.Setenv("TMPDIR", memory)
	}
}
