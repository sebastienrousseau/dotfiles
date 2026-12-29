/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## Policies, and calls that try to get round them -/

namespace PolicyVectors
open Dotfiles.Policy Dotfiles.Glob Dotfiles.Segments Vectors

def home : String := "/h"
def cwd : String := "/w"

/-- `Env.expand` -/
def expand (p : String) : String :=
  let p := if p = "~" || p.startsWith "~/" then home ++ (p.drop 1).toString else p
  p.replace "{cwd}" cwd

def list (name : String) (l : List String) : List String :=
  if l = [] then [] else [name ++ " = [" ++ ", ".intercalate (l.map fun s => "\"" ++ s ++ "\"") ++ "]"]

def toml (r : Rules) : String := "; ".intercalate (list "tools" r.tools ++ list "tools_deny" r.toolsDeny ++
  list "paths_allow" r.pathsAllow ++ list "paths_deny" r.pathsDeny ++ list "hosts_allow" r.hostsAllow ++
  list "hosts_deny" r.hostsDeny ++ list "commands_allow" r.commandsAllow ++ list "commands_deny" r.commandsDeny)

def expanded (r : Rules) : Rules := { r with pathsAllow := r.pathsAllow.map expand, pathsDeny := r.pathsDeny.map expand }

def policies : List Rules :=
  [{}, { tools := ["*"] }, { tools := ["read"] }, { tools := ["sh*"], toolsDeny := ["Bash"] },
   { tools := ["*"], pathsAllow := ["{cwd}/**"], pathsDeny := ["{cwd}/.env", "**/secret/*"] },
   { tools := ["*"], pathsDeny := ["~/.keys/**", "~/.npm?c", "/w/a*/b"] },
   { tools := ["shell", "fetch"], hostsAllow := ["*.example.com", "x.org"], hostsDeny := ["evil.example.com"] },
   { tools := ["shell"], commandsAllow := ["git *", "ls", "cat ?"], commandsDeny := ["*coin*", "git push*"] },
   { tools := ["*"], commandsDeny := ["vault -d*", "vault show coin*"] }]

/-- How JSON writes the few characters used here. -/
def json (s : String) : String :=
  "\"" ++ ((((s.replace "\\" "\\\\").replace "\"" "\\\"").replace "\n" "\\n").replace "\t" "\\t") ++ "\""

def payload (tool key value : String) : String :=
  "{\"tool_name\":" ++ json tool ++ ",\"tool_input\":{" ++ json key ++ ":" ++ json value ++ "},\"cwd\":" ++ json cwd ++ "}"

def paths : List String :=
  ["/w", "/w/a.txt", "/w/.env", "/w/x/secret/k", "/w/secret/k/deep", "/ww", "/h/.keys", "/h/.keys/id",
   "/h/.keys/a/b\nc", "/h/.keysx", "/h/.npmrc", "/h/.npm/c", "/w/abc/b", "/w/a/x/b", "/w/é/b"]

def commands : List String :=
  ["ls", "git status", "git push", "ls; git push origin", "ls && vault -d k", "X=1 Y=2 git push", "ls | cat x",
   "cat xy", "echo $(vault show coin)", "echo `vault show coin`", "ls\nvault -d", "echo coin", "  git log  ",
   "(vault -d x)", "ls;;ls", "true||vault --x", "git log & ls", "A= ls", "ls &&", "ls $x", "vault \\\n-d", "",
   "cat <(vault show coin)", "tee >(git push)", "( git push )", "((ls) && (vault -d))", "{ vault -d; }", "! git push",
   "if vault -d x; then ls; fi", "if ls; then vault -d; else ls; fi", "for i in 1; do git push; done",
   "f() { git push; }; f", "case $x in\n a) ls ;;\n *) vault -d ;;\nesac", "env vault -d", "env -i A=1 vault -d",
   "sudo -u root -H git push", "command git push", "time git push", "nice -n 5 git push", "timeout -k 5 $T git push",
   "if A=1 sudo env B=2 timeout 5s git push; then ls; fi", "ls | xargs git push", "ls | xargs -n1 -I {} vault show {}",
   "ls | xargs -n1 -I {} vault show coin{}", "find . -name x -exec git push {} +", "find . -name 'git push'",
   "bash -c 'git push'", "sh -lc \"vault -d x\"", "eval 'vault -d'", "sudo bash -c 'ls; vault -d'", "/opt/bin/vault -d",
   "sudo /opt/bin/vault -d", "\\vault -d", "vault  show\tcoin", "'vault' \"-d\" x", "echo git push", "git commit -m 'git push'",
   "sudo git commit -m 'say git push'", "ls | xargs grep 'git push'", "sudo -u", "case git in push) ls;; esac",
   "sudo sudo sudo git push", "sudo -u find git push", "env A=1", "xargs", "sudo git status", "/", "sudo //", "a//b/ git push"]

