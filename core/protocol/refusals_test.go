// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package protocol

import (
	"bufio"
	"encoding/json"
	"fmt"
	"strings"
	"testing"
)

// frame wraps a body in the header that announces it.
func frame(body string) string {
	return fmt.Sprintf("Content-Length: %d\r\n\r\n%s", len(body), body)
}

func wantError(t *testing.T, err error, want string) {
	t.Helper()
	if err == nil || err.Error() != want {
		t.Fatalf("got error %v, want %q", err, want)
	}
}

func TestStrictRefusalReasons(t *testing.T) {
	const duplicate = "DOT_E_PROTOCOL: duplicate key"
	const nesting = "DOT_E_PROTOCOL: nesting"
	nested := func(open, last string, depth int) string {
		return strings.Repeat(open, depth) + "1" + strings.Repeat(last, depth)
	}
	for _, c := range []struct{ name, data, want string }{
		{"encoding", "\"\xff\"", "DOT_E_PROTOCOL: encoding or size"},
		{"size", `"` + strings.Repeat("a", MaxFrame) + `"`, "DOT_E_PROTOCOL: encoding or size"},
		{"empty", "", "EOF"},
		{"duplicate", `{"a":1,"A":2}`, duplicate},
		{"nested duplicate", `{"a":[{"b":{"c":1,"c":2}}]}`, duplicate},
		{"arrays", nested("[", "]", 17), nesting},
		{"objects", nested(`{"a":`, "}", 17), nesting},
		{"trailing value", `{} {}`, "DOT_E_PROTOCOL: trailing JSON"},
		{"unknown field", `{"other":1}`, `json: unknown field "other"`},
	} {
		t.Run(c.name, func(t *testing.T) {
			var dst Validated
			wantError(t, Strict([]byte(c.data), &dst), c.want)
		})
	}
	for _, malformed := range []string{`{`, `[`, `[1`, `{"a"`, `{"a":`, `{"a":1`, `{1:2}`, `[1 2]`, `]`, `}`, `{"a":1,}`} {
		var dst any
		if err := Strict([]byte(malformed), &dst); err == nil {
			t.Errorf("accepted %s as %v", malformed, dst)
		}
	}
	for _, deepest := range []string{nested("[", "]", 16), nested(`{"a":`, "}", 16)} {
		var dst any
		if err := Strict([]byte(deepest), &dst); err != nil {
			t.Errorf("rejected depth 16: %v", err)
		}
	}
}

func TestWriteSendsNoFrameThatReadRefuses(t *testing.T) {
	var sent strings.Builder
	long := json.RawMessage(`"` + strings.Repeat("a", MaxFrame) + `"`)
	wantError(t, Write(&sent, Message{JSONRPC: "2.0", ID: 1, Params: long}), "DOT_E_PROTOCOL: length")
	if err := Write(&sent, Message{JSONRPC: "2.0", ID: 1, Params: json.RawMessage("{")}); err == nil {
		t.Fatal("parameters that are no JSON were accepted")
	}
	if sent.Len() != 0 {
		t.Fatal("a refused message was sent:", sent.String())
	}
}

func TestAValueWithoutJSONIsAMistakeOfOurOwn(t *testing.T) {
	defer func() {
		if recover() == nil {
			t.Fatal("a function was written as JSON")
		}
	}()
	Value(func() {})
}

func TestReadRefusalReasons(t *testing.T) {
	const envelope = "DOT_E_PROTOCOL: envelope"
	const header = "DOT_E_PROTOCOL: header"
	const length = "DOT_E_PROTOCOL: length"
	for _, c := range []struct{ name, stream, want string }{
		{"no line", "Content-Length: 2", header},
		{"bare newline", "Content-Length: 2\n\r\n{}", header},
		{"long line", "Content-Length: " + strings.Repeat("0", 60) + "2\r\n\r\n{}", header},
		{"other header", "Content-Type: x\r\n\r\n{}", "DOT_E_PROTOCOL: framing"},
		{"not a number", "Content-Length: two\r\n\r\n{}", length},
		{"zero", "Content-Length: 0\r\n\r\n", length},
		{"over the limit", "Content-Length: 65537\r\n\r\n", length},
		{"second header", "Content-Length: 2\r\nX: y\r\n\r\n{}", "DOT_E_PROTOCOL: extra header"},
		{"short body", "Content-Length: 9\r\n\r\n{}", "unexpected EOF"},
		{"body", frame(`{} x`), "DOT_E_PROTOCOL: trailing JSON"},
		{"version", frame(`{"jsonrpc":"1.0","id":1}`), envelope},
		{"id", frame(`{"jsonrpc":"2.0","id":0}`), envelope},
	} {
		t.Run(c.name, func(t *testing.T) {
			_, err := Read(bufio.NewReaderSize(strings.NewReader(c.stream), 128))
			wantError(t, err, c.want)
		})
	}
}
