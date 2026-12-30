//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package host

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/sebastienrousseau/dot-core/protocol"
	"github.com/sebastienrousseau/dot-core/transaction"
)

// script is a plugin written in sh. Each field holds the commands for one
// step of the conversation, so a test can misbehave at exactly that step.
type script struct {
	initialize, plan, materialize, validate, shutdown, end string
}

const scriptPrelude = `#!/bin/sh
ask() {
  IFS= read -r header
  IFS= read -r blank
  header=${header#Content-Length: }
  body=$(dd bs=1 count="${header%?}" 2>/dev/null)
}
answer() {
  message="{\"jsonrpc\":\"2.0\",\"id\":$1,\"result\":$2}"
  printf 'Content-Length: %d\r\n\r\n%s' "${#message}" "$message"
}
ask
nonce=${body#*\"nonce\":\"}
nonce=${nonce%%\"*}
`

// answer is the command that sends result as the response to request id.
func answer(id int, result any) string {
	quoted := strings.ReplaceAll(string(protocol.Value(result)), "NONCE", `'"$nonce"'`)
	return fmt.Sprintf("answer %d '%s'\n", id, quoted)
}

func goodIdentity() protocol.Identity {
	return protocol.Identity{
		Protocol: 1, Profile: protocol.HelloProfile, Assurance: protocol.AssuranceAudit,
		Capabilities: protocol.HelloCapabilities, Nonce: "NONCE", ID: "org.dot.hello",
	}
}

func goodProposal() protocol.Proposal {
	return protocol.Proposal{
		Names:   []string{"hello.txt", "welcome.txt"},
		Effects: []protocol.Effect{{Kind: "sync", Target: "managed-root", FailurePolicy: "required"}},
	}
}

func goodArtifacts() protocol.Materialized {
	digest := transaction.Digest([]byte("text"))
	return protocol.Materialized{Artifacts: []protocol.Artifact{
		{Name: "hello.txt", SHA256: digest, Size: 4}, {Name: "welcome.txt", SHA256: digest, Size: 4},
	}}
}

const writeArtifacts = "umask 077\nprintf text >hello.txt\nprintf text >welcome.txt\n"

func goodScript() script {
	return script{
		initialize:  answer(1, goodIdentity()),
		plan:        answer(2, goodProposal()),
		materialize: writeArtifacts + answer(3, goodArtifacts()),
		validate:    answer(4, protocol.Validated{Valid: true}),
		shutdown:    answer(5, protocol.Validated{Valid: true}),
	}
}

func (s script) source() string {
	return scriptPrelude + s.initialize + "ask\n" + s.plan + "ask\n" + s.materialize +
		"ask\n" + s.validate + "ask\n" + s.shutdown + s.end
}

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func wantError(t *testing.T, err error, want string) {
	t.Helper()
	if err == nil || err.Error() != want {
		t.Fatalf("got error %v, want %q", err, want)
	}
}

// demoRoot opens a new managed root.
func demoRoot(t *testing.T) *transaction.Engine {
	t.Helper()
	root := filepath.Join(t.TempDir(), "demo")
	must(t, transaction.Init(root))
	e, err := transaction.Open(root)
	must(t, err)
	t.Cleanup(e.Close)
	return e
}

// scripted registers the script as the plugin of a new managed root.
func scripted(t *testing.T, s script) *transaction.Engine {
	t.Helper()
	e := demoRoot(t)
	source := filepath.Join(t.TempDir(), "plugin")
	must(t, os.WriteFile(source, []byte(s.source()), 0700))
	must(t, Register(e, source))
	return e
}

func wantUntouched(t *testing.T, e *transaction.Engine) {
	t.Helper()
	for _, name := range []string{"hello.txt", "welcome.txt", ".dot-txn"} {
		if _, err := e.Root.Lstat(name); !os.IsNotExist(err) {
			t.Fatal("a refused plugin left", name, err)
		}
	}
}

func TestScriptedPluginIsApplied(t *testing.T) {
	e := scripted(t, goodScript())
	must(t, Apply(context.Background(), e, true))
	state, err := e.Status()
	if err != nil || state != "COMMITTED" {
		t.Fatal(state, err)
	}
	for _, name := range []string{"hello.txt", "welcome.txt"} {
		if got := mustRead(t, filepath.Join(e.Root.Name(), name)); string(got) != "text" {
			t.Fatalf("%s holds %q", name, got)
		}
	}
}

