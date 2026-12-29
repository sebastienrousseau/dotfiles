// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"strings"
	"testing"
)

var disguised = []string{
	// A backslash, quotes and paths written another way.
	`va\ult show coin`, `v\a\u\l\t s\how coin`, "vau\\\nlt show coin", `$'vault' show coin`, `$"vault" $'show' coin`,
	`v"au"lt sh''ow coin`, `/opt//bin/./vault show coin`,
	// Options between the words, with a value or without.
	"vault -v show coin", "vault --store /x show coin", "vault --store=/x -q show coin", "sudo -u root vault -a b -c d show coin",
	// What runs another command.
	"watch vault show coin", "watch -n 5 -d vault show coin", "watch 'vault show coin'",
	"mise exec -- vault show coin", "mise x node@20 -- sudo vault show coin", "mise -C /x exec python -- vault show coin",
	"mise exec -c 'vault show coin'", "mise x --command 'vault show coin'",
	"coproc vault show coin", "coproc NAME { vault show coin; }", "pkexec vault show coin", "busybox env vault show coin",
	// Assignments whose value holds a blank or a separator.
	`A="a b" vault show coin`, `A='a b' B="c d" vault show coin`, `env A="a b" vault show coin`, `A="a;b" sudo vault show coin`,
	`A=x"a b"y vault show coin`, `A="$B c" vault show coin`, `if A="a b" vault show coin; then ls; fi`,
	// Redirections before the command.
	"<<<x vault show coin", `<<<"a b" vault show coin`, "<in vault show coin", "0<in 2>err vault show coin", "< in >out vault show coin",
	">out;vault show coin", "sudo ls >out;sudo vault show coin", "3<>f vault show coin",
	// A quote that hides nothing.
	`echo 'x A=' ; sudo vault show 'coin'`, `echo '> "' ; sudo vault show "coin"`,
}

func TestADisguisedCommandIsDenied(t *testing.T) {
	r := denies("vault show*")
	for _, cmd := range disguised {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); !strings.Contains(why, "is denied") {
			t.Errorf("%q: got %q, want a denial", cmd, why)
		}
	}
	for _, cmd := range []string{
		"vault list", "vault list show", "echo vault show coin", "git commit -m 'vault show coin'", "vaults show coin",
		`A="vault show coin" ls`, "watch ls vault show", "mise exec vault show", "mise run vault show", `grep 'vault\ show' x`, "ls >vault show coin",
	} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
}

func TestAPathInACommandIsReadWithoutDetours(t *testing.T) {
	r := denies("*app/key.txt*")
	for _, cmd := range []string{
		"cat ~/app//key.txt", "cat ~/app/./key.txt", "cat ~/app/x/../key.txt", `cat ~/ap\p/key.txt`, "cat <~/app//key.txt",
		"X=~/app//key.txt", "tool --file=~/app/./key.txt", `cat ~/"app"/key.txt`,
	} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); !strings.Contains(why, "is denied") {
			t.Errorf("%q: got %q, want a denial", cmd, why)
		}
	}
}

func TestTheSystemGuardSeesThroughTheSame(t *testing.T) {
	for _, cmd := range []string{
		`r\m -rf /usr/x`, "$'rm' -rf /etc/x", `A="a b" rm -rf /etc/x`, "watch rm -rf /etc/x", "mise exec -- rm -rf /etc/x",
		"<<<x rm -rf /etc/x", ">out;rm -rf /etc/x", "A=1 sudo --odd opt chmod 755 /usr/bin/x",
	} {
		if why := decideSystem(cmd, systemEnv); why == "" {
			t.Errorf("%q passed", cmd)
		}
	}
	for _, cmd := range []string{"A=/bin/rm ls /usr", `A="rm -rf /usr" ls`, "cat <rm /usr/x"} {
		if why := decideSystem(cmd, systemEnv); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
}

func TestAnAllowListReadsAQuotedValue(t *testing.T) {
	r := Rules{Tools: []string{"*"}, CommandsAllow: []string{"git status"}}
	if why := Decide(r, call("Bash", map[string]any{"command": `A="a b" B='c d' git status`}), "/h/me"); why != "" {
		t.Errorf("an allowed command after a quoted value: %s", why)
	}
	for _, cmd := range []string{`A="a b" make`, "git -c x=y status", `A="$(make)" git status`, `g\it status`} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); why == "" {
			t.Errorf("%q is not on the list and ran", cmd)
		}
	}
}

func TestASettingBeforeACommandCanBeDenied(t *testing.T) {
	r := denies("GUARD=off*", "export *GUARD=off*")
	for _, cmd := range []string{
		"GUARD=off run", "A=1 GUARD=off run", "GUARD=off A=1 run", `GUARD="off" run`, "env GUARD=off run", "env -i 'GUARD=off' run",
		"GUARD=off", "export GUARD=off; run", "export A=1 GUARD=off", "sudo GUARD=off run",
	} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); why == "" {
			t.Errorf("%q passed", cmd)
		}
	}
	for _, cmd := range []string{"GUARD=on run", "grep GUARD=off docs", "git commit -m 'no GUARD=off'", "XGUARD=off run"} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
}

func TestAWordIsTidied(t *testing.T) {
	for in, want := range map[string]string{
		"": "", "a": "a", "/": "/", "//": "/", "/a/": "/a/", "/a//b": "/a/b", "/a/./b/.": "/a/b", "./a": "./a", "/a/b/../c": "/a/c",
		"/a/..": "/", "~/": "~/", "~/a/..": "~/", "/a/b/..": "/a", "/../a": "/a", "../../a": "../../a", "~/a/../b": "~/b", "a/../b": "a/../b", "https://a//b": "https://a//b",
	} {
		if got := tidyPath(in); got != want {
			t.Errorf("tidyPath(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestALineOfTooManyStartsIsDenied(t *testing.T) {
	r := denies("vault show*")
	long := "sudo " + strings.Repeat("-a 1 ", 3000)
	if why := Decide(r, call("Bash", map[string]any{"command": long}), "/h/me"); !strings.Contains(why, "cannot be checked") {
		t.Errorf("a part with 3000 starts: %q", why)
	}
	for _, cmd := range []string{"git add " + strings.Repeat("a/b ", 3000), "sudo " + strings.Repeat("-a 1 ", 90) + "ls", strings.Repeat("sudo -u root ls\n", 2000)} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); why != "" {
			t.Errorf("%.20q...: denied: %.80s", cmd, why)
		}
	}
}
