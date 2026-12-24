// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"fmt"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// The system guard: whatever the policy says, a shell command may not
// delete, move or change the permissions of a system directory. A variable
// is read as empty, because that is how the damage happens: with WORK unset,
// chmod +x "$WORK/bin/"* is chmod +x /bin/*. "${WORK:?}/bin" stops the
// shell instead, so it passes.
//
// Like commandSegments it is a guardrail, not a shell parser: a heredoc's
// lines are read as commands, and a command that hides its target (xargs,
// a script file) is not caught.

// mutators are the commands that delete, move or change permissions.
var mutators = map[string]bool{
	"rm": true, "rmdir": true, "unlink": true, "shred": true, "truncate": true, "mv": true,
	"chmod": true, "chown": true, "chgrp": true, "chattr": true, "setfacl": true,
}

// wrappers run the command that follows them, after options of their own.
var wrappers = map[string]bool{
	"sudo": true, "doas": true, "env": true, "command": true, "exec": true, "builtin": true,
	"nice": true, "ionice": true, "nohup": true, "time": true, "timeout": true,
}

// findRuns are find's actions that run the command after them.
var findRuns = map[string]bool{"-exec": true, "-execdir": true, "-ok": true, "-okdir": true}

// keywords may stand before a command in the same segment.
var keywords = map[string]bool{
	"if": true, "then": true, "elif": true, "else": true, "while": true, "until": true,
	"do": true, "{": true, "(": true, "!": true,
}

// systemTrees are protected with everything in them.
var systemTrees = []string{
	"/bin", "/sbin", "/lib", "/lib32", "/lib64", "/usr", "/etc", "/boot", "/root",
	"/dev", "/proc", "/sys", "/System",
}

// openTrees lie in a system tree but hold a user's own files.
var openTrees = []string{"/usr/local", "/dev/shm"}

// systemRoots are protected themselves, and as a whole ("/opt/*"); what
// they hold by name is not. The user's home directory is one more.
var systemRoots = []string{
	"/", "/home", "/var", "/opt", "/mnt", "/media", "/srv", "/run", "/tmp", "/nix",
	"/usr/local", "/Users", "/Library", "/Applications", "/Volumes", "/private",
}

var (
	redirectRe = regexp.MustCompile(`[0-9]*&?>>?[|&]?\s*\S+`)
	guardedRe  = regexp.MustCompile(`\$\{[A-Za-z_][A-Za-z0-9_]*:\?`)
	defaultRe  = regexp.MustCompile(`\$\{[A-Za-z_][A-Za-z0-9_]*:?[-=]([^}]*)\}`)
	variableRe = regexp.MustCompile(`\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*|\$[0-9@*#?!$-]`)
	wholeRe    = regexp.MustCompile(`^[.*?]*\*[.*?]*$`)
)

// decideSystem returns why cmd is denied, or "".
func decideSystem(cmd string, env Env) string {
	cmd = strings.ReplaceAll(cmd, "\\\n", " ")
	cmd = redirectRe.ReplaceAllString(cmd, " ")
	for _, seg := range commandSegments(cmd) {
		name, targets := mutation(strings.Fields(seg))
		for _, t := range targets {
			dir := systemTarget(t, env)
			if dir == "" {
				continue
			}
			why := fmt.Sprintf("%s %s would change the system directory %s", name, t, dir)
			if strings.Contains(t, "$") {
				why += " when the variable is empty; write ${VAR:?} so the shell stops instead"
			}
			return why
		}
	}
	return ""
}

// mutation is the mutating command the words run and what it acts on; no
// targets when they run none.
func mutation(words []string) (name string, targets []string) {
	for len(words) > 0 && keywords[words[0]] {
		words = words[1:]
	}
	if len(words) == 0 {
		return "", nil
	}
	first := commandName(words[0])
	if first == "find" {
		return findMutation(words[1:])
	}
	if i := mutatorAt(words); i == 0 || (i > 0 && wrappers[first]) {
		return commandName(words[i]), operands(words[i+1:])
	}
	return "", nil
}

