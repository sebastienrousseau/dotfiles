//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"bufio"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/sebastienrousseau/dot-core/protocol"
)

// host plays the core side of the conversation with run().
type host struct {
	t        *testing.T
	in       *os.File
	out      *bufio.Reader
	id       int
	finished chan error
}

// converse starts run() on pipes in place of the standard streams.
func converse(t *testing.T, stage string) *host {
	t.Helper()
	t.Setenv("DOT_STAGE_ROOT", stage)
	pluginIn, in, err := os.Pipe()
	must(t, err)
	out, pluginOut, err := os.Pipe()
	must(t, err)
	stdin, stdout := os.Stdin, os.Stdout
	os.Stdin, os.Stdout = pluginIn, pluginOut
	h := &host{t: t, in: in, out: bufio.NewReaderSize(out, 128), finished: make(chan error, 1)}
	go func() {
		err := run()
		pluginOut.Close()
		h.finished <- err
	}()
	t.Cleanup(func() {
		in.Close()
		out.Close()
		pluginIn.Close()
		os.Stdin, os.Stdout = stdin, stdout
	})
	return h
}

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func (h *host) send(method string, params any) {
	h.t.Helper()
	h.id++
	must(h.t, protocol.Write(h.in, protocol.Message{JSONRPC: "2.0", ID: h.id, Method: method, Params: protocol.Value(params)}))
}

// ask sends one request and requires the exact result.
func (h *host) ask(method string, params any, want string) {
	h.t.Helper()
	h.send(method, params)
	m, err := protocol.Read(h.out)
	must(h.t, err)
	if m.ID != h.id || string(m.Result) != want {
		h.t.Fatalf("%s: response %d is %s, want %s", method, m.ID, m.Result, want)
	}
}

// refuse sends one request and requires run() to stop with the exact error.
func (h *host) refuse(method string, params any, want string) {
	h.t.Helper()
	h.send(method, params)
	h.stopped(want)
}

func (h *host) stopped(want string) {
	h.t.Helper()
	if err := <-h.finished; err == nil || err.Error() != want {
		h.t.Fatalf("got error %v, want %q", err, want)
	}
	if left, _ := h.out.ReadByte(); left != 0 {
		h.t.Fatalf("a refused request was answered: %q", left)
	}
}

func request() protocol.Initialize {
	return protocol.Initialize{
		Protocol: 1, Profile: protocol.HelloProfile, RequiredAssurance: protocol.AssuranceAudit,
		Capabilities: protocol.HelloCapabilities, Nonce: strings.Repeat("a", 64),
	}
}

func (h *host) initialize() {
	h.t.Helper()
	h.ask("dot.initialize", request(), `{"protocol":1,"profile":"org.dot.hello/v1","assurance":"audit",`+
		`"capabilities":["materialize","plan","post-commit-effects","validate"],"nonce":"`+strings.Repeat("a", 64)+`","id":"org.dot.hello"}`)
	h.ask("dot.plan", struct{}{}, `{"names":["hello.txt","welcome.txt"],"effects":[{"kind":"sync","target":"managed-root","failure_policy":"required"}]}`)
}

func (h *host) materialize(stage string) {
	h.t.Helper()
	const digest = "1ada311b8924a6b3d56519d421845bc540769e4627d7f76e22b800ddf8cb9577"
	h.ask("dot.materialize", protocol.Materialize{Stage: stage},
		`{"artifacts":[{"name":"hello.txt","sha256":"`+digest+`","size":47},{"name":"welcome.txt","sha256":"`+digest+`","size":47}]}`)
}

