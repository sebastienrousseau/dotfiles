// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package transaction

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"maps"
	"slices"
	"strconv"
)

const MaxFile = 65536

type Snapshot struct {
	Exists bool   `json:"exists"`
	Digest string `json:"sha256"`
	Mode   uint32 `json:"mode"`
	UID    uint32 `json:"uid"`
	GID    uint32 `json:"gid"`
}
type Operation struct {
	Name   string   `json:"name"`
	Before Snapshot `json:"before"`
	After  Snapshot `json:"after"`
}
type Effect struct {
	Kind          string `json:"kind"`
	Target        string `json:"target"`
	FailurePolicy string `json:"failure_policy"`
}
type Plan struct {
	Version      int         `json:"version"`
	RootID       string      `json:"root_id"`
	Nonce        string      `json:"nonce"`
	PluginDigest string      `json:"plugin_digest"`
	ProposalID   string      `json:"proposal_id"`
	Operations   []Operation `json:"operations"`
	Effects      []Effect    `json:"effects,omitempty"`
}
type Sealed struct {
	Plan Plan   `json:"plan"`
	ID   string `json:"plan_id"`
}

func Digest(b []byte) string { s := sha256.Sum256(b); return hex.EncodeToString(s[:]) }

// Canonical implements the deliberately restricted JCS profile: ASCII strings,
// integer-safe nonnegative numbers, arrays and closed ASCII-key objects only.
// It rejects Unicode/floating point rather than silently minting non-JCS hashes.
func Canonical(v any) ([]byte, error) {
	b, err := json.Marshal(v)
	if err != nil {
		return nil, err
	}
	d := json.NewDecoder(bytes.NewReader(b))
	d.UseNumber()
	var value any
	if err := d.Decode(&value); err != nil {
		return nil, err
	}
	var out canonicalWriter
	if err := out.value(value); err != nil {
		return nil, err
	}
	return out.Bytes(), nil
}

// canonicalWriter collects the canonical form of a decoded JSON value.
type canonicalWriter struct{ bytes.Buffer }

func (w *canonicalWriter) value(v any) error {
	switch x := v.(type) {
	case nil:
		w.WriteString("null")
		return nil
	case bool:
		w.WriteString(strconv.FormatBool(x))
		return nil
	case string:
		return w.text(x)
	case json.Number:
		return w.number(x)
	case []any:
		return w.array(x)
	case map[string]any:
		return w.object(x)
	default:
		return fmt.Errorf("DOT_E_VALIDATION: unsupported canonical value")
	}
}

func (w *canonicalWriter) text(s string) error {
	for _, c := range s {
		if c < 32 || c > 126 {
			return fmt.Errorf("DOT_E_VALIDATION: hello profile requires printable ASCII")
		}
	}
	e := json.NewEncoder(w)
	e.SetEscapeHTML(false)
	if err := e.Encode(s); err != nil {
		return err
	}
	// Encode ends each value with a newline, which is not canonical.
	w.Truncate(w.Len() - 1)
	return nil
}

func (w *canonicalWriter) number(x json.Number) error {
	n, err := strconv.ParseUint(string(x), 10, 53)
	if err != nil {
		return fmt.Errorf("DOT_E_VALIDATION: integer profile")
	}
	w.WriteString(strconv.FormatUint(n, 10))
	return nil
}

func (w *canonicalWriter) array(items []any) error {
	w.WriteByte('[')
	for i, item := range items {
		if i > 0 {
			w.WriteByte(',')
		}
		if err := w.value(item); err != nil {
			return err
		}
	}
	w.WriteByte(']')
	return nil
}

func (w *canonicalWriter) object(members map[string]any) error {
	w.WriteByte('{')
	for i, k := range slices.Sorted(maps.Keys(members)) {
		if i > 0 {
			w.WriteByte(',')
		}
		if err := w.text(k); err != nil {
			return err
		}
		w.WriteByte(':')
		if err := w.value(members[k]); err != nil {
			return err
		}
	}
	w.WriteByte('}')
	return nil
}

func Seal(p Plan) (Sealed, error) { b, err := Canonical(p); return Sealed{Plan: p, ID: Digest(b)}, err }