/-- A URL and the host in it. -/
def urls : List (String × String) :=
  [("https://a.example.com/x", "a.example.com"), ("https://EVIL.example.com", "evil.example.com"),
   ("http://example.com:80/", "example.com"), ("https://u@x.org/?q=a.example.com", "x.org"),
   ("https://x.org.evil.com/", "x.org.evil.com")]

def calls : List (String × Call) :=
  (paths.map fun p => (payload "Read" "file_path" p, { tool := "Read", kind := "read", paths := [p] })) ++
  (commands.map fun c =>
    (payload "Bash" "command" c, shell "Bash" c)) ++
  (urls.map fun (u, h) => (payload "WebFetch" "url" u, { tool := "WebFetch", kind := "fetch", hosts := [h] })) ++
  [(payload "mcp__x__y" "path" "/w/b", { tool := "mcp__x__y", kind := "mcp", paths := ["/w/b"] }),
   (payload "Other" "x" "y", { tool := "Other", kind := "Other" })]

def verdict : Verdict → String
  | .allow => "allow"
  | .toolDenied => "tool is denied"
  | .toolNotAllowed => "tool is not allowed"
  | .pathDenied => "path is denied"
  | .pathOutside => "path is outside"
  | .commandDenied => "command is denied"
  | .commandNotAllowed => "command is not allowed"
  | .system => "system"
  | .hostDenied => "host is denied"
  | .hostNotAllowed => "host is not allowed"
  | .invalid => "invalid"

/-- The rules of the mode, the call, and what the program says of it. -/
def rows : Rows :=
  policies.flatMap fun r => calls.map fun (text, c) => [toml r, text, verdict (decide_ (expanded r) c false)]

/-! The file, the mode, the agent and the call: when it fails closed. -/

def files : List (String × File) :=
  let ask : Rules := { tools := ["read"] }
  let free : Rules := { tools := ["*"] }
  [("missing", .missing), ("broken", .broken), ("unreachable", .broken),
   ("valid", .valid "ask" [("ask", ask), ("free", free)]
     [(("codex", "free"), { toolsDeny := some ["shell"] }), (("codex", "ask"), { tools := some [] })])]

def closedCalls : List (String × Option Call) :=
  [("read", some { tool := "Read", kind := "read", paths := ["/w/a"] }),
   ("shell", some { tool := "Bash", kind := "shell", command := some "ls", parts := ["ls"] }), ("garbage", none)]

def closed : Rows :=
  files.flatMap fun (name, f) => ["", "ask", "free", "none", "unreadable"].flatMap fun mode =>
    ["claude", "codex"].flatMap fun agent => closedCalls.map fun (what, c) =>
      let kept := if mode = "unreadable" then none else some mode
      [name, mode, agent, what, if decideCall f agent kept c false = .allow then "allow" else "deny"]

/-- Whether a policy is there, or may be; dot-policy's answer by it; and by
the floor. -/
def hooks : Rows :=
  let answers := [("allow", Answer.said .allow), ("deny", .said .deny), ("fails", .failed), ("missing", .notInstalled)]
  [("none", true), ("there", false), ("unreachable", false)].flatMap fun (what, noPolicy) =>
    answers.flatMap fun (run, r) => answers.map fun (say, f) =>
      [what, run, say, if hook noPolicy r f = .allow then "allow" else "deny"]

def requests : Rows :=
  [[], ["haiku"], ["claude-*", "so?net"]].flatMap fun models => [0, 100].flatMap fun limit =>
    ["haiku", "claude-opus", "sonnet", "x/claude-1", ""].flatMap fun model => [0, 100, 101].map fun tokens =>
      [" ".intercalate models, toString limit, model, toString tokens,
        if request models limit model tokens then "0" else "1"]

/-- In cents: the two budgets, the two spends (`-` when unknown). -/
def budgets : Rows :=
  let spends := ([0, 79, 80, 99, 100, 101, 400, 500].flatMap fun t => [0, 79, 80, 100].map fun n => some (t, n)) ++ [none]
  [0, 100, 500].flatMap fun d => [0, 100].flatMap fun s => spends.map fun spent =>
    let (a, b) := match spent with | some (a, b) => (toString a, toString b) | none => ("-", "-")
    [toString d, toString s, a, b, match budget d s spent with | .pass => "pass" | .warn => "warn" | .block => "block"]

end PolicyVectors
