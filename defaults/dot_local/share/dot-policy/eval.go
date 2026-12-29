// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"fmt"
	"path/filepath"
	"regexp"
	"strings"
)

// toolClasses maps each agent's tool names to the classes a policy names.
var toolClasses = map[string]string{
	"Bash": "shell", "run_shell_command": "shell", "exec_command": "shell", "shell": "shell",
	"shell_command": "shell", "local_shell": "shell", "PowerShell": "shell", "Monitor": "shell",
	"Read": "read", "read_file": "read", "read_many_files": "read", "NotebookRead": "read",
	"LS": "read", "list_directory": "read",
	"Write": "write", "write_file": "write", "Edit": "write", "MultiEdit": "write",
	"NotebookEdit": "write", "replace": "write", "apply_patch": "write",
	"Grep": "search", "Glob": "search", "glob": "search", "grep": "search",
	"search_file_content": "search",
	"WebFetch":            "fetch", "web_fetch": "fetch", "WebSearch": "fetch", "google_web_search": "fetch",
}

// ToolClass is the class of a tool name; "mcp" for MCP tools, and the name
// itself for any other.
func ToolClass(tool string) string {
	if c, ok := toolClasses[tool]; ok {
		return c
	}
	if strings.HasPrefix(tool, "mcp__") || strings.HasPrefix(tool, "mcp_") {
		return "mcp"
	}
	return tool
}

// Env is what patterns may refer to: ~ is Home, {cwd} the session's
// directory.
type Env struct{ Home, Cwd string }

func (e Env) expand(p string) string {
	return strings.ReplaceAll(e.tilde(p), "{cwd}", e.Cwd)
}

// tilde is p with a leading ~ filled in.
func (e Env) tilde(p string) string {
	if p == "~" || strings.HasPrefix(p, "~/") {
		return e.Home + p[1:]
	}
	return p
}

// Decide returns why the call is denied, or "" when the rules allow it.
func Decide(r Rules, c Call, home string) string {
	if home != "" {
		home = filepath.Clean(home)
	}
	env := Env{Home: home, Cwd: filepath.Clean(c.Cwd)}
	class := ToolClass(c.Tool)
	if why := decideTool(r, c.Tool, class); why != "" {
		return why
	}
	if key := misfit(c.Input); key != "" {
		return fmt.Sprintf("%s is not text, so the call cannot be checked", key)
	}
	if why := decidePaths(r, c, env); why != "" {
		return why
	}
	for _, cmd := range callCommands(c) {
		if why := decideShell(r, cmd, env); why != "" {
			return why
		}
	}
	for _, h := range callHosts(c) {
		if why := decideHost(r, h); why != "" {
			return why
		}
	}
	return ""
}

func decidePaths(r Rules, c Call, env Env) string {
	for _, p := range callPaths(c) {
		if why := decidePath(r, env.names(p), env); why != "" {
			return why
		}
	}
	for _, s := range callSearches(c) {
		if why := decideSearch(r, s, env); why != "" {
			return why
		}
	}
	return ""
}

func decideTool(r Rules, tool, class string) string {
	names := []string{class, tool}
	for _, n := range names {
		if matchAny(r.ToolsDeny, n, true) {
			return fmt.Sprintf("tool %s is denied", tool)
		}
	}
	for _, n := range names {
		if matchAny(r.Tools, n, true) {
			return ""
		}
	}
	return fmt.Sprintf("tool %s (%s) is not allowed", tool, class)
}

// decideShell applies the policy's lists, then the system guard (system.go).
func decideShell(r Rules, cmd string, env Env) string {
	if tangled(cmd) {
		return "a command that may start in so many places cannot be checked"
	}
	if why := decideCommand(r, cmd); why != "" {
		return why
	}
	return decideSystem(cmd, env)
}

func decideCommand(r Rules, cmd string) string {
	segs := commandSegments(cmd)
	if s, ok := anyMatch(denyGlobs(r.CommandsDeny), commandTexts(cmd, segs)...); ok {
		return fmt.Sprintf("command %q is denied", s)
	}
	if len(r.CommandsAllow) == 0 {
		return ""
	}
	allow := globs(r.CommandsAllow, false)
	for _, s := range segs {
		if _, ok := anyMatch(allow, s); !ok {
			return fmt.Sprintf("command %q is not allowed", s)
		}
	}
	return ""
}

func decideHost(r Rules, h string) string {
	if matchAny(r.HostsDeny, h, true) {
		return fmt.Sprintf("host %s is denied", h)
	}
	if len(r.HostsAllow) > 0 && !matchAny(r.HostsAllow, h, true) {
		return fmt.Sprintf("host %s is not allowed", h)
	}
	return ""
}

var segmentSplit = regexp.MustCompile(`&&|\|\||[;|&\n]|[$<>]\(|` + "`")

var assignRe = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*=(?:(?:"[^"]*"|'[^']*'|[^\s"'])*|\S*)\s+`)

// commandSegments is the parts of a shell command, without the settings
// before them.
func commandSegments(cmd string) []string {
	var out []string
	for _, s := range splitCommand(cmd) {
		if s = dropSettings(s); s != "" {
			out = append(out, s)
		}
	}
	return out
}

// splitCommand splits a shell command at ; && || | & newlines, $( <( >( and
// backticks. It is a guardrail, not a shell parser: quoting is not
// understood, so a separator inside quotes splits too (which only makes it
// stricter).
func splitCommand(cmd string) []string {
	parts := segmentSplit.Split(cmd, -1)
	for i, s := range parts {
		parts[i] = strings.TrimSpace(strings.TrimRight(strings.TrimSpace(s), ")"))
	}
	return parts
}

// dropSettings is a part without the NAME=value words before its command.
func dropSettings(s string) string {
	for assignRe.MatchString(s) {
		s = assignRe.ReplaceAllString(s, "")
	}
	return s
}
