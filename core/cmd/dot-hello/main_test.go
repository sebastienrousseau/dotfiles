// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"strings"
	"testing"

	"github.com/sebastienrousseau/dot-core/protocol"
)

func TestHelloAgreesToEachAssurance(t *testing.T) {
	request := protocol.Initialize{
		Protocol: 1, Profile: protocol.HelloProfile, RequiredAssurance: protocol.AssuranceAudit,
		Capabilities: append([]string(nil), protocol.HelloCapabilities...), Nonce: strings.Repeat("a", 64),
	}
	for _, assurance := range []string{protocol.AssuranceProcess, protocol.AssuranceAudit} {
		request.RequiredAssurance = assurance
		identity, err := negotiate(request)
		if err != nil || identity.Nonce != request.Nonce || identity.Assurance != assurance {
			t.Fatal(identity, err)
		}
	}
	for kind, change := range map[string]func(*protocol.Initialize){
		"protocol":           func(p *protocol.Initialize) { p.Protocol = 2 },
		"profile":            func(p *protocol.Initialize) { p.Profile = "org.dot.general/v1" },
		"assurance":          func(p *protocol.Initialize) { p.RequiredAssurance = "none" },
		"missing-capability": func(p *protocol.Initialize) { p.Capabilities = p.Capabilities[:2] },
		"capability-order": func(p *protocol.Initialize) {
			p.Capabilities[0], p.Capabilities[1] = p.Capabilities[1], p.Capabilities[0]
		},
		"nonce-length":   func(p *protocol.Initialize) { p.Nonce = strings.Repeat("a", 62) },
		"nonce-encoding": func(p *protocol.Initialize) { p.Nonce = strings.Repeat("z", 64) },
	} {
		t.Run(kind, func(t *testing.T) {
			bad := request
			bad.Capabilities = append([]string(nil), request.Capabilities...)
			change(&bad)
			if _, err := negotiate(bad); err == nil {
				t.Fatal("invalid negotiation accepted")
			}
		})
	}
}
