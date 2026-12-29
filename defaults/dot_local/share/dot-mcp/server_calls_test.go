// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
)

// TestToolsListMatchesTheRegistry pins that every registered tool is listed
// with a schema a client can actually use.
func TestToolsListMatchesTheRegistry(t *testing.T) {
	msgs := runSession(t, []string{initFrame, `{"jsonrpc":"2.0","id":2,"method":"tools/list"}`}, nil)
	list, ok := result(t, msgs, 1)["tools"].([]any)
	if !ok {
		t.Fatalf("tools/list returned no array")
	}
	if len(list) != len(defaultTools()) {
		t.Fatalf("listed %d tools, registry has %d", len(list), len(defaultTools()))
	}
	for i, tl := range defaultTools() {
		checkListedTool(t, tl.Name, list[i])
	}
}

// checkListedTool: the entry is the named tool, with a closed object schema,
// and says it is read-only.
func checkListedTool(t *testing.T, name string, entry any) {
	t.Helper()
	var e struct {
		Name        string
		InputSchema struct {
			Type                 string
			Properties           map[string]any
			AdditionalProperties *bool
		}
		Annotations struct{ ReadOnlyHint bool }
	}
	b, err := json.Marshal(entry)
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(b, &e); err != nil {
		t.Fatalf("tool %s: %v in %s", name, err, b)
	}
	if e.Name != name || !e.Annotations.ReadOnlyHint {
		t.Errorf("tool %s: name or annotations wrong in %s", name, b)
	}
	schema := e.InputSchema
	if schema.Type != "object" || schema.Properties == nil {
		t.Errorf("tool %s: schema is not an object with properties: %s", name, b)
	}
	if schema.AdditionalProperties == nil || *schema.AdditionalProperties {
		t.Errorf("tool %s: schema is not closed: %s", name, b)
	}
}

// logParameters returns the params of the log notifications among msgs.
func logParameters(msgs []map[string]any) []any {
	var out []any
	for _, m := range msgs {
		if m["method"] == "notifications/message" {
			out = append(out, m["params"])
		}
	}
	return out
}

// TestToolsCallRunsTheTool covers the happy path end to end in-process: the
// argv handed to the CLI, the structured content returned, and the log
// notification emitted alongside it.
func TestToolsCallRunsTheTool(t *testing.T) {
	var calls []recordedCall
	msgs := runSession(t, []string{
		initFrame,
		`{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"mcp-doctor","arguments":{"strict":true}}}`,
	}, func(s *Server) {
		s.run = fakeRunner(commandResult{Stdout: `{"status":"warning"}`, ExitCode: 1}, nil, &calls)
		s.env = fakeEnv(map[string]string{"DOT_MCP_DOT_BIN": "/opt/dot", "__wd": "/", "__home": "/h"})
	})
	if len(calls) != 1 {
		t.Fatalf("ran %d commands, want 1", len(calls))
	}
	if calls[0].name != "/opt/dot" {
		t.Fatalf("ran %q, want the exported dot binary", calls[0].name)
	}
	if want := []string{"mcp", "check", "--json", "--strict"}; !slices.Equal(calls[0].args, want) {
		t.Fatalf("argv = %v, want %v", calls[0].args, want)
	}
	// A policy warning is a report, not a tool failure.
	checkJSON(t, "result", result(t, msgs, 1),
		`{"content":[{"text":"{\"status\":\"warning\"}","type":"text"}],"isError":false,`+
			`"structuredContent":{"exitCode":1,"status":"warning"}}`)
	checkJSON(t, "log notifications", logParameters(msgs),
		`[{"data":{"argv":["mcp","check","--json","--strict"],"event":"tool.call","tool":"mcp-doctor"},`+
			`"level":"info","logger":"dotfiles-mcp"}]`)
}

