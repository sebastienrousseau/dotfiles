//go:build linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package host

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"

	"github.com/sebastienrousseau/dot-core/protocol"
)

func pluginCommand(ctx context.Context, plugin *os.File, stage, assurance string) (*exec.Cmd, func(), error) {
	if assurance == protocol.AssuranceAudit {
		return descriptorCommand(ctx, plugin, nil), func() {}, nil
	}
	if assurance != protocol.AssuranceProcess {
		return nil, nil, fmt.Errorf("DOT_E_POLICY: unsupported assurance")
	}
	core, _ := os.Executable() // when it is unknown, the path is relative and refused
	return containedCommand(ctx, filepath.Join(filepath.Dir(core), "dot-sandbox"), plugin, stage)
}

func containedCommand(ctx context.Context, runnerPath string, plugin *os.File, stage string) (*exec.Cmd, func(), error) {
	if !filepath.IsAbs(runnerPath) {
		return nil, nil, fmt.Errorf("DOT_E_SANDBOX_UNAVAILABLE: the folder of dot-core is unknown")
	}
	runner, _, err := openBinary(runnerPath)
	if err != nil {
		return nil, nil, fmt.Errorf("DOT_E_SANDBOX_UNAVAILABLE: trusted runner: %w", err)
	}
	closeRunner := func() { runner.Close() }
	return descriptorCommand(ctx, runner, []*os.File{plugin}, descriptorPath(4), stage), closeRunner, nil
}
