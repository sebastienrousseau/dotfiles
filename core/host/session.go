// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package host

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"os/exec"
	"sync"
	"time"

	"github.com/sebastienrousseau/dot-core/protocol"
	"github.com/sebastienrousseau/dot-core/transaction"
)

type boundedLog struct {
	mu       sync.Mutex
	n        int
	overflow bool
}

// Write keeps draining past the budget and only records the overflow.
// Returning an error would stop exec's copy goroutine, leaving the plugin
// blocked on (or killed by) a full stderr pipe instead of being rejected
// for the overflow once it exits.
func (l *boundedLog) Write(b []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.n += len(b)
	if l.n > 8192 {
		l.overflow = true
	}
	return len(b), nil
}

// session is a running plugin and the conversation with it.
type session struct {
	cmd          *exec.Cmd
	stage        string
	cancel       context.CancelFunc
	stopGroup    func() error
	closeCommand func()
	in           io.WriteCloser
	out          *bufio.Reader
	log          boundedLog
	requestID    int
	reaped       bool
}

// launch starts the plugin in the stage directory. The caller must close the
// session it returns.
func launch(ctx context.Context, cancel context.CancelFunc, plugin *os.File, stage, assurance string) (*session, error) {
	cmd, closeCommand, err := pluginCommand(ctx, plugin, stage, assurance)
	if err != nil {
		return nil, err
	}
	s := &session{cmd: cmd, stage: stage, cancel: cancel, closeCommand: closeCommand}
	if err = s.start(ctx); err != nil {
		closeCommand()
		return nil, err
	}
	return s, nil
}

func (s *session) start(ctx context.Context) (err error) {
	if s.stopGroup, err = configureProcess(s.cmd); err != nil {
		return err
	}
	s.cmd.Dir = s.stage
	s.cmd.Env = []string{"LANG=C", "DOT_STAGE_ROOT=" + s.stage}
	s.cmd.WaitDelay = time.Second
	s.cmd.Stderr = &s.log
	if s.in, err = s.cmd.StdinPipe(); err != nil {
		return err
	}
	out, err := s.cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err = s.cmd.Start(); err != nil {
		return err
	}
	// A descendant holding stdout must not defeat the parent's deadline.
	go func() { <-ctx.Done(); s.in.Close(); out.Close() }()
	s.out = bufio.NewReaderSize(io.LimitReader(out, 8*protocol.MaxFrame), 128)
	return nil
}

// close stops a plugin that finish has not reaped. The caller already has the
// error that ended the session, so a failure to stop adds nothing to it.
func (s *session) close() {
	s.in.Close()
	if !s.reaped {
		s.cancel()
		_ = s.stopGroup()
		_ = s.cmd.Wait()
	}
	s.closeCommand()
}

// finish requires the plugin to end its output and exit cleanly.
func (s *session) finish() error {
	s.in.Close()
	if _, err := s.out.ReadByte(); err != io.EOF {
		return fmt.Errorf("DOT_E_PROTOCOL: trailing stdout")
	}
	// Kill the group before reaping its leader, so its PID cannot be reused
	// between Wait and a later group signal. This also cleans up background
	// children that closed their protocol descriptors before the leader exited.
	if err := s.stopGroup(); err != nil {
		return fmt.Errorf("DOT_E_POLICY: plugin group cleanup failed: %w", err)
	}
	err := s.cmd.Wait()
	s.reaped = true
	if s.log.overflow {
		return fmt.Errorf("DOT_E_PROTOCOL: stderr budget")
	}
	if err != nil {
		return fmt.Errorf("DOT_E_PROTOCOL: plugin failed")
	}
	return nil
}

// call sends one request and decodes the result of its response.
func (s *session) call(method string, params any, result any) error {
	s.requestID++
	if err := protocol.Write(s.in, protocol.Message{JSONRPC: "2.0", ID: s.requestID, Method: method, Params: protocol.Value(params)}); err != nil {
		return err
	}
	response, err := protocol.Read(s.out)
	if err != nil {
		return err
	}
	if response.ID != s.requestID || response.Method != "" || len(response.Params) != 0 || len(response.Result) == 0 {
		return fmt.Errorf("DOT_E_PROTOCOL: response correlation")
	}
	return protocol.Strict(response.Result, result)
}

