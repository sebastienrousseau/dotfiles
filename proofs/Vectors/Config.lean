/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Config
import Vectors.Shared

/-! ## Words for the commands of dot config, and what they come to -/

namespace ConfigVectors
open Dotfiles.Config Vectors

def showWords (ws : List String) : String := if ws.isEmpty then "-none-" else "|".intercalate ws

def syncs : Rows :=
  let pool := ["--check", "-c", "--pull", "--dry-run", "~/.zshrc", "--checks", "a b", ""]
  let wss := [[]] ++ pool.map (fun a => [a]) ++ (pool.flatMap fun a => pool.map fun b => [a, b]) ++
    [["--pull", "x", "--check"], ["x", "--pull", "-c", "y"], ["--check", "--check", "--pull"], ["-cv", "--pull"]]
  wss.map fun ws => [showWords ws, match sync ws with
    | .apply r => "|".intercalate ("apply" :: r)
    | .diff r => "|".intercalate ("diff" :: r)
    | .update r => "|".intercalate ("update" :: r)
    | .refused => "refused"]

def showHanded : Handed → String
  | .usage => "usage"
  | .unmanaged w => "unmanaged:" ++ w
  | .folder => "folder"
  | .words ws => "|".intercalate ("chezmoi" :: ws)

/-- The files `a` and `b c` are managed. -/
def files : Rows :=
  let wss := [[], [""], ["a"], ["b c"], ["a", "b c"], ["x"], ["a", "x"], ["x", "a"], ["x", "y"], ["-a"], ["a", "--apply"], ["", "a"], ["a", ""], ["*"]]
  (wss.map fun ws => ["add", showWords ws, showHanded (add ws)]) ++
  wss.map fun ws => ["edit", showWords ws, showHanded (edit (["a", "b c"].contains ·) ws)]

def saves : Rows :=
  let replies := [("silence", Reply.silence), ("enter", .enter), ("y", .key 'y'), ("Y", .key 'Y'), ("n", .key 'n'), ("x", .key 'x')]
  let answers : List (Option (List String)) := [none, some [], some ["feat: a"], some ["", "feat: a", "", "- b"], some ["```text", "feat: a", "```"],
    some ["```", "```"], some ["feat: a ``` b", "", ""], some ((List.range 45).map fun n => s!"line {n}")]
  let row := fun staged agent (answer : Option (List String)) (edited : Option (List String)) (r : String × Reply) =>
    [flag staged, agent, (answer.map showWords).getD "failed", (edited.map showWords).getD "-", r.1,
     ((save staged agent answer edited r.2).map showWords).getD "no-commit"]
  (answers.flatMap fun a => replies.map (row true "claude" a none)) ++
  ([some ["fix: mine", "", "- why"], some []].flatMap fun e => replies.map (row true "claude" (some ["feat: a"]) e)) ++
  (knows.map fun p => row true p (some ["feat: a"]) none ("y", .key 'y')) ++
  [row true "nobody" (some ["feat: a"]) none ("y", .key 'y'), row false "claude" (some ["feat: a"]) none ("y", .key 'y')]

def showInit : Init → String
  | .help => "help"
  | .wrong => "wrong"
  | .preview u => "preview:" ++ u
  | .taken => "taken"
  | .untrusted => "untrusted"
  | .run u aside apply => "run:" ++ u ++ (if aside then ",aside" else "") ++ if apply then ",apply" else ""

def inits : Rows :=
  let names := ["alice", "alice/configs", "https://example.com/r.git", "http://example.com/r", "git@host:a/b", "git@host", "a/b/c", "a b", "$x", "",
    "ssh://h/r", "https:/x", "a/", "/a", ".", "a;b/c", "git://h/r"]
  let lines : List (List String) := [[], ["--yes"], ["alice", "--help"], ["--what"], ["alice", "bob"], ["alice", "--yes", "--dry-run"], ["-n", "alice", "-y"],
    ["alice", "--yes", "--no-apply"], ["alice", "--force", "--yes"], ["-f", "-y", "alice"], ["alice", "--force"], ["alice", "--yes", "--"],
    ["--yes", "--", "alice"], ["alice", "--yes", "--", "--dry-run"], ["--yes", "--", "-x"], ["--", "alice", "bob"], ["alice", "-h", "--what"], ["alice", "--dry-run", "--force"]]
  let sources := [("free", Source.free), ("empty-folder", .emptyFolder), ("folder", .there), ("file", .there), ("link-to-nothing", .there)]
  (names.map fun w => (["--yes", w], ("free", Source.free), false)) ++
  (lines.flatMap fun l => sources.flatMap fun s => bools.map fun b => (l, s, b)) |>.map fun (ws, s, b) =>
    [showWords ws, s.1, flag b, showInit (init ws s.2 b)]

def cut (s : String) : Name := s.splitOn "/"
def joined (n : Name) : String := "/".intercalate n

/-- DOTFILES_DIR, the names in the bundle, the answer, and what comes of it.
The home is /h/u. -/
def imports : Rows :=
  let home := cut "/h/u"
  let sh := fun (rs : List Name) => ",".intercalate ((rs.eraseDups.map joined).mergeSort fun a b => decide (a ≤ b))
  let row := fun (dir : Option String) (ms : List String) (yes : Bool) =>
    [dir.getD "-", showWords ms, flag yes, match importBundle ⟨home, dir.map cut⟩ (ms.map cut) yes with
      | .badCheckout => "bad-checkout"
      | .empty => "empty"
      | .stray n => "stray:" ++ joined n
      | .declined rs => "declined:" ++ sh rs
      | .restored rs _ => "restored:" ++ sh rs]
  let dirs := [none, some "/h/u/dots", some "/h/u/dots/", some "/h//u", some "/h/u", some "/h/u/", some "/", some "//", some "/h", some "//h/u/", some "dots",
    some "./dots", some "/h/u/../u", some "/h/u/./dots", some "/h/u/..", some "/h/u/.local/share/mise/installs/x", some "/srv/d", some "/h/u/dots//",
    some "/h/u/.config", some "/h/user", some "/h/u/.local"]
  let members := [["/h/u/.dotfiles/a"], ["/h/u/dots/a"], ["/h/u/.ssh/id"], ["/h/u/.config/chezmoi/x", "/h/u/.local/share/mise/y/"]]
  let lists := [[], ["/h/u/.dotfiles/"], ["/h/u/.dotfiles", "/h/u/.dotfiles/a b"], ["/h/u/.dotfiles/../.ssh/id"], ["/h/u/.dotfiles/a/.."], ["/h/u/.dotfiles/./a"],
    ["/h/u/.dotfilesx/a"], ["h/u/.dotfiles/a"], ["/h//u/.dotfiles/a"], ["/h/u/.dotfiles//a"], ["/h/u/.dotfiles/a", "/etc/passwd"], ["/etc/passwd", "/h/u/.dotfiles/a"],
    ["/h/u/.dotfiles/..a"], ["/h/u/.config/chezmoi"], ["/h/u/.config"], ["/h/u/.dotfiles/a", "/h/u/.config/chezmoi/k", "/h/u/.local/share/mise/m"], ["/h/v/.dotfiles/a"], ["/"]]
  (dirs.flatMap fun d => members.map fun m => row d m true) ++ lists.flatMap fun l => bools.map (row none l)

end ConfigVectors
