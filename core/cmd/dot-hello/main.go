// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"

	"github.com/sebastienrousseau/dot-core/protocol"
)

const greeting = "Hello from an unprivileged calculation plugin.\n"

var targets = []string{"hello.txt", "welcome.txt"}

// steps is the only conversation the plugin takes part in, in order.
var steps = []struct {
	method string
	answer func(params json.RawMessage) (any, error)
}{
	{"dot.initialize", initialize},
	{"dot.plan", plan},
	{"dot.materialize", materialize},
	{"dot.validate", validate},
	{"dot.shutdown", shutdown},
}

func run() error {
	r := bufio.NewReaderSize(os.Stdin, 128)
	for i, step := range steps {
		m, err := protocol.Read(r)
		if err != nil {
			return err
		}
		if m.Method != step.method || m.ID != i+1 {
			return fmt.Errorf("DOT_E_PROTOCOL: lifecycle")
		}
		result, err := step.answer(m.Params)
		if err != nil {
			return err
		}
		if err = protocol.Write(os.Stdout, protocol.Message{JSONRPC: "2.0", ID: m.ID, Result: protocol.Value(result)}); err != nil {
			return err
		}
	}
	return nil
}

func initialize(params json.RawMessage) (any, error) {
	var p protocol.Initialize
	if err := protocol.Strict(params, &p); err != nil {
		return nil, err
	}
	return negotiate(p)
}

func plan(json.RawMessage) (any, error) {
	return protocol.Proposal{
		Names:   targets,
		Effects: []protocol.Effect{{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}},
	}, nil
}

func materialize(params json.RawMessage) (any, error) {
	var p protocol.Materialize
	if err := protocol.Strict(params, &p); err != nil {
		return nil, err
	}
	if p.Stage != os.Getenv("DOT_STAGE_ROOT") {
		return nil, fmt.Errorf("DOT_E_POLICY: stage")
	}
	stage, err := os.OpenRoot(p.Stage)
	if err != nil {
		return nil, err
	}
	defer stage.Close()
	sum := sha256.Sum256([]byte(greeting))
	out := protocol.Materialized{}
	for _, name := range targets {
		if err := create(stage, name); err != nil {
			return nil, err
		}
		out.Artifacts = append(out.Artifacts, protocol.Artifact{Name: name, SHA256: hex.EncodeToString(sum[:]), Size: len(greeting)})
	}
	return out, nil
}

// create writes the greeting to a file that must not exist yet.
func create(stage *os.Root, name string) error {
	f, err := stage.OpenFile(name, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	if _, err = f.Write([]byte(greeting)); err != nil {
		f.Close()
		return err
	}
	return f.Close()
}

func validate(json.RawMessage) (any, error) {
	stage, err := os.OpenRoot(os.Getenv("DOT_STAGE_ROOT"))
	if err != nil {
		return nil, err
	}
	defer stage.Close()
	for _, name := range targets {
		f, err := stage.Open(name)
		if err != nil {
			return nil, err
		}
		data, err := io.ReadAll(io.LimitReader(f, 65537))
		f.Close()
		if err != nil || string(data) != greeting {
			return nil, fmt.Errorf("DOT_E_VALIDATION: staged content changed")
		}
	}
	return protocol.Validated{Valid: true}, nil
}

func shutdown(json.RawMessage) (any, error) { return protocol.Validated{Valid: true}, nil }

func negotiate(p protocol.Initialize) (protocol.Identity, error) {
	nonce, err := hex.DecodeString(p.Nonce)
	if err != nil || len(nonce) != 32 || p.Protocol != 1 || p.Profile != protocol.HelloProfile ||
		(p.RequiredAssurance != protocol.AssuranceAudit && p.RequiredAssurance != protocol.AssuranceProcess) ||
		!equal(p.Capabilities, protocol.HelloCapabilities) {
		return protocol.Identity{}, fmt.Errorf("DOT_E_PROTOCOL: negotiation")
	}
	return protocol.Identity{
		Protocol: 1, Profile: protocol.HelloProfile, Assurance: p.RequiredAssurance,
		Capabilities: append([]string(nil), protocol.HelloCapabilities...), Nonce: p.Nonce, ID: "org.dot.hello",
	}, nil
}

func equal(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}
func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