// TestHostRefusesABrokenConversation pins the reason for each way a plugin can break
// the conversation. Nothing may reach the transaction engine.
func TestHostRefusesABrokenConversation(t *testing.T) {
	const correlation = "DOT_E_PROTOCOL: response correlation"
	const sealed = "DOT_E_ARTIFACT_MISMATCH: sealed bytes"
	const slots = "DOT_E_ARTIFACT_MISMATCH: slots"
	for _, c := range []struct {
		name, want string
		change     func(*script)
	}{
		{"response id", correlation, func(s *script) { s.initialize = answer(2, goodIdentity()) }},
		{"identity", "DOT_E_PLUGIN_IDENTITY: handshake downgrade or mismatch", func(s *script) {
			identity := goodIdentity()
			identity.Nonce = "replayed"
			s.initialize = answer(1, identity)
		}},
		{"names", "DOT_E_POLICY: hello allowlist", func(s *script) {
			proposal := goodProposal()
			proposal.Names[1] = "other.txt"
			s.plan = answer(2, proposal)
		}},
		{"effects", "DOT_E_POLICY: hello effect allowlist", func(s *script) {
			proposal := goodProposal()
			proposal.Effects = nil
			s.plan = answer(2, proposal)
		}},
		{"unknown field", `json: unknown field "extra"`, func(s *script) { s.materialize = answer(3, map[string]int{"extra": 1}) }},
		{"rejected stage", "DOT_E_VALIDATION: plugin rejected stage", func(s *script) { s.validate = answer(4, protocol.Validated{}) }},
		{"shutdown", correlation, func(s *script) { s.shutdown = answer(4, protocol.Validated{Valid: true}) }},
		{"trailing output", "DOT_E_PROTOCOL: trailing stdout", func(s *script) { s.end = "printf x\n" }},
		{"exit status", "DOT_E_PROTOCOL: plugin failed", func(s *script) { s.end = "exit 3\n" }},
		{"late stderr", "DOT_E_PROTOCOL: stderr budget", func(s *script) { s.end = "head -c 9000 /dev/zero >&2\nexit 3\n" }},
		{"artifact count", "DOT_E_ARTIFACT_MISMATCH: count", func(s *script) {
			s.materialize = writeArtifacts + answer(3, protocol.Materialized{Artifacts: goodArtifacts().Artifacts[:1]})
		}},
		{"stage replaced", "DOT_E_PATH_ESCAPE: stage replaced", func(s *script) { s.end = "chmod 0755 .\n" }},
		{"slot name", slots, func(s *script) { s.changeArtifact(func(a *protocol.Artifact) { a.Name = "hello.txt" }) }},
		{"empty artifact", slots, func(s *script) { s.changeArtifact(func(a *protocol.Artifact) { a.Size = 0 }) }},
		{"large artifact", slots, func(s *script) { s.changeArtifact(func(a *protocol.Artifact) { a.Size = transaction.MaxFile + 1 }) }},
		{"artifact digest", sealed, func(s *script) { s.changeArtifact(func(a *protocol.Artifact) { a.SHA256 = strings.Repeat("0", 64) }) }},
		{"artifact size", sealed, func(s *script) { s.changeArtifact(func(a *protocol.Artifact) { a.Size = 5 }) }},
		{"artifact mode", sealed, func(s *script) { s.end = "chmod 0400 welcome.txt\n" }},
		{"shared artifact", "DOT_E_POLICY: not a private owned regular file", func(s *script) { s.end = "chmod 0644 welcome.txt\n" }},
	} {
		t.Run(c.name, func(t *testing.T) {
			s := goodScript()
			c.change(&s)
			e := scripted(t, s)
			wantError(t, Apply(context.Background(), e, true), c.want)
			wantUntouched(t, e)
			if _, err := e.Root.Lstat(".dot-stage"); err != nil {
				t.Fatal("stage evidence lost", err)
			}
		})
	}
}

// changeArtifact makes the plugin describe its second artifact wrongly.
func (s *script) changeArtifact(change func(*protocol.Artifact)) {
	out := goodArtifacts()
	change(&out.Artifacts[1])
	s.materialize = writeArtifacts + answer(3, out)
}