func TestHelloMaterializesItsArtifacts(t *testing.T) {
	stage := t.TempDir()
	h := converse(t, stage)
	h.initialize()
	h.materialize(stage)
	for _, name := range []string{"hello.txt", "welcome.txt"} {
		path := filepath.Join(stage, name)
		b, err := os.ReadFile(path)
		must(t, err)
		info, err := os.Stat(path)
		must(t, err)
		if string(b) != "Hello from an unprivileged calculation plugin.\n" || info.Mode().Perm() != 0600 {
			t.Fatalf("%s holds %q with mode %v", name, b, info.Mode())
		}
	}
	h.ask("dot.validate", struct{}{}, `{"valid":true}`)
	h.ask("dot.shutdown", struct{}{}, `{"valid":true}`)
	must(t, <-h.finished)
}

func TestHelloRefusesABrokenConversation(t *testing.T) {
	const lifecycle = "DOT_E_PROTOCOL: lifecycle"
	missing := filepath.Join(t.TempDir(), "missing")
	for _, c := range []struct {
		name string
		play func(h *host, stage string)
	}{
		{"wrong first method", func(h *host, _ string) { h.refuse("dot.plan", request(), lifecycle) }},
		{"wrong id", func(h *host, _ string) {
			h.id = 1
			h.refuse("dot.initialize", request(), lifecycle)
		}},
		{"initialize params", func(h *host, _ string) {
			h.refuse("dot.initialize", map[string]int{"extra": 1}, `json: unknown field "extra"`)
		}},
		{"negotiation", func(h *host, _ string) {
			h.refuse("dot.initialize", protocol.Initialize{}, "DOT_E_PROTOCOL: negotiation")
		}},
		{"materialize params", func(h *host, _ string) {
			h.initialize()
			h.refuse("dot.materialize", json.RawMessage(`{"extra":1}`), `json: unknown field "extra"`)
		}},
		{"other stage", func(h *host, stage string) {
			h.initialize()
			h.refuse("dot.materialize", protocol.Materialize{Stage: stage + "/other"}, "DOT_E_POLICY: stage")
		}},
		{"missing stage", func(h *host, _ string) {
			must(h.t, os.Setenv("DOT_STAGE_ROOT", missing))
			h.initialize()
			h.refuse("dot.materialize", protocol.Materialize{Stage: missing}, "open "+missing+": no such file or directory")
		}},
		{"occupied stage", func(h *host, stage string) {
			h.initialize()
			must(h.t, os.WriteFile(filepath.Join(stage, "welcome.txt"), nil, 0600))
			h.refuse("dot.materialize", protocol.Materialize{Stage: stage}, "openat welcome.txt: file exists")
		}},
		{"changed content", func(h *host, stage string) {
			h.initialize()
			h.materialize(stage)
			must(h.t, os.WriteFile(filepath.Join(stage, "welcome.txt"), []byte("changed"), 0600))
			h.refuse("dot.validate", struct{}{}, "DOT_E_VALIDATION: staged content changed")
		}},
		{"removed content", func(h *host, stage string) {
			h.initialize()
			h.materialize(stage)
			must(h.t, os.Remove(filepath.Join(stage, "hello.txt")))
			h.refuse("dot.validate", struct{}{}, "openat hello.txt: no such file or directory")
		}},
	} {
		play(t, c.name, c.play)
	}
}

func TestHelloEndsWhenItsHostLeaves(t *testing.T) {
	for _, c := range []struct {
		name string
		play func(h *host, stage string)
	}{
		{"removed stage", func(h *host, stage string) {
			h.initialize()
			h.materialize(stage)
			must(h.t, os.RemoveAll(stage))
			h.refuse("dot.validate", struct{}{}, "open "+stage+": no such file or directory")
		}},
		{"closed output", func(h *host, _ string) {
			must(h.t, os.Stdout.Close())
			h.refuse("dot.initialize", request(), "write |1: file already closed")
		}},
		{"closed input", func(h *host, _ string) {
			h.initialize()
			h.in.Close()
			h.stopped("DOT_E_PROTOCOL: header")
		}},
	} {
		play(t, c.name, c.play)
	}
}

func play(t *testing.T, name string, part func(h *host, stage string)) {
	t.Run(name, func(t *testing.T) {
		stage := t.TempDir()
		part(converse(t, stage), stage)
	})
}
