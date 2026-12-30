//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package host

import (
	"context"
	"github.com/sebastienrousseau/dot-core/transaction"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/sebastienrousseau/dot-core/protocol"
)

func TestAnIdentityMustMatchItsRequest(t *testing.T) {
	nonce := strings.Repeat("a", 64)
	for _, assurance := range []string{protocol.AssuranceProcess, protocol.AssuranceAudit} {
		manifest, request, identity := agreedIdentity(nonce, assurance)
		must(t, validateIdentity(manifest, request, identity))
	}
	manifest, request, identity := agreedIdentity(nonce, protocol.AssuranceAudit)
	for kind, change := range map[string]func(*protocol.Identity){
		"protocol":   func(i *protocol.Identity) { i.Protocol = 0 },
		"profile":    func(i *protocol.Identity) { i.Profile = "org.dot.general/v1" },
		"assurance":  func(i *protocol.Identity) { i.Assurance = "none" },
		"capability": func(i *protocol.Identity) { i.Capabilities = i.Capabilities[:2] },
		"capability-order": func(i *protocol.Identity) {
			i.Capabilities[0], i.Capabilities[1] = i.Capabilities[1], i.Capabilities[0]
		},
		"nonce": func(i *protocol.Identity) { i.Nonce = strings.Repeat("b", 64) },
		"id":    func(i *protocol.Identity) { i.ID = "org.dot.other" },
	} {
		t.Run(kind, func(t *testing.T) {
			bad := identity
			bad.Capabilities = append([]string(nil), identity.Capabilities...)
			change(&bad)
			if err := validateIdentity(manifest, request, bad); err == nil {
				t.Fatal("downgrade or mismatch accepted")
			}
		})
	}
}

// agreedIdentity is a manifest, a request and an answer that match.
func agreedIdentity(nonce, assurance string) (Manifest, protocol.Initialize, protocol.Identity) {
	capabilities := append([]string(nil), protocol.HelloCapabilities...)
	return Manifest{ID: "org.dot.hello", Protocol: 1, Profile: protocol.HelloProfile, Assurance: assurance},
		protocol.Initialize{
			Protocol: 1, Profile: protocol.HelloProfile, RequiredAssurance: assurance,
			Capabilities: capabilities, Nonce: nonce,
		},
		protocol.Identity{
			Protocol: 1, Profile: protocol.HelloProfile, Assurance: assurance,
			Capabilities: capabilities, Nonce: nonce, ID: "org.dot.hello",
		}
}

// buildHello builds the hello plugin and returns its path.
func buildHello(t *testing.T) string {
	t.Helper()
	bin := filepath.Join(t.TempDir(), "hello")
	if b, err := exec.Command("go", "build", "-o", bin, "../cmd/dot-hello").CombinedOutput(); err != nil {
		t.Fatalf("build: %s %v", b, err)
	}
	return bin
}

// registerShell registers a plugin that is the given sh program.
func registerShell(t *testing.T, e *transaction.Engine, program string) {
	t.Helper()
	source := filepath.Join(t.TempDir(), "fixture")
	must(t, os.WriteFile(source, []byte("#!/bin/sh\n"+program), 0700))
	must(t, Register(e, source))
}

func TestAPluginRunsFromRegisterToRollback(t *testing.T) {
	bin := buildHello(t)
	t.Run("success", func(t *testing.T) {
		e := demoRoot(t)
		must(t, Register(e, bin))
		applyTwice(t, e)
	})
	t.Run("environment", func(t *testing.T) {
		t.Setenv("DOT_TEST_SECRET_CANARY", "must-not-inherit")
		e := demoRoot(t)
		registerShell(t, e, "[ -z \"${DOT_TEST_SECRET_CANARY:-}\" ] || exit 24\nexec '"+bin+"'\n")
		applyTwice(t, e)
	})
}

// applyTwice applies, rolls back, archives and applies again.
func applyTwice(t *testing.T, e *transaction.Engine) {
	t.Helper()
	must(t, Apply(context.Background(), e, true))
	state, err := e.Status()
	if err != nil || state != "COMMITTED" {
		t.Fatal(state, err)
	}
	must(t, e.Recover(true))
	id, err := e.PlanID()
	must(t, err)
	must(t, e.Archive(id))
	if err = Apply(context.Background(), e, true); err != nil {
		t.Fatal("second application failed", err)
	}
}