// commandName is the command a word names: /bin/rm and (rm are rm.
func commandName(word string) string {
	return filepath.Base(strings.TrimLeft(unquote(word), `(\`))
}

// mutatorAt is the index of the first mutating command in words, or -1.
func mutatorAt(words []string) int {
	for i, w := range words {
		if mutators[commandName(w)] {
			return i
		}
	}
	return -1
}

func operands(words []string) []string {
	var out []string
	for _, w := range words {
		if !strings.HasPrefix(w, "-") {
			out = append(out, w)
		}
	}
	return out
}

// findMutation reads find's words: it changes the paths it starts from when
// it has -delete or runs a mutating command.
func findMutation(words []string) (name string, targets []string) {
	start := len(words)
	for i, w := range words {
		if strings.HasPrefix(w, "-") {
			start = i
			break
		}
	}
	for _, w := range words[start:] {
		if w == "-delete" {
			return "find -delete", words[:start]
		}
	}
	if i := mutatorAt(words[start:]); i > 0 && findRuns[words[start+i-1]] {
		return "find " + commandName(words[start+i]), words[:start]
	}
	return "", nil
}

func unquote(s string) string {
	return strings.NewReplacer(`"`, "", `'`, "").Replace(s)
}

// systemTarget is the protected directory the operand names, or "".
func systemTarget(operand string, env Env) string {
	if guardedRe.MatchString(operand) {
		return ""
	}
	p := expandOperand(operand, env)
	if p == "" {
		return ""
	}
	if !filepath.IsAbs(p) {
		p = filepath.Join(env.Cwd, p)
	}
	return protectedDir(filepath.Clean(p), env.Home)
}

// expandOperand reads an operand as the shell would with every variable but
// HOME and PWD unset.
func expandOperand(s string, env Env) string {
	s = unquote(s)
	if s == "~" || strings.HasPrefix(s, "~/") {
		s = env.Home + s[1:]
	}
	s = strings.NewReplacer("${HOME}", env.Home, "${PWD}", env.Cwd).Replace(s)
	s = defaultRe.ReplaceAllString(s, "$1")
	return variableRe.ReplaceAllStringFunc(s, func(v string) string {
		switch v {
		case "$HOME":
			return env.Home
		case "$PWD":
			return env.Cwd
		}
		return ""
	})
}

// protectedDir is the protected directory that the clean, absolute path p
// lies in or names as a whole, or "".
func protectedDir(p, home string) string {
	whole := wholeRe.MatchString(filepath.Base(p))
	if !whole && treeOf(p, openTrees) != "" && !slices.Contains(systemRoots, p) {
		return ""
	}
	first, _, _ := strings.Cut(p[1:], "/")
	if strings.ContainsAny(first, "*?[{") && matchesSystemDir("/"+first) {
		return "/"
	}
	if whole {
		p = filepath.Dir(p)
	}
	if p == home || slices.Contains(systemRoots, p) {
		return p
	}
	return treeOf(p, systemTrees)
}

// treeOf is the one of dirs that p is or lies in, or "".
func treeOf(p string, dirs []string) string {
	for _, dir := range dirs {
		if p == dir || strings.HasPrefix(p, dir+"/") {
			return dir
		}
	}
	return ""
}

// shellGlob turns a pattern's metacharacters into a regexp's; a character
// class is read as any one character.
var shellGlob = strings.NewReplacer("*", ".*", "?", ".", `\{`, "(", `\}`, ")", ",", "|")

var classRe = regexp.MustCompile(`\[[^\]]*\]`)

// matchesSystemDir says whether a pattern for a top-level name ("/*",
// "/b*", "/{bin,etc}") can match a protected directory. One it cannot read
// counts as a match.
func matchesSystemDir(pat string) bool {
	pat = classRe.ReplaceAllString(pat, "?")
	quoted := strings.NewReplacer(".", `\.`, "+", `\+`, "(", `\(`, ")", `\)`, "|", `\|`, "$", `\$`, "^", `\^`,
		"[", `\[`, "]", `\]`, `\`, `\\`, "{", `\{`, "}", `\}`).Replace(pat)
	re, err := regexp.Compile("^" + shellGlob.Replace(quoted) + "$")
	if err != nil {
		return true
	}
	for _, dir := range append(append([]string{}, systemTrees...), systemRoots...) {
		if dir != "/" && re.MatchString(dir) {
			return true
		}
	}
	return false
}
