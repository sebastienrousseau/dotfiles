// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"fmt"
	"strings"
	"testing"
)

// wireAnswer sends the frames in one session and returns the server's last
// line, byte for byte.
func wireAnswer(t *testing.T, frames ...string) string {
	t.Helper()
	srv, out, _ := newTestServer(frames)
	if err := srv.Serve(); err != nil {
		t.Fatalf("Serve: %v", err)
	}
	lines := strings.Split(strings.TrimRight(out.String(), "\n"), "\n")
	return lines[len(lines)-1]
}

// TestMethodsWaitForTheHandshake: only initialize and ping are answered
// before the handshake. Everything else, known or not, is refused by name.
func TestMethodsWaitForTheHandshake(t *testing.T) {
	for _, method := range []string{
		"tools/list", "tools/call", "resources/list", "resources/templates/list",
		"resources/read", "logging/setLevel", "prompts/list", "Ping",
	} {
		got := wireAnswer(t, fmt.Sprintf(`{"jsonrpc":"2.0","id":2,"method":%q}`, method))
		want := fmt.Sprintf(`{"jsonrpc":"2.0","id":2,"error":{"code":-32600,"message":"server not initialized",`+
			`"data":"%s was called before the initialize handshake completed"}}`, method)
		if got != want {
			t.Errorf("%s:\n got %s\nwant %s", method, got, want)
		}
	}
}

// TestMethodAnswersOnTheWire pins the whole answer of each method that has a
// fixed one, so a change to the dispatch shows up as a changed byte.
func TestMethodAnswersOnTheWire(t *testing.T) {
	for _, tc := range []struct{ call, want string }{
		{`"method":"ping"`, `"result":{}`},
		{`"method":"ping","params":"ignored"`, `"result":{}`},
		{`"method":"resources/templates/list","params":[1]`, `"result":{"resourceTemplates":[]}`},
		{`"method":"logging/setLevel","params":{"level":"error"}`, `"result":{}`},
		{`"method":"logging/setLevel"`, `"error":{"code":-32602,"message":"invalid params","data":"unknown log level \"\""}`},
		{`"method":"tools/call"`, `"error":{"code":-32602,"message":"unknown tool","data":""}`},
		{`"method":"tools/call","params":{"name":"rm"}`, `"error":{"code":-32602,"message":"unknown tool","data":"rm"}`},
		{`"method":"tools/call","params":{"name":"fleet-status"}`,
			`"result":{"content":[{"type":"text","text":"{\"status\":\"healthy\"}"}],` +
				`"structuredContent":{"exitCode":0,"status":"healthy"},"isError":false}`},
		{`"method":"resources/read","params":{"uri":"dotfiles://nope"}`,
			`"error":{"code":-32002,"message":"resource not found","data":"dotfiles://nope"}`},
		{`"method":"prompts/list"`, `"error":{"code":-32601,"message":"method not found","data":"prompts/list"}`},
		{`"method":"tools/List"`, `"error":{"code":-32601,"message":"method not found","data":"tools/List"}`},
	} {
		got := wireAnswer(t, initFrame, `{"jsonrpc":"2.0","id":2,`+tc.call+`}`)
		if want := `{"jsonrpc":"2.0","id":2,` + tc.want + `}`; got != want {
			t.Errorf("%s:\n got %s\nwant %s", tc.call, got, want)
		}
	}
}
