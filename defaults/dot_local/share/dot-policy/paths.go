// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// One file has many names: a relative path, ~/, a link to it or to a folder
// on the way, /proc/self/root before it. A path is judged by each name it is
// known to have, so that a rule on one holds for all of them.

// maxLinks is how many links one path may lead through, as in Linux.
const maxLinks = 40

// procRe is a way back into the file system (root) or into a folder of the
// session (cwd), through a process.
var procRe = regexp.MustCompile(`^/proc/(?:self|thread-self|[0-9]+)(?:/task/[0-9]+)?/(root|cwd)$`)

// linkAt is where the link at p leads. The working directory of a process
// is read as the session's: this program has another.
func (e Env) linkAt(p string) (string, bool) {
	switch m := procRe.FindStringSubmatch(p); {
	case m == nil:
		to, err := os.Readlink(p)
		return to, err == nil
	case m[1] == "root":
		return "/", true
	}
	return e.Cwd, true
}

// resolve is where the absolute path p leads, as the kernel reads it: each
// link followed, ".." after it. What does not exist is kept as written.
func (e Env) resolve(p string) string {
	at, links := "/", 0
	for rest := strings.Split(p, "/"); len(rest) > 0; {
		next := filepath.Join(at, rest[0])
		step := !slices.Contains([]string{"", ".", ".."}, rest[0])
		rest = rest[1:]
		to, isLink := "", false
		if step && links < maxLinks {
			to, isLink = e.linkAt(next)
		}
		if !isLink {
			at = next
			continue
		}
		links++
		if filepath.IsAbs(to) {
			at = "/"
		}
		rest = append(strings.Split(to, "/"), rest...)
	}
	return at
}

// absolute is p from the session's directory, not cleaned.
func (e Env) absolute(p string) string {
	if filepath.IsAbs(p) {
		return p
	}
	return e.Cwd + "/" + p
}

// names is each name of the path an agent wrote: as written, as a tool
// reads it (no blanks around it, ~ filled in), and where that leads.
func (e Env) names(written string) []string {
	read := e.absolute(e.tilde(strings.TrimSpace(written)))
	all := []string{filepath.Clean(e.absolute(written)), filepath.Clean(read)}
	if filepath.IsAbs(read) {
		all = append(all, e.resolve(read))
	}
	return slices.Compact(all)
}

// patterns is each pattern with ~ and {cwd} filled in, and once more with
// the folder before its first wildcard as where that leads: what a rule
// names may lie behind a link itself, as /tmp does on macOS.
func (e Env) patterns(pats []string) []string {
	var out []string
	for _, pat := range pats {
		p := e.expand(pat)
		out = append(out, p)
		folder := strings.TrimSuffix(literalFolder(p, "*?"), "/")
		if !filepath.IsAbs(folder) {
			continue
		}
		if to := e.resolve(folder); to != filepath.Clean(folder) {
			out = append(out, strings.TrimSuffix(to, "/")+p[len(folder):])
		}
	}
	return out
}

// literalFolder is p up to the last "/" before the first of wild; all of p
// without one.
func literalFolder(p, wild string) string {
	i := strings.IndexAny(p, wild)
	if i < 0 {
		return p
	}
	return p[:strings.LastIndex(p[:i], "/")+1]
}

// decidePath judges a path by each of its names. A denied one is denied in
// any letter case: on macOS, and on some Linux disks, that is the same file.
func decidePath(r Rules, names []string, env Env) string {
	if p, ok := anyMatch(foldGlobs(env.patterns(r.PathsDeny)), names...); ok {
		return fmt.Sprintf("path %s is denied", p)
	}
	if len(r.PathsAllow) == 0 {
		return ""
	}
	allow := pathGlobs(env.patterns(r.PathsAllow))
	for _, p := range names {
		if _, ok := anyMatch(allow, p); !ok {
			return fmt.Sprintf("path %s is outside the allowed paths", p)
		}
	}
	return ""
}

