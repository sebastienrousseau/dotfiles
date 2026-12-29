//go:build linux && (amd64 || arm64)

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package sandbox

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func wantContent(t *testing.T, path, want string) {
	t.Helper()
	if b, err := os.ReadFile(path); err != nil || string(b) != want {
		t.Fatalf("%s holds %q, want %q (%v)", path, b, want, err)
	}
}

func TestLinuxSandboxWritesOnlyToItsStage(t *testing.T) {
	parent := t.TempDir()
	stage := filepath.Join(parent, "stage")
	outside := filepath.Join(parent, "outside")
	must(t, os.Mkdir(stage, 0700))
	must(t, os.WriteFile(outside, []byte("original\n"), 0600))
	must(t, os.WriteFile(filepath.Join(stage, "outside-path"), []byte(outside+"\n"), 0600))
	probe, runner := buildProbe(t, parent)
	cmd := exec.Command(runner, probe, stage)
	cmd.Env = []string{"LANG=C", "DOT_STAGE_ROOT=" + stage}
	// Stand-ins for the runner and plugin images core passes as fds 3 and 4.
	for range 2 {
		f, err := os.Open(outside)
		must(t, err)
		defer f.Close()
		cmd.ExtraFiles = append(cmd.ExtraFiles, f)
	}
	if b, err := cmd.CombinedOutput(); err != nil || strings.TrimSpace(string(b)) != "contained" {
		t.Fatalf("sandbox: %s %v", b, err)
	}
	wantContent(t, outside, "original\n")
	wantContent(t, filepath.Join(stage, "contained"), "ok\n")
}

func buildProbe(t *testing.T, dir string) (probe, runner string) {
	t.Helper()
	probe = filepath.Join(dir, "probe")
	runner = filepath.Join(dir, "dot-sandbox")
	for output, source := range map[string]string{probe: "./testdata/probe", runner: "../cmd/dot-sandbox"} {
		build := exec.Command("go", "build", "-o", output, source)
		build.Env = append(os.Environ(), "CGO_ENABLED=0")
		if b, err := build.CombinedOutput(); err != nil {
			t.Fatalf("build %s: %s %v", source, b, err)
		}
	}
	return probe, runner
}

func TestValidationFailsClosed(t *testing.T) {
	for _, c := range []struct {
		name, want string
		change     func(t *testing.T, plugin, stage *string)
	}{
		{"relative plugin", "DOT_E_POLICY", func(_ *testing.T, plugin, _ *string) { *plugin = "relative" }},
		{"stage environment mismatch", "DOT_E_POLICY", func(t *testing.T, _, stage *string) {
			t.Setenv("DOT_STAGE_ROOT", filepath.Dir(*stage))
		}},
		{"writable plugin", "DOT_E_PLUGIN_IDENTITY: sandbox executable policy", func(t *testing.T, plugin, _ *string) {
			must(t, os.Chmod(*plugin, 0722))
		}},
		{"plugin link", "DOT_E_PLUGIN_IDENTITY: sandbox executable policy", func(t *testing.T, plugin, _ *string) {
			must(t, os.Symlink(*plugin, *plugin+"-link"))
			*plugin += "-link"
		}},
		{"non-private stage", "DOT_E_PATH_ESCAPE", func(t *testing.T, _, stage *string) { must(t, os.Chmod(*stage, 0755)) }},
		{"non-ELF plugin", "must be an ELF executable", func(*testing.T, *string, *string) {}},
	} {
		t.Run(c.name, func(t *testing.T) {
			parent := t.TempDir()
			plugin, stage := filepath.Join(parent, "plugin"), filepath.Join(parent, "stage")
			must(t, os.WriteFile(plugin, []byte("binary"), 0500))
			must(t, os.Mkdir(stage, 0700))
			t.Setenv("DOT_STAGE_ROOT", stage)
			c.change(t, &plugin, &stage)
			if err := validate(plugin, stage); err == nil || !strings.Contains(err.Error(), c.want) {
				t.Fatalf("got error %v, want %q", err, c.want)
			}
		})
	}
}
