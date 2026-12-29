// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"regexp"
	"strings"
	"unicode/utf8"
)

// Glob syntax, the same in every list:
//
//   - any run of characters without a "/"
//     **   any run of characters, "/" included; "dir/**" also matches dir
//     ?    one character other than "/"
//
// A line break is a character like any other ((?s)): a path may hold one.
//
// Commands are matched with slash false, so there "*" crosses "/" too: a
// command pattern such as "rm -rf *" covers "rm -rf /tmp/x".
func globRegexp(pat string, slash bool) *regexp.Regexp {
	var b strings.Builder
	b.WriteString("(?s)^")
	for i := 0; i < len(pat); i++ {
		i += globToken(&b, pat, i, slash)
	}
	b.WriteString("$")
	return regexp.MustCompile(b.String())
}

// globToken writes the regexp for the token at pat[i] and returns how
// many extra bytes it consumed.
func globToken(b *strings.Builder, pat string, i int, slash bool) int {
	one := "[^/]"
	if !slash {
		one = "."
	}
	switch {
	case strings.HasPrefix(pat[i:], "/**") && i+3 == len(pat):
		b.WriteString("(/.*)?")
		return 2
	case strings.HasPrefix(pat[i:], "**"):
		b.WriteString(".*")
		return 1
	case pat[i] == '*':
		b.WriteString(one + "*")
	case pat[i] == '?':
		b.WriteString(one)
	default:
		// One whole rune; a byte that is not UTF-8 becomes U+FFFD, which a
		// path or command never holds, so it matches nothing.
		r, n := utf8.DecodeRuneInString(pat[i:])
		b.WriteString(regexp.QuoteMeta(string(r)))
		return n - 1
	}
	return 0
}

// globs compiles patterns.
func globs(pats []string, slash bool) []*regexp.Regexp {
	out := make([]*regexp.Regexp, 0, len(pats))
	for _, p := range pats {
		out = append(out, globRegexp(p, slash))
	}
	return out
}

func pathGlobs(pats []string) []*regexp.Regexp { return globs(pats, true) }

// foldGlobs is pathGlobs for patterns that match in any letter case.
func foldGlobs(pats []string) []*regexp.Regexp {
	out := make([]*regexp.Regexp, 0, len(pats))
	for _, p := range pats {
		out = append(out, regexp.MustCompile("(?i)"+globRegexp(p, true).String()))
	}
	return out
}

// denyGlobs is globs for commands that are denied: options may stand at each
// blank of the pattern, so "git push*" covers "git -C /x push" too. An
// option may have a value of its own.
func denyGlobs(pats []string) []*regexp.Regexp {
	out := make([]*regexp.Regexp, 0, len(pats))
	for _, p := range pats {
		re := strings.ReplaceAll(globRegexp(p, false).String(), " ", ` (?:-\S*\s(?:[^-\s]\S*\s)?)*`)
		out = append(out, regexp.MustCompile(re))
	}
	return out
}

// anyMatch is the first of texts that one of the patterns matches.
func anyMatch(pats []*regexp.Regexp, texts ...string) (string, bool) {
	for _, s := range texts {
		for _, p := range pats {
			if p.MatchString(s) {
				return s, true
			}
		}
	}
	return "", false
}

// matchAny says whether s matches one of the patterns.
func matchAny(pats []string, s string, slash bool) bool {
	_, ok := anyMatch(globs(pats, slash), s)
	return ok
}
