// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"net/url"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// Call is one tool call, as Claude Code, Codex and Gemini CLI send it to a
// PreToolUse (BeforeTool) hook, or a prompt event (UserPromptSubmit,
// BeforeAgent: Event and Session; the prompt itself is never read).
type Call struct {
	Tool    string         `json:"tool_name"`
	Input   map[string]any `json:"tool_input"`
	Cwd     string         `json:"cwd"`
	Event   string         `json:"hook_event_name"`
	Session string         `json:"session_id"`
}

// commandKeys are the tool_input keys that hold a shell command, whatever
// the tool is called: a new or renamed tool must not run one unseen.
var commandKeys = []string{"command", "cmd"}

// callCommands is every shell command the call carries. The command of
// apply_patch is a patch: its files are paths (callPaths).
func callCommands(c Call) []string {
	var out []string
	for _, k := range commandKeys {
		if v := str(c.Input, k); v != "" && !(k == "command" && c.Tool == "apply_patch") {
			out = append(out, v)
		}
	}
	return out
}

// misfit is the first known key whose value is not what every agent sends
// there (text; for paths, a list of texts), or "". Such a value names
// something no list was asked about. null is as good as no key.
func misfit(input map[string]any) string {
	for _, k := range slices.Concat(commandKeys, pathKeys, []string{"url"}) {
		if _, text := input[k].(string); !text && input[k] != nil {
			return k
		}
	}
	if list, ok := input["paths"].([]any); input["paths"] != nil && (!ok || len(texts(list)) < len(list)) {
		return "paths"
	}
	return ""
}

func str(m map[string]any, k string) string {
	s, _ := m[k].(string)
	return s
}

// texts is the texts in a list.
func texts(list []any) []string {
	var out []string
	for _, v := range list {
		if s, ok := v.(string); ok {
			out = append(out, s)
		}
	}
	return out
}

// pathKeys are the tool_input keys that name a file or directory.
var pathKeys = []string{"file_path", "path", "notebook_path", "absolute_path", "dir_path"}

var patchFileRe = regexp.MustCompile(`(?m)^\*\*\* (?:Add File|Update File|Delete File|Move to): (.+)$`)

// callPaths is every path the call touches, absolute and cleaned.
func callPaths(c Call, cwd string) []string {
	var raw []string
	for _, k := range pathKeys {
		if v := str(c.Input, k); v != "" {
			raw = append(raw, v)
		}
	}
	if list, ok := c.Input["paths"].([]any); ok {
		raw = append(raw, texts(list)...)
	}
	if c.Tool == "apply_patch" {
		for _, m := range patchFileRe.FindAllStringSubmatch(str(c.Input, "command"), -1) {
			raw = append(raw, strings.TrimSpace(m[1]))
		}
	}
	out := make([]string, 0, len(raw))
	for _, p := range raw {
		if !filepath.IsAbs(p) {
			p = filepath.Join(cwd, p)
		}
		out = append(out, filepath.Clean(p))
	}
	return out
}

var urlRe = regexp.MustCompile(`https?://[^\s'"<>)]+`)

// callHosts is every host the call reaches: a fetch's url, and each URL
// written into a command.
func callHosts(c Call) []string {
	var urls []string
	if u := str(c.Input, "url"); u != "" && ToolClass(c.Tool) == "fetch" {
		urls = append(urls, u)
	}
	for _, cmd := range callCommands(c) {
		urls = append(urls, urlRe.FindAllString(cmd, -1)...)
	}
	var hosts []string
	for _, raw := range urls {
		u, err := url.Parse(raw)
		if err != nil || u.Hostname() == "" {
			hosts = append(hosts, raw)
			continue
		}
		hosts = append(hosts, strings.ToLower(u.Hostname()))
	}
	return hosts
}