// TestToolsCallRejections covers every way a call can be refused before the
// command runs.
func TestToolsCallRejections(t *testing.T) {
	tests := []struct {
		name     string
		params   string
		wantCode int
		wantMsg  string
	}{
		{name: "unknown tool", params: `{"name":"rm-rf","arguments":{}}`, wantCode: codeInvalidParams, wantMsg: "unknown tool"},
		{name: "unknown argument", params: `{"name":"fleet-status","arguments":{"host":"other"}}`, wantCode: codeInvalidParams, wantMsg: "invalid params"},
		{name: "wrong argument type", params: `{"name":"mcp-doctor","arguments":{"strict":"yes"}}`, wantCode: codeInvalidParams, wantMsg: "invalid params"},
		{name: "value outside the enum", params: `{"name":"agent-mode","arguments":{"action":"set"}}`, wantCode: codeInvalidParams, wantMsg: "invalid params"},
		{name: "profile failing the pattern", params: `{"name":"agent-mode","arguments":{"action":"show","profile":"../../etc"}}`, wantCode: codeInvalidParams, wantMsg: "invalid params"},
		{name: "show without a profile", params: `{"name":"agent-mode","arguments":{"action":"show"}}`, wantCode: codeInvalidParams, wantMsg: "invalid params"},
		{name: "malformed params", params: `"nope"`, wantCode: codeInvalidParams, wantMsg: "invalid params"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var calls []recordedCall
			msgs := runSession(t, []string{
				initFrame,
				fmt.Sprintf(`{"jsonrpc":"2.0","id":2,"method":"tools/call","params":%s}`, tc.params),
			}, func(s *Server) { s.run = fakeRunner(commandResult{}, nil, &calls) })
			e := rpcErrorOf(t, msgs, 1)
			if e["code"] != float64(tc.wantCode) {
				t.Fatalf("code = %v, want %d (%v)", e["code"], tc.wantCode, e)
			}
			if !strings.Contains(fmt.Sprint(e["message"]), tc.wantMsg) {
				t.Fatalf("message = %v, want it to contain %q", e["message"], tc.wantMsg)
			}
			if len(calls) != 0 {
				t.Fatalf("a rejected call still ran %v", calls)
			}
		})
	}
}

// TestToolsCallReportsExecutionFailure covers the runner returning a transport
// error — a missing `dot` binary, most often.
func TestToolsCallReportsExecutionFailure(t *testing.T) {
	msgs := runSession(t, []string{
		initFrame,
		`{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"fleet-status"}}`,
	}, func(s *Server) {
		s.run = fakeRunner(commandResult{}, errors.New("executable file not found"), nil)
	})
	e := rpcErrorOf(t, msgs, 1)
	if e["code"] != float64(codeInternalError) {
		t.Fatalf("code = %v, want %d", e["code"], codeInternalError)
	}
	if !strings.Contains(fmt.Sprint(e["data"]), "fleet-status") {
		t.Fatalf("data = %v", e["data"])
	}
}

// TestToolsCallWithoutArguments covers a call whose params omit `arguments`
// entirely, which clients do for zero-argument tools.
func TestToolsCallWithoutArguments(t *testing.T) {
	var calls []recordedCall
	msgs := runSession(t, []string{
		initFrame,
		`{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"workstation-attestation"}}`,
	}, func(s *Server) {
		s.run = fakeRunner(commandResult{Stdout: `{"version":"0.0.0"}`}, nil, &calls)
	})
	if len(calls) != 1 || strings.Join(calls[0].args, " ") != "attest show --json" {
		t.Fatalf("calls = %v", calls)
	}
	if result(t, msgs, 1)["isError"] != false {
		t.Fatal("a successful call was flagged as an error")
	}
}

// TestChildEnvIsPlainAndRooted pins what a shelled-out command inherits.
func TestChildEnvIsPlainAndRooted(t *testing.T) {
	srv, _, _ := newTestServer(nil)
	srv.env = fakeEnv(map[string]string{"DOT_MCP_REPO_ROOT": "/repo", "__wd": "/", "__home": "/h"},
		"/repo/"+rootMarker)
	env := strings.Join(srv.childEnv(), "\n")
	for _, want := range []string{"NO_COLOR=1", "DOT_UI_PLAIN=1", "DOT_MCP_REPO_ROOT=/repo"} {
		if !strings.Contains(env, want) {
			t.Errorf("child environment missing %q", want)
		}
	}
	// Without a resolvable root the variable is simply not exported.
	srv.env = fakeEnv(map[string]string{"__wd": "/", "__home": "/h"})
	if strings.Contains(strings.Join(srv.childEnv(), "\n"), "DOT_MCP_REPO_ROOT=") {
		t.Error("exported an empty repo root")
	}
}

