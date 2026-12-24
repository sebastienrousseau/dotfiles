// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"strings"
	"testing"
)

var systemEnv = Env{Home: "/h/me", Cwd: "/h/me/repo"}

func TestDecideSystemDenies(t *testing.T) {
	for cmd, dir := range map[string]string{
		// The command that prompted the guard, as it ran.
		`chmod +x "$WORK/bin/"*`:                  "/bin",
		"cat >x <<EOF\nEOF\nchmod +x $WORK/bin/*": "/bin",
		// Variables, read as empty.
		`rm -rf "$DIR/"`:                  "/",
		`rm -rf "$DIR"/*`:                 "/",
		`rm -rf "${DIR}/usr/share"`:       "/usr",
		`rm -rf ${DIR:-/etc}/x`:           "/etc",
		`rm -rf "$1/lib"`:                 "/lib",
		`W=$(mktemp -d); rm -rf "$W/etc"`: "/etc",
		// Literal targets.
		"rm -rf /":               "/",
		"rm -rf /*":              "/",
		"rm -rf /{bin,etc}":      "/",
		"rm -rf /b*":             "/",
		"rm -rf /[be]*":          "/",
		"rm -rf /?tc/x":          "/",
		"rm -rf $S/{bin":         "/",
		"mv /etc/hosts /tmp/x":   "/etc",
		"chown -R me /usr/share": "/usr",
		"/bin/rm -rf -- /boot":   "/boot",
		"rm -rf /h/me/../../usr": "/usr",
		"rm -rf /home":           "/home",
		"rm -rf /home/*":         "/home",
		"rm -rf /usr/local/*":    "/usr/local",
		"rm -rf ../../../etc":    "/etc",
		"rm -rf ~":               "/h/me",
		"rm -rf ~/*":             "/h/me",
		"rm -rf $HOME/.*":        "/h/me",
		"rm -rf ${HOME}":         "/h/me",
		"rm -rf $PWD/../":        "/h/me",
		// Where the command stands.
		"cd x && sudo -u root chmod 755 /usr/bin/x": "/usr",
		"if true; then rm -rf /etc/x; fi":           "/etc",
		"(rm -rf /etc/x)":                           "/etc",
		"env A=1 timeout 5 rm /etc/x":               "/etc",
		"chmod \\\n  +x /usr/bin/x":                 "/usr",
		"find /usr -name x -delete":                 "/usr",
		"find $D/etc -type f -exec chmod 600 {} +":  "/etc",
		"rm /etc/x 2>/dev/null":                     "/etc",
	} {
		why := decideSystem(cmd, systemEnv)
		if !strings.Contains(why, "system directory "+dir) || !strings.HasSuffix(strings.Split(why, " when ")[0], " "+dir) {
			t.Errorf("%q: got %q, want a denial for %s", cmd, why, dir)
		}
	}
}

func TestDecideSystemAllows(t *testing.T) {
	for _, cmd := range []string{
		"", "if", "ls /usr/bin", "echo rm /usr", "git rm x", "sudo pacman -Syu", "cp /etc/hosts x",
		`git commit -m "chmod /usr/bin"`,
		// Guarded, or harmless when empty.
		`chmod +x "${WORK:?}/bin/"*`, `rm -rf "${W:?not set}/etc"`,
		`rm -rf "$DIR"`, `rm -f "$DIR/file.txt"`, `for f in *; do rm "$f"; done`,
		`rm -rf "${TMPDIR:-/tmp}/x"`,
		// Empty, these name files in / that are no system directory.
		"rm $S/p-*.png", "rm $S/{a,b,c}.png", "rm -f $S/log.[0-9]",
		// The user's own files.
		"rm -rf build", "rm -rf ./bin", "chmod +x bin/*", "rm -rf ~/.cache/x", "rm ~/*.log",
		"rm -rf /tmp/x", "rm -rf /tmp/x/*", "rm -rf /var/tmp/x", "rm /dev/shm/x", "mv a /usr/local/bin/a",
		"rm -rf /h/me/repo/usr/bin", "rm -rf /etcetera", "chmod 755 x",
		// Redirections are not targets.
		"rm x 2>/dev/null", "rm x > /dev/null 2>&1", "rm x &>/dev/null",
		"find /usr -name rm", "find . -delete", "find /usr", "find",
	} {
		if why := decideSystem(cmd, systemEnv); why != "" {
			t.Errorf("%q: denied: %s", cmd, why)
		}
	}
}

// The reason tells the agent how to write the command safely, but only when
// a variable is the cause.
func TestDecideSystemReason(t *testing.T) {
	if why := decideSystem(`rm -rf "$W/etc"`, systemEnv); !strings.Contains(why, "write ${VAR:?}") {
		t.Errorf("an empty variable: %q", why)
	}
	if why := decideSystem("rm -rf /etc", systemEnv); strings.Contains(why, "VAR") {
		t.Errorf("a literal path: %q", why)
	}
}

// The guard holds whatever the policy lists, for each agent's shell tool.
func TestDecideAppliesTheSystemGuard(t *testing.T) {
	r := Rules{Tools: []string{"*"}, CommandsAllow: []string{"*"}}
	for _, tool := range []string{"Bash", "run_shell_command", "exec_command"} {
		if why := Decide(r, call(tool, map[string]any{"command": "rm -rf /usr/lib"}), "/h/me"); !strings.Contains(why, "/usr") {
			t.Errorf("%s: %q", tool, why)
		}
	}
	if why := Decide(r, call("Write", map[string]any{"file_path": "/w/x", "content": "rm -rf /usr"}), "/h/me"); why != "" {
		t.Errorf("a file's content is not a command: %q", why)
	}
}

func FuzzDecideSystem(f *testing.F) {
	for _, s := range []string{`rm -rf "$W/"*`, "find / -delete", "sudo", "chmod ${", "mv ~ $"} {
		f.Add(s)
	}
	f.Fuzz(func(_ *testing.T, cmd string) {
		_ = decideSystem(cmd, systemEnv)
		_ = decideSystem(cmd, Env{})
	})
}
