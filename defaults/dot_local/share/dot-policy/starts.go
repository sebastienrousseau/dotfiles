// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"path/filepath"
	"regexp"
	"strings"
)

// Where in a part of a shell command a command may start. The shell runs
// the word after "then", after "sudo -u root" and after "xargs -n1" as much
// as the first one, so a denied command is looked for there too.
// proofs/Dotfiles/Segments.lean has the same rules and proves what they find.

// wrappers run the command that follows them, after options of their own.
var wrappers = map[string]bool{
	"sudo": true, "doas": true, "env": true, "command": true, "exec": true, "builtin": true,
	"nice": true, "ionice": true, "nohup": true, "time": true, "timeout": true, "watch": true,
	"pkexec": true, "busybox": true, "coproc": true,
}

// runners do so too: xargs, and the shells with their -c.
var runners = map[string]bool{
	"xargs": true, "setsid": true, "stdbuf": true, "eval": true,
	"sh": true, "bash": true, "dash": true, "ksh": true, "zsh": true, "fish": true,
}

// toolRuns are the words of mise exec that a command comes after.
var toolRuns = map[string]bool{"--": true, "-c": true, "--command": true}

// findRuns are find's actions that run the command after them.
var findRuns = map[string]bool{"-exec": true, "-execdir": true, "-ok": true, "-okdir": true}

// keywords may stand before a command in the same segment.
var keywords = map[string]bool{
	"if": true, "then": true, "elif": true, "else": true, "while": true, "until": true,
	"do": true, "{": true, "!": true, "": true,
}

// place is what the next word of a segment may be.
type place int

const (
	atCommand    place = iota // a keyword, an assignment or a command
	afterWrapper              // the same, or an option of the wrapper
	afterOption               // the same, or the value of that option
	inFind                    // find's own words, up to -exec
	inTools                   // the tools mise puts on PATH, up to "--" or -c
	inCase                    // the words of a case, up to the ")" of a pattern
	inArguments               // the words of a command that runs no other
)

var (
	assignWordRe = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*=`)
	valueRe      = regexp.MustCompile(`^[0-9$]`)
)

// commandStarts is the index of each word where a command may start, in one
// pass. After an option of a wrapper there are two: its value may be a word
// of its own ("sudo -u root rm") or not ("sudo -E rm").
func commandStarts(words []string) []int {
	var out []int
	var starts bool
	at := atCommand
	for i, w := range words {
		if at, starts = at.next(w); starts {
			out = append(out, i)
		}
	}
	return out
}

// settingStarts is the index of each NAME=value where a command may start:
// it is set for the command after it.
func settingStarts(words []string) []int {
	var out []int
	at := atCommand
	for i, w := range words {
		if at <= afterOption && assignWordRe.MatchString(strings.TrimLeft(unquote(w), "(")) {
			out = append(out, i)
		}
		at, _ = at.next(w)
	}
	return out
}

// next is where the word w leads to, and whether w may start a command.
func (p place) next(w string) (to place, starts bool) {
	switch p {
	case inArguments:
		return inArguments, false
	case inFind:
		if findRuns[w] {
			return atCommand, false
		}
		return inFind, false
	case inTools:
		if toolRuns[w] {
			return atCommand, false
		}
		return inTools, false
	case inCase:
		if strings.HasSuffix(w, ")") {
			return atCommand, false
		}
		return inCase, false
	}
	return p.read(strings.TrimLeft(unquote(w), "("))
}

// read is next for a word w that may start a command.
func (p place) read(w string) (to place, starts bool) {
	switch {
	case keywords[w] || strings.HasSuffix(w, ")"): // "f()" and "pattern)" too
		return atCommand, false
	case assignWordRe.MatchString(w):
		return min(p, afterWrapper), false
	case p != atCommand && strings.HasPrefix(w, "-"):
		return afterOption, false
	}
	return p.run(w), true
}

// run is where the command w leads to.
func (p place) run(w string) place {
	name := commandName(w)
	switch {
	case name == "case":
		return inCase
	case name == "find":
		return inFind
	case name == "mise":
		return inTools
	case name == "coproc": // the word after it may be a name for it
		return afterOption
	case wrappers[name] || runners[name] || p == afterOption || (p == afterWrapper && valueRe.MatchString(w)):
		return afterWrapper
	}
	return inArguments
}

// commandName is the command a word names: /bin/rm and (rm are rm.
func commandName(word string) string {
	return filepath.Base(strings.TrimLeft(unquote(word), `(\`))
}

func unquote(s string) string {
	return strings.NewReplacer(`"`, "", `'`, "").Replace(s)
}
