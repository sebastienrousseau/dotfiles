// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"maps"
	"os"
	"regexp"
	"slices"
	"strings"
	"testing"
)

// named is every match of the pattern's group in a text, once.
func named(pattern, text string) []string {
	all := map[string]bool{}
	for _, m := range regexp.MustCompile(pattern).FindAllStringSubmatch(text, -1) {
		all[m[1]] = true
	}
	return slices.Sorted(maps.Keys(all))
}

// pagePart is what stands below a heading of the page.
func pagePart(t *testing.T, page, name string) string {
	t.Helper()
	_, after, ok := strings.Cut(page, "\n.SH "+name+"\n")
	if !ok {
		t.Fatalf("the page has no %s", name)
	}
	before, _, _ := strings.Cut(after, "\n.SH ")
	return "\n" + before
}

// The page is written by hand, because dot-policy reads its own arguments: what
// it names is what --help names, and the other way round.
func TestTheManualPageOfDotPolicyNamesWhatHelpNames(t *testing.T) {
	raw, err := os.ReadFile("man/dot-policy.1")
	if err != nil {
		t.Fatal(err)
	}
	page := strings.ReplaceAll(string(raw), `\-`, "-")
	_, commands, _ := strings.Cut(usage, "Commands:\n")
	commands, options, _ := strings.Cut(commands, "Options:\n")
	heads := strings.Join(named(`(?m)^\.TP\n(.*)$`, pagePart(t, page, "OPTIONS")), "\n")
	for what, pair := range map[string][2][]string{
		"commands": {named(`(?m)^  (\w+)  `, commands), named(`(?m)^\.TP\n\.B (.*)$`, pagePart(t, page, "COMMANDS"))},
		"options":  {named(`(?m)^ {2,6}(?:-\w, )?(--[\w-]+)`, options), named(`(--[\w-]+)`, heads)},
		"letters":  {named(`(?m)^  (-\w), `, options), named(`(?m)^\.BR (-\w) `, heads)},
	} {
		if len(pair[0]) == 0 || !slices.Equal(pair[0], pair[1]) {
			t.Errorf("%s: --help has %q, the page has %q", what, pair[0], pair[1])
		}
	}
	for _, name := range []string{"NAME", "SYNOPSIS", "DESCRIPTION", "EXIT STATUS", "ENVIRONMENT", "FILES", "EXAMPLES", "REPORTING BUGS", "SEE ALSO"} {
		pagePart(t, page, name)
	}
}
