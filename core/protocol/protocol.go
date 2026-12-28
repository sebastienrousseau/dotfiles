// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

// Package protocol implements the bounded DPP/1 hello profile, not arbitrary JSON-RPC.
package protocol

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

const MaxFrame = 65536

const (
	HelloProfile     = "org.dot.hello/v1"
	AssuranceAudit   = "audit"
	AssuranceProcess = "process"
)

var HelloCapabilities = []string{"materialize", "plan", "post-commit-effects", "validate"}

type Message struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      int             `json:"id"`
	Method  string          `json:"method,omitempty"`
	Params  json.RawMessage `json:"params,omitempty"`
	Result  json.RawMessage `json:"result,omitempty"`
}

// foldKey maps a member name to the form encoding/json uses to match it to a
// struct field: every rune becomes the smallest rune of its simple case-fold
// orbit. Two names with the same foldKey land in the same field, so Strict
// must treat them as duplicates. strings.ToLower is not enough: it leaves
// U+017F (long s) alone although encoding/json matches it to 's'.
func foldKey(s string) string {
	return strings.Map(func(r rune) rune {
		low := r
		for f := unicode.SimpleFold(r); f != r; f = unicode.SimpleFold(f) {
			low = min(low, f)
		}
		return low
	}, s)
}

// Strict rejects duplicate keys (compared the way encoding/json matches
// field names, so "names" and "Names" collide), unknown fields, trailing
// values and invalid UTF-8.
func Strict(data []byte, dst any) error {
	if !utf8.Valid(data) || len(data) > MaxFrame {
		return fmt.Errorf("DOT_E_PROTOCOL: encoding or size")
	}
	d := keyChecker{json.NewDecoder(bytes.NewReader(data))}
	if err := d.value(0); err != nil {
		return err
	}
	if _, err := d.Token(); err != io.EOF {
		return fmt.Errorf("DOT_E_PROTOCOL: trailing JSON")
	}
	fields := json.NewDecoder(bytes.NewReader(data))
	fields.DisallowUnknownFields()
	return fields.Decode(dst)
}

// keyChecker reads a JSON text token by token to find duplicate keys and
// excessive nesting, which json.Unmarshal accepts.
type keyChecker struct{ *json.Decoder }

func (d keyChecker) value(depth int) error {
	if depth > 16 {
		return fmt.Errorf("DOT_E_PROTOCOL: nesting")
	}
	t, err := d.Token()
	if err != nil {
		return err
	}
	delim, ok := t.(json.Delim)
	if !ok {
		return nil
	}
	switch delim {
	case '{':
		err = d.members(depth + 1)
	case '[':
		err = d.elements(depth + 1)
	default:
		err = fmt.Errorf("DOT_E_PROTOCOL: delimiter")
	}
	if err != nil {
		return err
	}
	_, err = d.Token()
	return err
}

func (d keyChecker) members(depth int) error {
	seen := map[string]bool{}
	for d.More() {
		k, err := d.Token()
		if err != nil {
			return err
		}
		key, ok := k.(string)
		if !ok || seen[foldKey(key)] {
			return fmt.Errorf("DOT_E_PROTOCOL: duplicate key")
		}
		seen[foldKey(key)] = true
		if err := d.value(depth); err != nil {
			return err
		}
	}
	return nil
}

func (d keyChecker) elements(depth int) error {
	for d.More() {
		if err := d.value(depth); err != nil {
			return err
		}
	}
	return nil
}

// readLength reads the only header a frame may have, and the blank line.
func readLength(r *bufio.Reader) (int, error) {
	line, err := r.ReadSlice('\n')
	if err != nil || len(line) > 64 || !bytes.HasSuffix(line, []byte("\r\n")) {
		return 0, fmt.Errorf("DOT_E_PROTOCOL: header")
	}
	length, ok := strings.CutPrefix(strings.TrimSuffix(string(line), "\r\n"), "Content-Length: ")
	if !ok {
		return 0, fmt.Errorf("DOT_E_PROTOCOL: framing")
	}
	n, err := strconv.Atoi(length)
	if err != nil || n < 1 || n > MaxFrame {
		return 0, fmt.Errorf("DOT_E_PROTOCOL: length")
	}
	blank, err := r.ReadSlice('\n')
	if err != nil || string(blank) != "\r\n" {
		return 0, fmt.Errorf("DOT_E_PROTOCOL: extra header")
	}
	return n, nil
}

func Read(r *bufio.Reader) (Message, error) {
	var m Message
	n, err := readLength(r)
	if err != nil {
		return m, err
	}
	data := make([]byte, n)
	if _, err := io.ReadFull(r, data); err != nil {
		return m, err
	}
	if err := Strict(data, &m); err != nil {
		return m, err
	}
	if m.JSONRPC != "2.0" || m.ID <= 0 {
		return m, fmt.Errorf("DOT_E_PROTOCOL: envelope")
	}
	return m, nil
}

func Write(w io.Writer, m Message) error {
	b, err := json.Marshal(m)
	if err != nil {
		return err
	}
	if len(b) > MaxFrame {
		return fmt.Errorf("DOT_E_PROTOCOL: length")
	}
	_, err = fmt.Fprintf(w, "Content-Length: %d\r\n\r\n%s", len(b), b)
	return err
}

func Value(v any) json.RawMessage {
	b, err := json.Marshal(v)
	if err != nil {
		panic(err)
	}
	return b
}

type Initialize struct {
	Protocol          int      `json:"protocol"`
	Profile           string   `json:"profile"`
	RequiredAssurance string   `json:"required_assurance"`
	Capabilities      []string `json:"capabilities"`
	Nonce             string   `json:"nonce"`
}
type Identity struct {
	Protocol     int      `json:"protocol"`
	Profile      string   `json:"profile"`
	Assurance    string   `json:"assurance"`
	Capabilities []string `json:"capabilities"`
	Nonce        string   `json:"nonce"`
	ID           string   `json:"id"`
}
type Proposal struct {
	Names   []string `json:"names"`
	Effects []Effect `json:"effects"`
}
type Effect struct {
	Kind          string `json:"kind"`
	Target        string `json:"target"`
	FailurePolicy string `json:"failure_policy"`
}
type Materialize struct {
	Stage string `json:"stage"`
}
type Artifact struct {
	Name   string `json:"name"`
	SHA256 string `json:"sha256"`
	Size   int    `json:"size"`
}
type Materialized struct {
	Artifacts []Artifact `json:"artifacts"`
}
type Validated struct {
	Valid bool `json:"valid"`
}
