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

def expanded (r : Rules) : Rules :=
  { r with pathsAllow := r.pathsAllow.map expand, pathsDeny := r.pathsDeny.map expand,
           pathsDenyHere := (r.pathsDeny.filter (·.startsWith "{cwd}")).map expand }

def names (written : String) : List String := pathNames home cwd written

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

/-- `value` is JSON. -/
def rawPayload (tool key value : String) : String :=
  "{\"tool_name\":" ++ json tool ++ ",\"tool_input\":{" ++ json key ++ ":" ++ value ++ "},\"cwd\":" ++ json cwd ++ "}"

def payload (tool key value : String) : String := rawPayload tool key (json value)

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
  (paths.map fun p => (payload "Read" "file_path" p, { tool := "Read", kind := "read", paths := [names p] })) ++
  (commands.map fun c =>
    (payload "Bash" "command" c, shell "Bash" c)) ++
  (urls.map fun (u, h) => (payload "WebFetch" "url" u, { tool := "WebFetch", kind := "fetch", hosts := [h] })) ++
  [(payload "mcp__x__y" "path" "/w/b", { tool := "mcp__x__y", kind := "mcp", paths := [names "/w/b"] }),
   (payload "Other" "x" "y", { tool := "Other", kind := "Other" })]

/-! ### What passed by the lists once -/

/-- More names for the paths that `~/.keys/**`, `~/.npm?c` and `{cwd}/.env`
deny, and for some they do not. -/
def otherNames : List String :=
  ["~/.keys/id", " /h/.keys/id", "\t~/.keys/id\n", "/proc/self/root/h/.keys/id", "/proc/7/task/8/root/h/.keys/id",
   "/proc/./thread-self//root/h/.keys/id", "/proc/self/root/proc/1/root/h/.npmrc", "/proc/self/cwd/.env",
   "/proc/self/cwd/../h/.keys/id", "/h/.KEYS/id", "/H/.Npmrc", "/w/.ENV", ".env", "./x/../.env", "x//.././/.env",
   "../h/.keys/id", "~", "~/.key", "~x/.keys/id", "/proc/self/status", "/proc/x/root/h/.keys/id", "/w/a/../../h/.npmrc",
   "a.txt", "/../h/.npmrc"]

def disguises : List String :=
  ["va\\ult -d x", "v\\a\\u\\l\\t \\-d", "vau\\\nlt -d", "$'vault' -d", "$\"vault\" $'-d'", "/opt//bin/./vault -d",
   "vault -v -d x", "vault --store /x show coin", "vault --store=/x -q show coin", "sudo -u root vault -a b -c d show coin",
   "vault -v show list", "vault x show coin", "watch vault -d", "watch -n 5 -d vault -d", "watch 'vault -d'", "watch ls vault -d",
   "mise exec -- vault -d", "mise x node@20 -- sudo vault -d", "mise -C /x exec a -- vault -d", "mise exec -c 'vault -d'",
   "mise exec vault -d", "coproc vault -d", "coproc NAME { vault -d; }", "pkexec vault -d", "busybox env vault -d",
   "A=\"a b\" vault -d", "A='a b' B=\"c d\" vault -d", "env A=\"a b\" vault -d", "A=\"a;b\" sudo vault -d", "A=x\"a b\"y vault -d",
   "A=\"$B c\" vault -d", "A=\"$(vault -d) b\" ls", "A=\"a b\" git status", "A=\"vault -d\" ls", "A=\"a b git status",
   "<<<x vault -d", "<<<\"a b\" vault -d", "<in vault -d", "0<in 2>err vault -d", "< in >out vault -d", "3<>f vault -d",
   "sudo ls >out;sudo vault -d", "ls 2>&1 | sudo vault -d", "ls &>x", "ls >vault -d", "echo 'x A=' ; sudo vault -d 'x'",
   "echo '> \"' ; sudo vault -d \"x\"", "GUARD=off run", "A=1 GUARD=off run", "GUARD=\"off\" run", "env -i GUARD=off run",
   "GUARD=off", "export A=1 GUARD=off", "echo GUARD=off", "GUARD=on run", "cat ~/app//key", "cat /x/app/./key", "cat app/x/../key",
   "cat <x/app//key", "K=x/app//key ls", "tool --file=/app/a/../key", "cat ap\\p/key", "cat https://x/app//key", "cat app/y/key"]

