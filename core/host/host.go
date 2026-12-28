// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

// Package host runs only explicitly registered, digest-pinned hello-profile plugins.
// Audit mode requires explicit consent. Process mode is a Linux-only experimental
// Landlock/seccomp boundary and fails closed when its enforcement is unavailable.
package host

import (
	"context"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"time"

	"github.com/sebastienrousseau/dot-core/protocol"
	"github.com/sebastienrousseau/dot-core/transaction"
)

type Manifest struct {
	ID        string `json:"id"`
	SHA256    string `json:"sha256"`
	Protocol  int    `json:"protocol"`
	Profile   string `json:"profile"`
	Assurance string `json:"assurance"`
}

// fits reports whether the manifest is of the hello plugin, registered for
// the required assurance.
func (m Manifest) fits(requiredAssurance string) bool {
	return m.ID == "org.dot.hello" && m.Protocol == 1 && m.Profile == protocol.HelloProfile && m.Assurance == requiredAssurance
}

func binary(path string) ([]byte, error) {
	f, b, err := openBinary(path)
	if f != nil {
		f.Close()
	}
	return b, err
}

// executable reports whether the file is a bounded regular file that only its
// owner can change.
func executable(i os.FileInfo) bool {
	return i.Mode().IsRegular() && i.Size() <= 16<<20 && i.Mode().Perm()&0022 == 0
}

func openBinary(path string) (*os.File, []byte, error) {
	i, err := os.Lstat(path)
	if err != nil {
		return nil, nil, err
	}
	if !executable(i) {
		return nil, nil, fmt.Errorf("DOT_E_PLUGIN_IDENTITY: binary type/mode/size")
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, nil, err
	}
	opened, err := f.Stat()
	if err != nil || !os.SameFile(i, opened) || !executable(opened) {
		f.Close()
		return nil, nil, fmt.Errorf("DOT_E_PLUGIN_IDENTITY: executable changed")
	}
	b, err := io.ReadAll(io.LimitReader(f, (16<<20)+1))
	if err != nil {
		f.Close()
		return nil, nil, err
	}
	if len(b) > 16<<20 {
		f.Close()
		return nil, nil, fmt.Errorf("DOT_E_PLUGIN_IDENTITY: binary limit")
	}
	return f, b, nil
}

func Register(e *transaction.Engine, source string) error {
	return RegisterWithAssurance(e, source, protocol.AssuranceAudit)
}

func RegisterWithAssurance(e *transaction.Engine, source, assurance string) error {
	if assurance != protocol.AssuranceAudit && assurance != protocol.AssuranceProcess {
		return fmt.Errorf("DOT_E_POLICY: unsupported assurance")
	}
	if !filepath.IsAbs(source) {
		return fmt.Errorf("DOT_E_POLICY: absolute executable required")
	}
	b, err := binary(source)
	if err != nil {
		return err
	}
	if err = createSynced(e.Root, ".dot-plugin", b, 0500); err != nil {
		return err
	}
	m := Manifest{
		ID: "org.dot.hello", SHA256: transaction.Digest(b), Protocol: 1,
		Profile: protocol.HelloProfile, Assurance: assurance,
	}
	if err = createSynced(e.Root, ".dot-plugin.json", protocol.Value(m), 0600); err != nil {
		return err
	}
	d, err := e.Root.Open(".")
	if err != nil {
		return err
	}
	defer d.Close()
	return d.Sync()
}

// createSynced writes a file that must not exist yet, and flushes it.
func createSynced(root *os.Root, name string, content []byte, mode os.FileMode) error {
	f, err := root.OpenFile(name, os.O_CREATE|os.O_EXCL|os.O_WRONLY, mode)
	if err != nil {
		return err
	}
	defer f.Close()
	if _, err = f.Write(content); err != nil {
		return err
	}
	return f.Sync()
}

func Apply(ctx context.Context, e *transaction.Engine, allowAudit bool) error {
	if !allowAudit {
		return fmt.Errorf("DOT_E_POLICY: explicit --allow-audit-plugin required; no OS sandbox")
	}
	return apply(ctx, e, protocol.AssuranceAudit)
}

func ApplyContained(ctx context.Context, e *transaction.Engine) error {
	return apply(ctx, e, protocol.AssuranceProcess)
}

