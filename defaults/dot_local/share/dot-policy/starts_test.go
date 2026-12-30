// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"reflect"
	"strings"
	"testing"
)

// A denied command is denied wherever a shell would start it.
func TestDecideFindsADeniedCommandWhereverItStarts(t *testing.T) {
	r := Rules{Tools: []string{"*"}, CommandsDeny: []string{"vault show*"}}
	for _, cmd := range []string{
		"vault show x", "ls; vault show x", "ls\nvault show x", "ls | vault show x", "ls || vault show x",
		"ls && vault show x", "sleep 1 & vault show x", "echo $(vault show x)", "echo `vault show x`",
		"cat <(vault show x)", "tee >(vault show x)",
		"(vault show x)", "( vault show x )", "((ls) && (vault show x))", "{ vault show x; }", "! vault show x",
		"if vault show x; then ls; fi", "if true; then vault show x; else ls; fi", "if ls; then ls; else vault show x; fi",
		"for i in 1; do vault show x; done", "while vault show x; do ls; done", "f() { vault show x; }; f",
		"case x in x) vault show x;; esac", "case $x in\n  a) ls ;;\n  *) vault show x ;;\nesac",
		"A=1 vault show x", "env vault show x", "env -i A=1 vault show x", "env -u HOME vault show x",
		"if A=1 sudo vault show x; then ls; fi", "sudo vault show x", "sudo -u root -H vault show x",
		"command vault show x", "exec vault show x", "nohup vault show x", "time vault show x", "nice -n 5 vault show x",
		"timeout 5 vault show x", "timeout -k 5 $T vault show x", "sudo env A=1 timeout 5s vault show x",
		"ls | xargs vault show", "ls | xargs -n1 -I {} vault show {}", "find . -name x -exec vault show {} +",
		"bash -c 'vault show x'", "sh -lc \"vault show x\"", "eval 'vault show x'", "sudo bash -c 'ls; vault show x'",
		"/opt/bin/vault show x", "sudo /opt/bin/vault show x", `\vault show x`, "vault  show\tx", "'vault' \"show\" x",
		"vault \\\n  show x", ">log vault show x",
	} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); !strings.Contains(why, "is denied") {
			t.Errorf("%q: got %q, want a denial", cmd, why)
		}
	}
	for _, cmd := range []string{
		"", "ls", "echo vault show x", "git commit -m 'vault show x'", "sudo git commit -m 'say vault show x'",
		"ls | xargs grep -l 'vault show x'", "vault list", "env", "sudo -u", "find . -name 'vault show x'",
		"case vault in show) ls;; esac",
	} {
		if why := Decide(r, call("Bash", map[string]any{"command": cmd}), "/h/me"); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
}

// The system guard looks in the same places.
func TestDecideSystemFindsACommandWhereverItStarts(t *testing.T) {
	for _, cmd := range []string{
		"ls | xargs rm -rf /etc/x", "xargs -n 1 chmod 777 /etc/x", "cat <(rm -rf /etc/x)", "tee >(rm -rf /etc/x)",
		"case x in x) rm -rf /etc/x;; esac", "f() { rm -rf /etc/x; }; f", "bash -c 'rm -rf /etc/x'",
		"sudo find /etc -delete", "find . -exec rm -rf /etc/x ;", "if A=1 rm -rf /etc/x; then ls; fi",
	} {
		if why := decideSystem(cmd, systemEnv); !strings.Contains(why, "/etc") {
			t.Errorf("%q: got %q, want a denial for /etc", cmd, why)
		}
	}
	for _, cmd := range []string{"ls | xargs grep rm /etc/hosts", "bash tests/x.sh rm /etc/x"} {
		if why := decideSystem(cmd, systemEnv); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
}

func TestEveryCommandInALineIsFound(t *testing.T) {
	for in, want := range map[string][]int{
		"": nil, "ls": {0}, "then ls x": {1}, "sudo -u root rm x": {0, 2, 3}, "sudo git add rm": {0, 1},
		"find . -exec rm x ;": {0, 3}, "case x in a) ls": {0, 4}, "timeout $T rm": {0, 1, 2}, "xargs -r": {0},
		"mise x a -- rm": {0, 4}, "coproc N rm": {0, 1, 2}, "A=1 env B=2 rm": {1, 3},
	} {
		if got := commandStarts(strings.Fields(in)); !reflect.DeepEqual(got, want) {
			t.Errorf("commandStarts(%q) = %v, want %v", in, got, want)
		}
	}
}