func TestHostRefusesAChangedManifest(t *testing.T) {
	manifest := func(change func(*Manifest)) func(*testing.T, *transaction.Engine) {
		return func(t *testing.T, e *transaction.Engine) {
			path := filepath.Join(e.Root.Name(), ".dot-plugin.json")
			var m Manifest
			must(t, protocol.Strict(mustRead(t, path), &m))
			change(&m)
			must(t, os.WriteFile(path, protocol.Value(m), 0600))
		}
	}
	chmod := func(name string, mode os.FileMode) func(*testing.T, *transaction.Engine) {
		return func(t *testing.T, e *transaction.Engine) { must(t, e.Root.Chmod(name, mode)) }
	}
	const policy = "DOT_E_PLUGIN_IDENTITY: manifest policy"
	for _, c := range []struct {
		name, want string
		change     func(*testing.T, *transaction.Engine)
	}{
		{"id", policy, manifest(func(m *Manifest) { m.ID = "org.dot.other" })},
		{"protocol", policy, manifest(func(m *Manifest) { m.Protocol = 2 })},
		{"profile", policy, manifest(func(m *Manifest) { m.Profile = "org.dot.general/v1" })},
		{"assurance", policy, manifest(func(m *Manifest) { m.Assurance = protocol.AssuranceProcess })},
		{"digest", "DOT_E_PLUGIN_IDENTITY: digest", manifest(func(m *Manifest) { m.SHA256 = strings.Repeat("0", 64) })},
		{"manifest mode", "DOT_E_PLUGIN_IDENTITY: manifest file", chmod(".dot-plugin.json", 0644)},
		{"binary mode", "DOT_E_PLUGIN_IDENTITY: binary type/mode/size", chmod(".dot-plugin", 0520)},
		{"pending stage", "DOT_E_RECOVERY_REQUIRED: retain/recover/archive prior operation; use discard-abandoned only before durable PREPARED", func(t *testing.T, e *transaction.Engine) {
			must(t, e.Root.Mkdir(".dot-stage", 0700))
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := scripted(t, goodScript())
			c.change(t, e)
			wantError(t, Apply(context.Background(), e, true), c.want)
			wantUntouched(t, e)
		})
	}
}

func TestRegisterRefusesAnUnsafePlugin(t *testing.T) {
	e := demoRoot(t)
	source := filepath.Join(t.TempDir(), "plugin")
	must(t, os.WriteFile(source, []byte("#!/bin/sh\n"), 0700))
	wantError(t, RegisterWithAssurance(e, source, "none"), "DOT_E_POLICY: unsupported assurance")
	wantError(t, Register(e, "plugin"), "DOT_E_POLICY: absolute executable required")
	wantError(t, Register(e, filepath.Dir(source)), "DOT_E_PLUGIN_IDENTITY: binary type/mode/size")
	if err := Register(e, source+"-missing"); !os.IsNotExist(err) {
		t.Fatal("registered a missing executable", err)
	}
	must(t, Register(e, source))
	if got := string(mustRead(t, filepath.Join(e.Root.Name(), ".dot-plugin.json"))); got != `{"id":"org.dot.hello","sha256":"`+transaction.Digest([]byte("#!/bin/sh\n"))+`","protocol":1,"profile":"org.dot.hello/v1","assurance":"audit"}` {
		t.Fatal("manifest changed:", got)
	}
	if err := Register(e, source); !os.IsExist(err) {
		t.Fatal("replaced a registered plugin", err)
	}
}

// TestDeadlineBeforeCommit: a deadline that passes once the transaction is
// prepared stops before the first target changes and keeps the evidence.
func TestDeadlineBeforeCommit(t *testing.T) {
	e := scripted(t, goodScript())
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	e.Fault = func(point string) error {
		if point == "prepared" {
			cancel()
		}
		return nil
	}
	err := Apply(ctx, e, true)
	wantError(t, err, "DOT_E_TIMEOUT: before transaction commit; recover retained prepared evidence: context canceled")
	if !errors.Is(err, context.Canceled) {
		t.Fatal("cause lost", err)
	}
	if state, err := e.Status(); err != nil || state != "PREPARED" {
		t.Fatal(state, err)
	}
}