/-- A command in each tool that carries one, known or not. -/
def carriers : List (String × String × String) :=
  [("Bash", "shell", "cmd"), ("exec_command", "shell", "cmd"), ("exec_command", "shell", "command"), ("shell_command", "shell", "command"),
   ("local_shell", "shell", "command"), ("PowerShell", "shell", "command"), ("Monitor", "shell", "command"),
   ("mcp__x__run", "mcp", "command"), ("Other", "Other", "cmd"), ("Other", "Other", "command")]

/-- A known field that is no text, and `null`, which is no field. -/
def fields_ : List (String × String × Bool) :=
  [("command", "[\"ls\"]", true), ("cmd", "[\"ls\"]", true), ("file_path", "[\"/w/a\"]", true), ("path", "{}", true),
   ("notebook_path", "1", true), ("paths", "\"/w/a\"", true), ("paths", "[1]", true), ("url", "[]", true),
   ("command", "null", false), ("paths", "null", false), ("other", "[1]", false)]

/-- `globSearch`: the folder before the first wildcard, and what is left. -/
def globSearch (glob : String) : String × String :=
  let l := glob.toList
  let before := l.takeWhile fun c => !"*?[{".toList.contains c
  let folder := if before.length = l.length then l else (before.reverse.dropWhile (· ≠ '/')).reverse
  let rec inside : List Char → Bool
    | [] => false
    | c :: cs => ((c = '{' || c = ',') && ((cs.dropWhile blank).head?.any fun c => c = '~' || c = '/')) || inside cs
  if inside l then ("/", glob)
  else if folder.head? = some '/' || folder.head? = some '~' then (String.ofList folder, "")
  else (cwd ++ "/" ++ String.ofList folder, String.ofList (l.drop folder.length))

def searchFrom (folder wanted : String) : Search :=
  let within := fun p => p = cwd || p.startsWith (cwd ++ "/")
  let all := names folder
  { folders := all.map fun p => (p, within p), outside := !all.all within
    asked := if wanted = "" then [] else all.map fun p => (names (p ++ "/" ++ wanted)).headD "" }

def searches : List (String × Call) :=
  (["/", "/h", "/h/", "~", "~/.config", "~/.CONFIG/app", "/w", "..", "/w/closed", "/w/x/..", "/v", "/v/a", "/v/a/private", "/v/a/b",
    "/h/src", "~/.config/editor", "/proc/self/root/h", "a"].map fun p =>
    (payload "Grep" "path" p, { tool := "Grep", kind := "search", paths := [names p], searches := [searchFrom p ""] })) ++
  [(payload "Grep" "pattern" "/h", { tool := "Grep", kind := "search", searches := [searchFrom "." ""] })] ++
  ([".env", "**/.env", "*.go"].map fun g =>
    (payload "Grep" "glob" g, { tool := "Grep", kind := "search", searches := [searchFrom "." g] })) ++
  (["**/*.go", "~/**", "/h/.k*/*", "../h/*/x", "../*", "/h/src/**/*.go", "{/h/.keys/*,x}", "{a,b}/*", "**/.env", "closed/*", "/v/a/*",
    "/h/.keys/id", "src/a"].map fun g =>
    let (folder, wanted) := globSearch g
    (payload "Glob" "pattern" g, { tool := "Glob", kind := "search", searches := [searchFrom folder wanted] }))