func apply(ctx context.Context, e *transaction.Engine, requiredAssurance string) error {
	if err := e.Ready(); err != nil {
		return err
	}
	m, err := readManifest(e.Root, requiredAssurance)
	if err != nil {
		return err
	}
	plugin, err := openRegistered(e, m)
	if err != nil {
		return err
	}
	defer plugin.Close()
	if err = e.Root.Mkdir(".dot-stage", 0700); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	s, err := launch(ctx, cancel, plugin, filepath.Join(e.Root.Name(), ".dot-stage"), requiredAssurance)
	if err != nil {
		return err
	}
	defer s.close()
	p, described, err := s.converse(e, m)
	if err != nil {
		return err
	}
	if err = s.finish(); err != nil {
		return err
	}
	artifacts, err := collect(e.Root, p.Operations, described)
	if err != nil {
		return err
	}
	return commit(ctx, e, p, artifacts)
}

// readManifest reads the manifest Register wrote and checks its policy.
func readManifest(root *os.Root, requiredAssurance string) (Manifest, error) {
	var m Manifest
	info, err := root.Lstat(".dot-plugin.json")
	if err != nil {
		return m, err
	}
	if !info.Mode().IsRegular() || info.Mode().Perm() != 0600 || info.Size() > protocol.MaxFrame {
		return m, fmt.Errorf("DOT_E_PLUGIN_IDENTITY: manifest file")
	}
	f, err := root.Open(".dot-plugin.json")
	if err != nil {
		return m, err
	}
	defer f.Close()
	metadata, err := io.ReadAll(io.LimitReader(f, protocol.MaxFrame+1))
	if err != nil {
		return m, err
	}
	if err = protocol.Strict(metadata, &m); err != nil {
		return m, err
	}
	if !m.fits(requiredAssurance) {
		return m, fmt.Errorf("DOT_E_PLUGIN_IDENTITY: manifest policy")
	}
	return m, nil
}

// openRegistered opens the registered plugin if it still has the digest that
// the manifest pins.
func openRegistered(e *transaction.Engine, m Manifest) (*os.File, error) {
	plugin, b, err := openBinary(filepath.Join(e.Root.Name(), ".dot-plugin"))
	if err != nil {
		return nil, err
	}
	if transaction.Digest(b) != m.SHA256 {
		plugin.Close()
		return nil, fmt.Errorf("DOT_E_PLUGIN_IDENTITY: digest")
	}
	return plugin, nil
}

// collect reads the staged artifacts, which must be what the plugin
// described, and completes the operations with their snapshots.
func collect(root *os.Root, operations []transaction.Operation, described []protocol.Artifact) ([][]byte, error) {
	if len(described) != len(operations) {
		return nil, fmt.Errorf("DOT_E_ARTIFACT_MISMATCH: count")
	}
	info, err := root.Lstat(".dot-stage")
	if err != nil {
		return nil, err
	}
	if !info.IsDir() || info.Mode().Perm() != 0700 {
		return nil, fmt.Errorf("DOT_E_PATH_ESCAPE: stage replaced")
	}
	stage, err := root.OpenRoot(".dot-stage")
	if err != nil {
		return nil, err
	}
	defer stage.Close()
	artifacts := [][]byte{}
	for i, a := range described {
		data, s, err := readDescribed(stage, a, operations[i].Name)
		if err != nil {
			return nil, err
		}
		operations[i].After = s
		artifacts = append(artifacts, data)
	}
	return artifacts, nil
}

// readDescribed reads one artifact, which must fill the slot called name.
func readDescribed(stage *os.Root, a protocol.Artifact, name string) ([]byte, transaction.Snapshot, error) {
	if a.Name != name || a.Size < 1 || a.Size > transaction.MaxFile {
		return nil, transaction.Snapshot{}, fmt.Errorf("DOT_E_ARTIFACT_MISMATCH: slots")
	}
	data, s, err := transaction.ReadArtifact(stage, a.Name)
	if err != nil {
		return nil, s, err
	}
	if s.Digest != a.SHA256 || len(data) != a.Size || s.Mode != 0600 {
		return nil, s, fmt.Errorf("DOT_E_ARTIFACT_MISMATCH: sealed bytes")
	}
	return data, s, nil
}

// commit runs the transaction, unless the deadline passed. The deadline does
// not interrupt a commit that began.
func commit(ctx context.Context, e *transaction.Engine, p transaction.Plan, artifacts [][]byte) error {
	if err := ctx.Err(); err != nil {
		return fmt.Errorf("DOT_E_TIMEOUT: before transaction prepare: %w", err)
	}
	if _, err := e.Prepare(p, artifacts); err != nil {
		return err
	}
	if err := ctx.Err(); err != nil {
		return fmt.Errorf("DOT_E_TIMEOUT: before transaction commit; recover retained prepared evidence: %w", err)
	}
	if err := e.Commit(); err != nil {
		return err
	}
	return e.ApplyEffects()
}
