// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"encoding/json"
	"fmt"
	"os"
)

func validate(p Plan) error {
	if !hashPattern.MatchString(p.RootID) {
		return fmt.Errorf("DOT_E_VALIDATION: root identity")
	}
	if !p.bounded() {
		return fmt.Errorf("DOT_E_VALIDATION: plan bounds")
	}
	seen := map[string]bool{}
	for _, o := range p.Operations {
		if !namePattern.MatchString(o.Name) || seen[o.Name] {
			return fmt.Errorf("DOT_E_PATH_ESCAPE: duplicate or invalid target")
		}
		seen[o.Name] = true
		if err := validateSnapshots(o); err != nil {
			return err
		}
	}
	return validateEffects(p.Effects)
}

// bounded reports whether the plan has a known version, whole digests and
// between 1 and 16 operations.
func (p Plan) bounded() bool {
	return p.Version == 1 && hashPattern.MatchString(p.Nonce) && hashPattern.MatchString(p.PluginDigest) &&
		hashPattern.MatchString(p.ProposalID) && len(p.Operations) >= 1 && len(p.Operations) <= 16
}

func validateSnapshots(o Operation) error {
	if !o.After.Exists || o.After.Mode != 0600 || !hashPattern.MatchString(o.After.Digest) {
		return fmt.Errorf("DOT_E_VALIDATION: artifact policy")
	}
	if o.Before.Exists && !o.Before.private() {
		return fmt.Errorf("DOT_E_VALIDATION: precondition")
	}
	if !o.Before.Exists && o.Before != (Snapshot{}) {
		return fmt.Errorf("DOT_E_VALIDATION: absent precondition")
	}
	return nil
}

// private reports whether the snapshot is of a file that only its owner can
// use, that the owner can read, and that has no special mode bit.
func (s Snapshot) private() bool {
	return hashPattern.MatchString(s.Digest) && s.Mode <= 0700 && s.Mode&0077 == 0 && s.Mode&0400 != 0
}

func validateEffects(effects []Effect) error {
	if len(effects) > 4 {
		return fmt.Errorf("DOT_E_VALIDATION: effect limit")
	}
	for _, effect := range effects {
		if effect != (Effect{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}) {
			return fmt.Errorf("DOT_E_POLICY: unsupported effect")
		}
	}
	return nil
}

// Prepare persists sealed bytes and backups before a PREPARED record. No target changes.
func (e *Engine) Prepare(p Plan, artifacts [][]byte) (string, error) {
	if err := e.admit(p, artifacts); err != nil {
		return "", err
	}
	r, err := e.beginTxn()
	if err != nil {
		return "", err
	}
	defer r.Close()
	for i, o := range p.Operations {
		if err = e.retain(r, i, o, artifacts[i]); err != nil {
			return "", err
		}
	}
	id, err := e.persistPlan(r, p)
	if err != nil {
		return "", err
	}
	if err = e.record(r, "PREPARED"); err != nil {
		return "", err
	}
	return id, e.hit("prepared")
}

// admit refuses a plan this root cannot take, before anything is written.
func (e *Engine) admit(p Plan, artifacts [][]byte) error {
	if _, pending, err := e.archiveIntent(); err != nil {
		return err
	} else if pending {
		return fmt.Errorf("DOT_E_RECOVERY_REQUIRED: archive in progress")
	}
	if p.RootID != e.ID {
		return fmt.Errorf("DOT_E_POLICY: plan belongs to a different root")
	}
	if err := validate(p); err != nil {
		return err
	}
	return matchArtifacts(p.Operations, artifacts)
}

func matchArtifacts(operations []Operation, artifacts [][]byte) error {
	if len(artifacts) != len(operations) {
		return fmt.Errorf("DOT_E_ARTIFACT_MISMATCH")
	}
	for i, o := range operations {
		if len(artifacts[i]) > MaxFile || Digest(artifacts[i]) != o.After.Digest {
			return fmt.Errorf("DOT_E_ARTIFACT_MISMATCH")
		}
	}
	return nil
}

// beginTxn creates the transaction directory durably and opens it.
func (e *Engine) beginTxn() (*os.Root, error) {
	if err := e.Root.Mkdir(".dot-txn", 0700); err != nil {
		return nil, fmt.Errorf("DOT_E_RECOVERY_REQUIRED: transaction already exists or cannot be created: %w", err)
	}
	if err := syncDir(e.Root); err != nil {
		return nil, err
	}
	if err := e.hit("prepare-created"); err != nil {
		return nil, err
	}
	return e.txn()
}

// retain stores the backup and the new content of operation i.
func (e *Engine) retain(r *os.Root, i int, o Operation, artifact []byte) error {
	if err := e.backUp(r, i, o); err != nil {
		return err
	}
	name := fmt.Sprintf("artifact-%d", i)
	if err := write(r, name, artifact, 0600); err != nil {
		return err
	}
	_, actual, err := read(r, name)
	if err != nil {
		return err
	}
	if actual != o.After {
		return fmt.Errorf("DOT_E_ARTIFACT_MISMATCH: metadata")
	}
	return e.hit(fmt.Sprintf("prepare-artifact-%d", i))
}

// backUp stores the present target of operation i, if there is one.
func (e *Engine) backUp(r *os.Root, i int, o Operation) error {
	b, s, err := read(e.Root, o.Name)
	if err != nil {
		return err
	}
	if s != o.Before {
		return fmt.Errorf("DOT_E_CONFLICT: %s", o.Name)
	}
	if !s.Exists {
		return nil
	}
	return write(r, fmt.Sprintf("backup-%d", i), b, os.FileMode(s.Mode))
}

// persistPlan seals the plan, stores it durably and returns its ID.
func (e *Engine) persistPlan(r *os.Root, p Plan) (string, error) {
	sealed, err := Seal(p)
	if err != nil {
		return "", err
	}
	b, err := json.Marshal(sealed)
	if err != nil {
		return "", err
	}
	if err = write(r, "plan.json", b, 0600); err != nil {
		return "", err
	}
	if err = syncDir(r); err != nil {
		return "", err
	}
	return sealed.ID, e.hit("prepare-sealed")
}