// converse runs the whole conversation. It returns the plan, still without
// the snapshots of the artifacts, and the artifacts the plugin described.
func (s *session) converse(e *transaction.Engine, m Manifest) (transaction.Plan, []protocol.Artifact, error) {
	var p transaction.Plan
	nonce, err := s.initialize(m)
	if err != nil {
		return p, nil, err
	}
	var proposal protocol.Proposal
	if err = s.call("dot.plan", struct{}{}, &proposal); err != nil {
		return p, nil, err
	}
	if err = checkProposal(proposal); err != nil {
		return p, nil, err
	}
	if p, err = planProposal(e, m, nonce, proposal); err != nil {
		return p, nil, err
	}
	described, err := s.materialize()
	return p, described, err
}

// initialize negotiates the profile and returns the nonce it used.
func (s *session) initialize(m Manifest) (string, error) {
	var nonce [32]byte
	if _, err := rand.Read(nonce[:]); err != nil {
		return "", err
	}
	request := protocol.Initialize{
		Protocol: 1, Profile: protocol.HelloProfile,
		RequiredAssurance: m.Assurance,
		Capabilities:      append([]string(nil), protocol.HelloCapabilities...), Nonce: hex.EncodeToString(nonce[:]),
	}
	var identity protocol.Identity
	if err := s.call("dot.initialize", request, &identity); err != nil {
		return "", err
	}
	return request.Nonce, validateIdentity(m, request, identity)
}

// materialize has the plugin fill the stage, confirm it and shut down.
func (s *session) materialize() ([]protocol.Artifact, error) {
	var materialized protocol.Materialized
	if err := s.call("dot.materialize", protocol.Materialize{Stage: s.stage}, &materialized); err != nil {
		return nil, err
	}
	var validated protocol.Validated
	if err := s.call("dot.validate", struct{}{}, &validated); err != nil {
		return nil, err
	}
	if !validated.Valid {
		return nil, fmt.Errorf("DOT_E_VALIDATION: plugin rejected stage")
	}
	return materialized.Artifacts, s.call("dot.shutdown", struct{}{}, &validated)
}

// checkProposal allows only the two hello targets and their one effect.
func checkProposal(proposal protocol.Proposal) error {
	if len(proposal.Names) != 2 || proposal.Names[0] != "hello.txt" || proposal.Names[1] != "welcome.txt" {
		return fmt.Errorf("DOT_E_POLICY: hello allowlist")
	}
	if len(proposal.Effects) != 1 || proposal.Effects[0] != (protocol.Effect{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}) {
		return fmt.Errorf("DOT_E_POLICY: hello effect allowlist")
	}
	return nil
}

// planProposal turns the proposal into a plan over the present targets.
func planProposal(e *transaction.Engine, m Manifest, nonce string, proposal protocol.Proposal) (transaction.Plan, error) {
	p := transaction.Plan{Version: 1, RootID: e.ID, Nonce: nonce, PluginDigest: m.SHA256}
	for _, name := range proposal.Names {
		before, err := e.Observe(name)
		if err != nil {
			return p, err
		}
		p.Operations = append(p.Operations, transaction.Operation{Name: name, Before: before})
	}
	for _, effect := range proposal.Effects {
		p.Effects = append(p.Effects, transaction.Effect{
			Kind: effect.Kind, Target: effect.Target, FailurePolicy: effect.FailurePolicy,
		})
	}
	b, err := transaction.Canonical(p)
	if err != nil {
		return p, err
	}
	p.ProposalID = transaction.Digest(b)
	return p, nil
}

func validateIdentity(m Manifest, request protocol.Initialize, identity protocol.Identity) error {
	if identity.ID != m.ID || identity.Protocol != request.Protocol || identity.Profile != request.Profile ||
		identity.Assurance != request.RequiredAssurance || identity.Nonce != request.Nonce ||
		len(identity.Capabilities) != len(request.Capabilities) {
		return fmt.Errorf("DOT_E_PLUGIN_IDENTITY: handshake downgrade or mismatch")
	}
	for i := range request.Capabilities {
		if identity.Capabilities[i] != request.Capabilities[i] {
			return fmt.Errorf("DOT_E_PLUGIN_IDENTITY: capability mismatch")
		}
	}
	return nil
}
