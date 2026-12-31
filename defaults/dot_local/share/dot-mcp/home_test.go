// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
package main

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"testing"
)

// TestMain gives the whole test binary a home folder of its own, and fails
// when a test leaves a file in it. The shells export XDG_STATE_HOME and its
// siblings, so a test that forgot to set them wrote to the real ones: the
// saved chat of whoever ran the tests was replaced by a test's text.
//
// Name asked for by Go's testing package.
func TestMain(m *testing.M) {
	code := atHome(m.Run)
	removeBuilt()
	os.Exit(code)
}

func atHome(run func() int) int {
	keepGoCaches()
	home, err := os.MkdirTemp("", "dot-test-home-")
	if err != nil {
		fmt.Fprintln(os.Stderr, "no throwaway home folder:", err)
		return 1
	}
	defer func() { _ = os.RemoveAll(home) }()
	for name, dir := range map[string]string{
		"HOME": "", "USERPROFILE": "", "XDG_STATE_HOME": "state", "XDG_CONFIG_HOME": "config",
		"XDG_DATA_HOME": "data", "XDG_CACHE_HOME": "cache", "XDG_RUNTIME_DIR": "run",
	} {
		_ = os.Setenv(name, filepath.Join(home, dir))
	}
	code := run()
	for _, path := range filesIn(home) {
		fmt.Fprintln(os.Stderr, "a test wrote to the home folder:", path)
		code = 1
	}
	return code
}

// keepGoCaches: a test that builds a helper uses the caches of the real home.
func keepGoCaches() {
	if cache, err := os.UserCacheDir(); err == nil && os.Getenv("GOCACHE") == "" {
		_ = os.Setenv("GOCACHE", filepath.Join(cache, "go-build"))
	}
	if home, err := os.UserHomeDir(); err == nil && os.Getenv("GOMODCACHE") == "" {
		_ = os.Setenv("GOMODCACHE", filepath.Join(home, "go", "pkg", "mod"))
	}
}

// filesIn lists the files below dir, without the go command's own counters.
func filesIn(dir string) (files []string) {
	_ = filepath.WalkDir(dir, func(path string, entry fs.DirEntry, err error) error {
		switch {
		case err != nil:
		case entry.IsDir() && entry.Name() == "telemetry":
			return fs.SkipDir
		case !entry.IsDir():
			files = append(files, path)
		}
		return nil
	})
	return files
}
