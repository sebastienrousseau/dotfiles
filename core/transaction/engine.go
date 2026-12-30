// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
)

var namePattern = regexp.MustCompile(`^[a-z][a-z0-9-]{0,30}\.txt$`)
var hashPattern = regexp.MustCompile(`^[a-f0-9]{64}$`)

type Engine struct {
	Root     *os.Root
	ID       string
	lockFile *os.File
	// Fault is a test-only injection point. The CLI never exposes it.
	Fault func(string) error
}

func Init(path string) error {
	if runtime.GOOS != "darwin" && runtime.GOOS != "linux" {
		return fmt.Errorf("DOT_E_POLICY: platform mutation driver unavailable")
	}
	if !filepath.IsAbs(path) {
		return fmt.Errorf("DOT_E_POLICY: absolute new directory required")
	}
	if err := os.Mkdir(path, 0700); err != nil {
		return err
	}
	r, err := os.OpenRoot(path)
	if err != nil {
		return err
	}
	defer r.Close()
	var nonce [32]byte
	_, _ = rand.Read(nonce[:]) // never fails: Go ends the program instead
	if err = write(r, ".dot-root", []byte("dot-hello-profile-v1:"+hex.EncodeToString(nonce[:])+"\n"), 0600); err != nil {
		return err
	}
	if err = syncDir(r); err != nil {
		return err
	}
	p, err := os.Open(filepath.Dir(path))
	if err != nil {
		return err
	}
	defer p.Close()
	return p.Sync()
}

func Open(path string) (*Engine, error) {
	if !filepath.IsAbs(path) {
		return nil, fmt.Errorf("DOT_E_POLICY: absolute root required")
	}
	i, err := os.Lstat(path)
	if err != nil {
		return nil, err
	}
	if !i.IsDir() {
		return nil, fmt.Errorf("DOT_E_POLICY: root must not be a symlink")
	}
	r, err := os.OpenRoot(path)
	if err != nil {
		return nil, err
	}
	e, err := adopt(r)
	if err != nil {
		r.Close()
		return nil, err
	}
	return e, nil
}

// adopt takes the lock of an initialized private root.
func adopt(r *os.Root) (*Engine, error) {
	if err := privateSelf(r); err != nil {
		return nil, err
	}
	b, _, err := read(r, ".dot-root")
	marker, marked := strings.CutPrefix(string(b), "dot-hello-profile-v1:")
	id := strings.TrimSuffix(marker, "\n")
	if err != nil || !marked || !hashPattern.MatchString(id) {
		return nil, fmt.Errorf("DOT_E_POLICY: not an initialized demo root")
	}
	l, err := lock(r)
	if err != nil {
		return nil, err
	}
	return &Engine{Root: r, ID: id, lockFile: l}, nil
}

// privateSelf requires the directory r is open on to be private.
func privateSelf(r *os.Root) error {
	f, err := r.Open(".")
	if err != nil {
		return err
	}
	defer f.Close()
	return privateDir(f)
}

func (e *Engine) Close() { e.lockFile.Close(); e.Root.Close() }
func (e *Engine) hit(point string) error {
	if e.Fault != nil {
		return e.Fault(point)
	}
	return nil
}
func (e *Engine) Observe(name string) (Snapshot, error) {
	if !namePattern.MatchString(name) {
		return Snapshot{}, fmt.Errorf("DOT_E_PATH_ESCAPE")
	}
	_, s, err := read(e.Root, name)
	return s, err
}
func ReadArtifact(root *os.Root, name string) ([]byte, Snapshot, error) {
	if !namePattern.MatchString(name) {
		return nil, Snapshot{}, fmt.Errorf("DOT_E_PATH_ESCAPE")
	}
	return read(root, name)
}

func syncDir(r *os.Root) error {
	f, err := r.Open(".")
	if err != nil {
		return err
	}
	defer f.Close()
	return f.Sync()
}
func write(r *os.Root, name string, b []byte, mode os.FileMode) error {
	f, err := r.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	defer f.Close()
	if _, err = f.Write(b); err != nil {
		return err
	}
	if err = f.Chmod(mode); err != nil {
		return err
	}
	if err = f.Sync(); err != nil {
		return err
	}
	return f.Close()
}
func (e *Engine) txn() (*os.Root, error) {
	i, err := e.Root.Lstat(".dot-txn")
	if err != nil {
		return nil, err
	}
	if !i.IsDir() {
		return nil, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: transaction type")
	}
	r, err := e.Root.OpenRoot(".dot-txn")
	if err != nil {
		return nil, err
	}
	if err = privateSelf(r); err != nil {
		r.Close()
		return nil, err
	}
	return r, nil
}

func (e *Engine) Status() (string, error) {
	if _, pending, err := e.archiveIntent(); err != nil {
		return "", err
	} else if pending {
		return "ARCHIVING", nil
	}
	r, err := e.txn()
	if os.IsNotExist(err) {
		return e.idleStatus()
	}
	if err != nil {
		return "", err
	}
	defer r.Close()
	prepared, err := durablePrepare(r)
	if err != nil {
		return "", err
	}
	if !prepared {
		return "ABANDONED", nil
	}
	s, state, err := e.loadOwned(r)
	if err == nil && state == "COMMITTED" {
		return effectsState(r, s)
	}
	return state, err
}

// idleStatus describes a root without a transaction: a stage left behind
// before Prepare is abandoned work.
func (e *Engine) idleStatus() (string, error) {
	stage, err := inspectDiscardDirectory(e.Root, ".dot-stage", "stage", 16)
	if err != nil {
		return "", err
	}
	if stage != nil {
		stage.close()
		return "ABANDONED", nil
	}
	if err = e.Ready(); err != nil {
		return "", err
	}
	return "IDLE", nil
}

// ReadState is intentionally a value-only observation helper, not an MCP transport.
func ReadState(path string) (string, error) {
	e, err := Open(path)
	if err != nil {
		return "", err
	}
	defer e.Close()
	return e.Status()
}