func TestUnsafePluginIsRefused(t *testing.T) {
	bin := buildHello(t)
	hello := func(t *testing.T, e *transaction.Engine) { must(t, Register(e, bin)) }
	shell := func(program string) func(*testing.T, *transaction.Engine) {
		return func(t *testing.T, e *transaction.Engine) { registerShell(t, e, program) }
	}
	for _, c := range []struct {
		name     string
		consent  bool
		register func(*testing.T, *transaction.Engine)
	}{
		{"no-consent", false, hello},
		{"changed-executable", true, func(t *testing.T, e *transaction.Engine) {
			hello(t, e)
			path := filepath.Join(e.Root.Name(), ".dot-plugin")
			must(t, os.Chmod(path, 0700))
			must(t, os.WriteFile(path, []byte("changed"), 0700))
		}},
		{"manifest-downgrade", true, func(t *testing.T, e *transaction.Engine) {
			hello(t, e)
			root := e.Root.Name()
			manifest := Manifest{
				ID: "org.dot.hello", SHA256: transaction.Digest(mustRead(t, filepath.Join(root, ".dot-plugin"))),
				Protocol: 1, Profile: protocol.HelloProfile, Assurance: "none",
			}
			must(t, os.WriteFile(filepath.Join(root, ".dot-plugin.json"), protocol.Value(manifest), 0600))
		}},
		{"stdout-noise", true, shell("echo debug\n")},
		{"nonzero", true, shell("exit 23\n")},
		{"timeout", true, shell("exec /bin/sleep 20\n")},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := demoRoot(t)
			c.register(t, e)
			if err := Apply(context.Background(), e, c.consent); err == nil {
				t.Fatal("unsafe plugin accepted")
			}
			if _, err := os.Stat(filepath.Join(e.Root.Name(), "hello.txt")); !os.IsNotExist(err) {
				t.Fatal("production mutated")
			}
		})
	}
}

func mustRead(t *testing.T, path string) []byte {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func TestAssuranceMismatchFailsBeforeLaunch(t *testing.T) {
	bin := filepath.Join(t.TempDir(), "hello")
	if b, err := exec.Command("go", "build", "-o", bin, "../cmd/dot-hello").CombinedOutput(); err != nil {
		t.Fatalf("build: %s %v", b, err)
	}
	root := filepath.Join(t.TempDir(), "demo")
	if err := transaction.Init(root); err != nil {
		t.Fatal(err)
	}
	e, err := transaction.Open(root)
	if err != nil {
		t.Fatal(err)
	}
	defer e.Close()
	if err = RegisterWithAssurance(e, bin, protocol.AssuranceProcess); err != nil {
		t.Fatal(err)
	}
	if err = Apply(context.Background(), e, true); err == nil || !strings.Contains(err.Error(), "DOT_E_PLUGIN_IDENTITY") {
		t.Fatal("audit invocation accepted process manifest", err)
	}
	if _, err = os.Stat(filepath.Join(root, "hello.txt")); !os.IsNotExist(err) {
		t.Fatal("assurance mismatch mutated production", err)
	}
}

// A plugin that overruns the stderr budget must be rejected for that reason
// promptly, not stall on a full pipe until the 5s deadline.
func TestStderrOverflowFailsFast(t *testing.T) {
	bin := filepath.Join(t.TempDir(), "hello")
	if b, err := exec.Command("go", "build", "-o", bin, "../cmd/dot-hello").CombinedOutput(); err != nil {
		t.Fatalf("build: %s %v", b, err)
	}
	root := filepath.Join(t.TempDir(), "demo")
	if err := transaction.Init(root); err != nil {
		t.Fatal(err)
	}
	e, err := transaction.Open(root)
	if err != nil {
		t.Fatal(err)
	}
	defer e.Close()
	noisy := filepath.Join(t.TempDir(), "noisy")
	body := "#!/bin/sh\nhead -c 262144 /dev/zero >&2\nexec '" + bin + "'\n"
	if err = os.WriteFile(noisy, []byte(body), 0700); err != nil {
		t.Fatal(err)
	}
	if err = Register(e, noisy); err != nil {
		t.Fatal(err)
	}
	start := time.Now()
	err = Apply(context.Background(), e, true)
	elapsed := time.Since(start)
	if err == nil || !strings.Contains(err.Error(), "stderr budget") {
		t.Fatalf("want stderr budget error, got %v", err)
	}
	if elapsed > 3*time.Second {
		t.Fatalf("stderr overflow took %v; the plugin stalled on a full pipe", elapsed)
	}
	if _, err = os.Stat(filepath.Join(root, "hello.txt")); !os.IsNotExist(err) {
		t.Fatal("noisy plugin mutated production", err)
	}
}

func TestChildGroupCleanup(t *testing.T) {
	bin := buildHello(t)
	for _, c := range []struct {
		name, leader string
		deadline     time.Duration
		applied      bool
	}{
		{"noise", "echo invalid\nwait\n", time.Minute, false},
		{"timeout", "wait\n", 150 * time.Millisecond, false},
		{"success", "exec '" + bin + "'\n", time.Minute, true},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := demoRoot(t)
			// The child writes only after the test releases it following Apply.
			// This avoids mistaking a slow race-enabled Apply for failed cleanup.
			// If the child survives, the marker proves it outlived Apply.
			registerShell(t, e, "(while [ ! -e release ]; do /bin/sleep 0.02; done; printf survived > survivor.txt) >/dev/null 2>&1 &\n"+c.leader)
			ctx, cancel := context.WithTimeout(context.Background(), c.deadline)
			defer cancel()
			if err := Apply(ctx, e, true); (err == nil) != c.applied {
				t.Fatalf("unexpected result: %v", err)
			}
			stage := filepath.Join(e.Root.Name(), ".dot-stage")
			must(t, os.WriteFile(filepath.Join(stage, "release"), []byte("release"), 0600))
			time.Sleep(300 * time.Millisecond)
			if _, err := os.Stat(filepath.Join(stage, "survivor.txt")); !os.IsNotExist(err) {
				t.Fatal("plugin descendant survived cleanup", err)
			}
		})
	}
}