// TestEveryResourceIsListedWithoutItsPath: every resource is described, and none leaks how it is
// found.
func TestEveryResourceIsListedWithoutItsPath(t *testing.T) {
	msgs := runSession(t, []string{initFrame, `{"jsonrpc":"2.0","id":2,"method":"resources/list"}`}, nil)
	list, ok := result(t, msgs, 1)["resources"].([]any)
	if !ok || len(list) != len(defaultResources()) {
		t.Fatalf("resources/list = %v", result(t, msgs, 1))
	}
	for _, entry := range list {
		e := entry.(map[string]any)
		for _, field := range []string{"uri", "name", "title", "description", "mimeType"} {
			if s, _ := e[field].(string); s == "" {
				t.Errorf("resource %v has no %s", e["uri"], field)
			}
		}
		if _, leaked := e["resolve"]; leaked {
			t.Errorf("resource %v leaked its resolver onto the wire", e["uri"])
		}
	}
}

// TestAResourceIsReadOverTheWire reads one document from a fake file system. The empty
// list of templates is pinned by TestMethodAnswersOnTheWire.
func TestAResourceIsReadOverTheWire(t *testing.T) {
	msgs := runSession(t, []string{
		initFrame,
		`{"jsonrpc":"2.0","id":3,"method":"resources/read","params":{"uri":"dotfiles://mcp/policy"}}`,
	}, func(s *Server) {
		s.env = fakeEnv(map[string]string{"MCP_POLICY_CONFIG": "/etc/policy.json", "__wd": "/", "__home": "/h"})
		s.readFile = func(p string) ([]byte, error) {
			if p != "/etc/policy.json" {
				return nil, fmt.Errorf("unexpected read of %s", p)
			}
			return []byte(`{"defaultProfile":"strict-local"}`), nil
		}
	})
	contents, ok := result(t, msgs, 1)["contents"].([]any)
	if !ok || len(contents) != 1 {
		t.Fatalf("resources/read = %v", result(t, msgs, 1))
	}
	c := contents[0].(map[string]any)
	if c["uri"] != "dotfiles://mcp/policy" || c["mimeType"] != "application/json" {
		t.Fatalf("contents = %v", c)
	}
	if c["text"] != `{"defaultProfile":"strict-local"}` {
		t.Fatalf("text = %v", c["text"])
	}
}

// TestResourcesReadFailures covers the URI that is not served, the document
// that is missing, the tree that cannot be resolved, and the oversize file.
func TestResourcesReadFailures(t *testing.T) {
	tests := []struct {
		name    string
		uri     string
		tweak   func(*Server)
		wantMsg string
	}{
		{name: "unknown uri", uri: "dotfiles://nope", wantMsg: "resource not found"},
		{
			name:    "missing file",
			uri:     "dotfiles://mcp/policy",
			wantMsg: "resource unavailable",
		},
		{
			name: "unresolvable checkout",
			uri:  "dotfiles://mcp/server-card",
			tweak: func(s *Server) {
				s.env = fakeEnv(map[string]string{"__wd": "/", "__home": "/h"})
			},
			wantMsg: "resource unavailable",
		},
		{
			name: "oversize document",
			uri:  "dotfiles://mcp/policy",
			tweak: func(s *Server) {
				s.env = fakeEnv(map[string]string{"MCP_POLICY_CONFIG": "/big.json", "__wd": "/", "__home": "/h"})
				s.readFile = func(string) ([]byte, error) {
					return make([]byte, maxResourceBytes+1), nil
				}
			},
			wantMsg: "resource too large",
		},
		{name: "malformed params", uri: "", tweak: nil, wantMsg: "resource not found"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			frame := fmt.Sprintf(`{"jsonrpc":"2.0","id":2,"method":"resources/read","params":{"uri":%q}}`, tc.uri)
			msgs := runSession(t, []string{initFrame, frame}, tc.tweak)
			e := rpcErrorOf(t, msgs, 1)
			if e["code"] != float64(codeResourceNotOK) {
				t.Fatalf("code = %v, want %d", e["code"], codeResourceNotOK)
			}
			if !strings.Contains(fmt.Sprint(e["message"]), tc.wantMsg) {
				t.Fatalf("message = %v, want %q", e["message"], tc.wantMsg)
			}
		})
	}
}

// TestResourcesReadMalformedParams covers the params decode failure, which is
// an invalid-params error rather than a missing resource.
func TestResourcesReadMalformedParams(t *testing.T) {
	msgs := runSession(t, []string{initFrame, `{"jsonrpc":"2.0","id":2,"method":"resources/read","params":[]}`}, nil)
	if got := rpcErrorOf(t, msgs, 1)["code"]; got != float64(codeInvalidParams) {
		t.Fatalf("code = %v, want %d", got, codeInvalidParams)
	}
}