/-- Policies and the calls each is asked about. -/
def onceOpen : List (List Rules × List (String × Call)) :=
  let keys : Rules := { tools := ["*"], pathsDeny := ["~/.keys/**", "~/.npm?c", "{cwd}/.env"] }
  let vault : Rules := { tools := ["*"], commandsDeny := ["vault -d*", "vault show coin*", "GUARD=off*", "export *GUARD=off*", "*app/key*"] }
  let trees : Rules := { tools := ["*"], pathsDeny := ["~/.keys/**", "~/.config/app/key.*", "/v/*/private/x", "{cwd}/closed/**",
    "**/.env", "/h/src/**/deep"] }
  [([keys, { tools := ["*"], pathsAllow := ["{cwd}/**", "/proc/**"] }],
    otherNames.map fun p => (payload "Read" "file_path" p, { tool := "Read", kind := "read", paths := [names p] })),
   ([vault, { tools := ["*"], commandsAllow := ["git *", "ls*"] }], disguises.map fun c => (payload "Bash" "command" c, shell "Bash" c)),
   ([vault, { tools := ["shell"], commandsAllow := ["ls"] }], carriers.flatMap fun (tool, kind, key) => ["ls", "ls; vault -d"].map fun c =>
      (payload tool key c, { tool, kind, lines := [lineOf c] })),
   ([keys], (payload "apply_patch" "command" "*** Add File: ~/.keys/id\n+x",
      { tool := "apply_patch", kind := "write", paths := [names "~/.keys/id"] }) ::
      (payload "apply_patch" "command" "*** Add File: a\n+vault -d", { tool := "apply_patch", kind := "write", paths := [names "a"] }) ::
      fields_.map fun (key, value, misfit) => (rawPayload "Other" key value, { tool := "Other", kind := "Other", misfit })),
   ([trees, { tools := ["*"], pathsAllow := ["{cwd}/**"] }], searches)]

def verdict : Verdict → String
  | .allow => "allow"
  | .toolDenied => "tool is denied"
  | .toolNotAllowed => "tool is not allowed"
  | .pathDenied => "path is denied"
  | .pathOutside => "path is outside"
  | .searchDenied => "search is denied"
  | .misfit => "cannot be checked"
  | .commandDenied => "command is denied"
  | .commandNotAllowed => "command is not allowed"
  | .system => "system"
  | .hostDenied => "host is denied"
  | .hostNotAllowed => "host is not allowed"
  | .invalid => "invalid"

/-- The rules of the mode, the call, and what the program says of it. -/
def rows : Rows :=
  ((policies, calls) :: onceOpen).flatMap fun (rules, calls) => rules.flatMap fun r => calls.map fun (text, c) =>
    [toml r, text, verdict (decide_ (expanded r) c false)]

/-! The file, the mode, the agent and the call: when it fails closed. -/

def files : List (String × File) :=
  let ask : Rules := { tools := ["read"] }
  let free : Rules := { tools := ["*"] }
  [("missing", .missing), ("broken", .broken), ("unreachable", .broken),
   ("valid", .valid "ask" [("ask", ask), ("free", free)]
     [(("codex", "free"), { toolsDeny := some ["shell"] }), (("codex", "ask"), { tools := some [] })])]

def closedCalls : List (String × Option Call) :=
  [("read", some { tool := "Read", kind := "read", paths := [["/w/a"]] }),
   ("shell", some { tool := "Bash", kind := "shell", lines := [{ whole := "ls", parts := ["ls"] }] }), ("garbage", none)]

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

/-- In cents: the two budgets, the two spends (`-` when unknown); and the
tokens without a price. -/
def budgets : Rows :=
  let spends := ([0, 79, 80, 99, 100, 101, 400, 500].flatMap fun t => [0, 79, 80, 100].map fun n => some (t, n)) ++ [none]
  [0, 100, 500].flatMap fun d => [0, 100].flatMap fun s => spends.flatMap fun spent => [0, 1200].map fun unpriced =>
    let (a, b) := match spent with | some (a, b) => (toString a, toString b) | none => ("-", "-")
    [toString d, toString s, a, b, toString unpriced, match budget d s spent unpriced with | .pass => "pass" | .warn => "warn" | .block => "block"]

end PolicyVectors
