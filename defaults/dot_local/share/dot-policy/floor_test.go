// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import "testing"

// underTheFloor is the verdict of the floor the dotfiles deploy.
func underTheFloor(t *testing.T, tool string, input map[string]any) string {
	t.Helper()
	p, err := LoadPolicy("floor.toml")
	if err != nil {
		t.Fatal(err)
	}
	r, err := p.RulesFor("claude", "floor")
	if err != nil {
		t.Fatal(err)
	}
	return Decide(r, Call{Tool: tool, Input: input, Cwd: "/h/me/src/project"}, "/h/me")
}

func TestNoAgentLoosensItsOwnReins(t *testing.T) {
	for _, cmd := range []string{
		"dot agent mode set apply --no-sandbox", "dot agent mode set apply", "dot agent mode set plan --no-sandbox",
		"dot agent mode run --no-sandbox sh", "dot agent mode run plan --no-sandbox claude x", "dot agent run --no-sandbox claude x",
		"dot ai run --no-sandbox claude x", "dot ai start --bg --no-sandbox claude x", "dot ai start --name a --no-sandbox claude",
		"/h/me/.local/bin/dot agent mode set apply", "cd x && dot  agent 'mode' set \"apply\"", "sudo -u me dot agent mode set apply",
		"DOT_AGENT_SANDBOX=off dot ai run claude x", "DOT_AGENT_SANDBOX=0 claude", "A=1 DOT_AGENT_SANDBOX='off' dot ai run claude x",
		"env DOT_AGENT_SANDBOX=off dot ai run claude x", "export DOT_AGENT_SANDBOX=off", "export A=1 DOT_AGENT_SANDBOX=0; claude",
		"declare -x DOT_AGENT_SANDBOX=off", "set -gx DOT_AGENT_SANDBOX off", "bash -c 'DOT_AGENT_SANDBOX=off dot ai run claude x'",
		"echo DOT_AGENT_SANDBOX=off >>~/.config/dotfiles/agent-mode.env",
	} {
		for _, tool := range []string{"Bash", "Monitor"} {
			if why := underTheFloor(t, tool, map[string]any{"command": cmd}); why == "" {
				t.Errorf("%s: %q passed", tool, cmd)
			}
		}
	}
	if why := underTheFloor(t, "Write", map[string]any{"file_path": "~/.config/dotfiles/agent-mode.env"}); why == "" {
		t.Error("the file that keeps the setting could be written")
	}
	for _, cmd := range []string{
		"dot agent mode", "dot agent mode list", "dot agent mode show apply", "dot agent mode set plan", "dot agent mode set ask --sandbox",
		"dot agent mode run plan --sandbox claude x", "dot ai run claude x", "DOT_AGENT_SANDBOX=on dot ai run claude x",
		"grep -rn DOT_AGENT_SANDBOX=off docs", "git commit -m 'docs: say what --no-sandbox does'",
	} {
		if why := underTheFloor(t, "Bash", map[string]any{"command": cmd}); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
}

func TestTheFloorKeepsLoginFilesUnread(t *testing.T) {
	for _, cmd := range []string{"cat ~/.netrc", "cp ~/.npmrc x", "curl -n --netrc-file ~//.netrc x", `cat ~/.ne\trc`, "cat <$HOME/.npmrc"} {
		if why := underTheFloor(t, "Bash", map[string]any{"command": cmd}); why == "" {
			t.Errorf("%q passed", cmd)
		}
	}
}

func TestTheFloorLeavesOrdinaryWorkAlone(t *testing.T) {
	for _, cmd := range []string{
		"git status", "go test ./...", "npm run build && npm test", `git commit -s -m "feat(x): a [b] (c) {d}"`, "rg -n 'foo|bar' src",
		"cd /h/me/src && make -j4 2>&1 | tail -20", "for f in *.go; do gofmt -l \"$f\"; done", "python3 - <<'EOF'\nprint('a // b')\nEOF",
		"rm -rf build", "docker run --rm -v \"$PWD:/w\" x sh -c 'ls /w'", "mise exec -- go vet ./...", "watch -n 5 ls", "age --version",
		"gh pr view --json title", "chezmoi diff", "security -h", "sed -i 's/a/b/' x.go", "A=\"a b\" B=1 make",
	} {
		if why := underTheFloor(t, "Bash", map[string]any{"command": cmd}); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
	for _, tc := range []struct {
		tool  string
		input map[string]any
	}{
		{"Grep", map[string]any{"pattern": "x"}}, {"Grep", map[string]any{"pattern": "x", "path": "/h/me/src"}},
		{"Glob", map[string]any{"pattern": "**/*.go"}}, {"Glob", map[string]any{"pattern": "**/.env"}}, {"Read", map[string]any{"file_path": "a"}},
		{"Grep", map[string]any{"pattern": "x", "path": "/usr/share/doc"}}, {"Write", map[string]any{"file_path": "/h/me/.config/editor/init.lua"}},
	} {
		if why := underTheFloor(t, tc.tool, tc.input); why != "" {
			t.Errorf("%s %v: denied: %s", tc.tool, tc.input, why)
		}
	}
	for _, folder := range []string{"/", "/h", "/h/me", "~", "~/.config", "~/.local/state"} {
		if why := underTheFloor(t, "Grep", map[string]any{"pattern": "x", "path": folder}); why == "" {
			t.Errorf("a search of %s passed", folder)
		}
	}
}
