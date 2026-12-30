//go:build linux && (amd64 || arm64)

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package failing

import (
	"errors"
	"os"
	"path/filepath"
	"syscall"
	"testing"
	"time"
)

func TestOnlyTheChosenFileCallFails(t *testing.T) {
	dir := t.TempDir()
	first, second := filepath.Join(dir, "first"), filepath.Join(dir, "second")
	work := func() error {
		return errors.Join(os.Mkdir(first, 0700), os.Mkdir(second, 0700))
	}
	failed, err := Nth(dir, 2, false, work)
	if failed != syscall.SYS_MKDIRAT || !errors.Is(err, syscall.EIO) {
		t.Fatal("the second call did not fail:", err, failed)
	}
	if _, err = os.Stat(first); err != nil {
		t.Fatal("the first call failed as well:", err)
	}
	if _, err = os.Stat(second); !os.IsNotExist(err) {
		t.Fatal("the second call was made:", err)
	}
	if failed, err = Nth(dir, 9, false, func() error { return os.Remove(first) }); failed != None || err != nil {
		t.Fatal("a ninth call where there is one:", err, failed)
	}
	if _, err = Nth(dir, 1, true, work); !errors.Is(err, syscall.EIO) {
		t.Fatal("a disk that fails for good:", err)
	}
	if left, _ := os.ReadDir(dir); len(left) != 0 {
		t.Fatal("a failed disk was written to:", left)
	}
}

func TestTheFirstOfManyFailuresIsNamed(t *testing.T) {
	dir := t.TempDir()
	failed, _ := Nth(dir, 1, true, func() error {
		return errors.Join(os.Mkdir(filepath.Join(dir, "new"), 0700), os.Remove(filepath.Join(dir, "old")))
	})
	if failed != syscall.SYS_MKDIRAT {
		t.Fatal("named another call than the first that failed:", failed)
	}
}

func TestAWriteElsewhereGoesThrough(t *testing.T) {
	elsewhere, err := os.Create(filepath.Join(t.TempDir(), "log"))
	if err != nil {
		t.Fatal(err)
	}
	defer elsewhere.Close()
	failed, err := Nth(t.TempDir(), 1, true, func() error {
		time.Sleep(20 * time.Millisecond) // longer than the supervisor waits
		_, err := elsewhere.WriteString("text")
		return err
	})
	if err != nil || failed != None {
		t.Fatal("a write to another folder failed:", err, failed)
	}
}

func TestAWriteElsewhereIsNotCounted(t *testing.T) {
	dir := t.TempDir()
	elsewhere, err := os.Create(filepath.Join(t.TempDir(), "log"))
	if err != nil {
		t.Fatal(err)
	}
	defer elsewhere.Close()
	failed, err := Nth(dir, 2, false, func() error {
		_, err := elsewhere.WriteString("text")
		return errors.Join(err, os.Mkdir(filepath.Join(dir, "first"), 0700))
	})
	if err != nil || failed != None {
		t.Fatal("a write to another folder moved the count:", err, failed)
	}
}

func TestAKernelThatCannotDoThisStopsTheTest(t *testing.T) {
	defer func() {
		if recover() != syscall.ENOSYS {
			t.Fatal("went on without the filter")
		}
	}()
	must(problem(syscall.ENOSYS))
}

func TestAMemoryDiskIsUsedWhereThereIsOne(t *testing.T) {
	t.Setenv("TMPDIR", "/before")
	_, err := os.Stat("/dev/shm")
	MemoryDisk()
	if inMemory := os.TempDir() == "/dev/shm"; inMemory != (err == nil) {
		t.Fatal("temporary folders are in", os.TempDir())
	}
}

func TestACallThatWasTakenBackIsNotCounted(t *testing.T) {
	s := supervisor{listener: listenForNobody(t), dir: "/", n: 1, forGood: true, failed: None}
	s.answerOne()
	if s.count != 0 || s.failed != None {
		t.Fatal("counted a call that nobody made:", s.count, s.failed)
	}
}

// listenForNobody is an open file at which no call ever waits.
func listenForNobody(t *testing.T) int {
	file, err := os.Open(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { file.Close() })
	return int(file.Fd())
}
