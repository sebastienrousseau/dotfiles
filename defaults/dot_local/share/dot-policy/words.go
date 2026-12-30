// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"regexp"
	"slices"
	"strings"
)

// The shell reads ru\n, $'run' and "ru"n as run, and /a//b, /a/./b and
// /a/x/../b as one path. A command is looked for in each reading below, so
// that a second way to write a word hides nothing, and a reading that
// misunderstands a quote hides nothing either.

var (
	// escapeRe is a backslash before a character that is none to the shell.
	escapeRe = regexp.MustCompile(`\\([\w./:@%+=,-])`)
	// redirectRe is a redirection to or from a plain word.
	redirectRe = regexp.MustCompile(`(?:[0-9]*&?>>?[|&]?|[0-9]*<(?:<<|<-?|[&>])?)\s*[^\s;|&()<>]+`)
	// quotedRedirectRe is one whose word may hold quoted blanks.
	quotedRedirectRe = regexp.MustCompile(`(?:[0-9]*&?>>?[|&]?|[0-9]*<(?:<<|<-?|[&>])?)\s*(?:` + quotedWord + `)+`)
	// settingRe is NAME=value before a command; the value may hold quoted
	// blanks.
	settingRe = regexp.MustCompile("(^|[\\s;|&(`])([A-Za-z_][A-Za-z0-9_]*=)((?:" + quotedWord + ")+)")
	heldRe    = regexp.MustCompile("[\\s;|&()<>`]")
)

// quotedWord is a piece of a word: a quoted text that runs no command, or a
// character with no meaning of its own.
const quotedWord = "\"(?:[^\"\\\\`$]|\\\\.|\\$[^(\"])*\"|'[^']*'|[^\\s\"'`;|&()<>]"

// readings is each way to read cmd, on one line for each command and
// without redirections.
func readings(cmd string) []string {
	plain := unescape(cmd)
	out := []string{
		redirectRe.ReplaceAllString(strings.ReplaceAll(cmd, "\\\n", " "), " "),
		redirectRe.ReplaceAllString(plain, " "),
		quotedRedirectRe.ReplaceAllString(joinSettings(plain), " "),
	}
	return slices.Compact(out)
}

// maxStarts is how many commands one part may start. No one writes more; the
// work grows with its square, and an agent does not wait for a slow hook.
const maxStarts = 100

func tangled(cmd string) bool {
	for _, reading := range readings(cmd) {
		for _, part := range splitCommand(reading) {
			if len(commandStarts(strings.Fields(part))) > maxStarts {
				return true
			}
		}
	}
	return false
}

// unescape is cmd without the backslashes that change nothing, and with
// $'text' and $"text" as plain quoted text.
func unescape(cmd string) string {
	cmd = strings.NewReplacer("\\\n", "", `$'`, `'`, `$"`, `"`).Replace(cmd)
	return escapeRe.ReplaceAllString(cmd, "$1")
}

// joinSettings is cmd with each value of NAME=value as one word.
func joinSettings(cmd string) string {
	return settingRe.ReplaceAllStringFunc(cmd, func(s string) string {
		m := settingRe.FindStringSubmatch(s)
		return m[1] + m[2] + heldRe.ReplaceAllString(unquote(m[3]), "_")
	})
}

// commandTexts is every text a denied command may match: the line as
// written, its parts, the line with its words tidied, and in each reading each
// command that a part may start and each setting before one.
func commandTexts(cmd string, parts []string) []string {
	out := append([]string{strings.TrimSpace(cmd)}, parts...)
	out = append(out, strings.Join(tidyWords(strings.Fields(unescape(cmd))), " "))
	for _, reading := range readings(cmd) {
		for _, part := range splitCommand(reading) {
			out = append(out, commandForms(dropSettings(part))...)
			words := strings.Fields(part)
			for _, i := range settingStarts(words) {
				out = append(out, strings.Join(tidyWords(words[i:]), " "))
			}
		}
	}
	slices.Sort(out[1+len(parts):])
	return slices.Compact(out)
}

// commandForms is how each command that a part may start reads without
// quotes and spare blanks: as written, by its bare name, and with its paths
// tidied.
func commandForms(part string) []string {
	var out []string
	words := strings.Fields(part)
	form := func(first string, rest []string) {
		out = append(out, strings.Join(append([]string{first}, rest...), " "))
	}
	for _, i := range commandStarts(words) {
		rest := strings.Fields(unquote(strings.Join(words[i+1:], " ")))
		first := strings.TrimLeft(unquote(words[i]), "(")
		form(first, rest)
		form(commandName(words[i]), rest)
		form(commandName(words[i]), tidyWords(rest))
	}
	return out
}

// tidyWords is the words without quotes, their paths without detours.
func tidyWords(words []string) []string {
	out := make([]string, 0, len(words))
	for _, w := range words {
		if w = tidyPath(unquote(w)); w != "" {
			out = append(out, w)
		}
	}
	return out
}

// tidyPath is w, if it holds a path, without //, /./ and /x/../ in it. The
// part before the first "/" stays: it may be ~, .. or --option=.
func tidyPath(w string) string {
	if strings.Contains(w, "://") {
		return w
	}
	first, rest, isPath := strings.Cut(w, "/")
	if !isPath {
		return w
	}
	out := []string{first}
	for _, part := range strings.Split(rest, "/") {
		switch part {
		case "", ".":
		case "..":
			out = goUp(out)
		default:
			out = append(out, part)
		}
	}
	if strings.HasSuffix(rest, "/") || len(out) == 1 {
		out = append(out, "")
	}
	return strings.Join(out, "/")
}

// goUp is the parts of a path after a "..".
func goUp(parts []string) []string {
	switch last := len(parts) - 1; {
	case last > 0 && parts[last] != "..":
		return parts[:last]
	case last == 0 && parts[0] == "":
		return parts
	}
	return append(parts, "..")
}