// search is a folder that a call looks through, and what it asks for there
// (a glob from that folder, or "").
type search struct{ folder, wanted string }

// callSearches is every search the call makes.
func callSearches(c Call) []search {
	if c.Tool == "read_many_files" {
		var out []search
		for _, key := range []string{"paths", "include"} {
			list, _ := c.Input[key].([]any)
			for _, p := range texts(list) {
				out = append(out, globSearch(".", p))
			}
		}
		return out
	}
	if ToolClass(c.Tool) != "search" {
		return nil
	}
	folder := "."
	for _, key := range pathKeys {
		if v := str(c.Input, key); v != "" {
			folder = v
		}
	}
	if strings.EqualFold(c.Tool, "glob") {
		return []search{globSearch(folder, str(c.Input, "pattern"))}
	}
	return []search{{folder, str(c.Input, "glob") + str(c.Input, "include")}}
}

// alternativesRe finds a glob with a whole path among its alternatives.
var alternativesRe = regexp.MustCompile(`[{,]\s*[~/]`)

// globSearch is the search a glob makes: from the folder before its first
// wildcard down.
func globSearch(folder, glob string) search {
	glob = strings.TrimSpace(glob)
	if alternativesRe.MatchString(glob) {
		return search{"/", glob}
	}
	from := literalFolder(glob, "*?[{")
	if filepath.IsAbs(from) || strings.HasPrefix(from, "~") {
		return search{from, ""}
	}
	return search{folder + "/" + from, strings.TrimPrefix(glob, from)}
}

// decideSearch refuses a search that asks for a denied path, or that starts
// above one: it would read what the policy keeps from the agent. A pattern
// that starts with ** or, below the session's directory, with {cwd} does not
// count here: every search of a project would be refused for the .env in it.
func decideSearch(r Rules, s search, env Env) string {
	folders := env.names(s.folder)
	if s.wanted != "" {
		asked := make([]string, 0, len(folders))
		for _, folder := range folders {
			asked = append(asked, filepath.Join(folder, s.wanted))
		}
		if p, ok := anyMatch(foldGlobs(env.patterns(r.PathsDeny)), asked...); ok {
			return fmt.Sprintf("path %s is denied", p)
		}
	}
	if slices.ContainsFunc(folders, func(p string) bool { return treeOf(p, []string{env.Cwd}) == "" }) {
		if why := decidePath(r, folders, env); why != "" {
			return why
		}
	}
	for _, folder := range folders {
		if pat := env.reaches(folder, r.PathsDeny); pat != "" {
			return fmt.Sprintf("a search of %s would reach %s, which is denied; search a folder that does not hold it", folder, pat)
		}
	}
	return ""
}

// reaches is the first pattern that names something below folder, or "".
func (e Env) reaches(folder string, pats []string) string {
	ours := treeOf(folder, []string{e.Cwd, e.resolve(e.Cwd)}) != ""
	for _, pat := range pats {
		if ours && strings.HasPrefix(pat, "{cwd}") {
			continue
		}
		if slices.ContainsFunc(e.patterns([]string{pat}), func(p string) bool { return above(folder, p) }) {
			return pat
		}
	}
	return ""
}

// above says whether what pat names lies below the clean, absolute folder,
// name by name. A ** met on the way, or next, says nothing of where.
func above(folder, pat string) bool {
	if !filepath.IsAbs(pat) {
		return false
	}
	names := strings.FieldsFunc(folder, func(c rune) bool { return c == '/' })
	parts := strings.Split(pat[1:], "/")
	if len(parts) <= len(names) || strings.Contains(strings.Join(parts[:len(names)+1], "/"), "**") {
		return false
	}
	for i, name := range names {
		if _, ok := anyMatch(foldGlobs(parts[i:i+1]), name); !ok {
			return false
		}
	}
	return true
}
