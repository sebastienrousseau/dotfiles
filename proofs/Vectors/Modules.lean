/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Modules
import Vectors.Shared

/-! ## Files of a module, and a settings file -/

namespace ModulesVectors
open Dotfiles.Modules Vectors

/-- What is there, by the word for the test. -/
def homes : List (String × Home) :=
  [("absent", .absent), ("A", .file "A"), ("B", .file "B"), ("mine", .file "mine"), ("link", .link), ("folder", .folder),
   ("under-file", .blocked), ("under-link", .blocked)]

def showHome (word : String) : Home → String
  | .file t => t
  | .absent => "absent"
  | .blocked => word
  | .link => "link"
  | .folder => "folder"

def showAnswer : Answer → String | .has => "has" | .hasNot => "has-not" | .unclear => "unclear"
def showAnswers (os : List Answer) : String := if os.isEmpty then "-" else ",".intercalate (os.map showAnswer)

/-- What is there, the other modules' records, the plan, and what is there
afterwards. -/
def removals : Rows :=
  homes.flatMap fun (w, h) =>
    [[], [.has], [.hasNot], [.unclear], [.hasNot, .hasNot], [.hasNot, .has], [.has, .hasNot], [.hasNot, .unclear]].map fun os =>
      [w, showAnswers os,
       match plan "A" h os with | .gone => "gone" | .changed => "changed" | .shared => "shared" | .remove => "remove",
       showHome w (afterRemove "A" h os)]

/-- old, new, what is there, whether another module has it, in ~/.config. -/
def target (old new : Option String) (h : String × Home) (os : List Answer) (config : Bool) : String × String × Target :=
  ("/".intercalate [old.getD "-", new.getD "-", h.1, showAnswers os, if config then "config" else "home"], h.1,
   ⟨old, new, h.2, os, config⟩)

def showUpdate (ts : List (String × String × Target)) : List String :=
  [";".intercalate (ts.map (·.1)),
   match update (ts.map (·.2.2)) with
   | none => "refused"
   | some hs => ";".intercalate ((ts.zip hs).map fun (t, h) => showHome t.2.1 h)]

def updates : Rows :=
  let pairs : List (Option String × Option String) := [(some "A", some "A"), (some "A", some "B"), (some "A", none), (none, some "A"), (none, some "B")]
  let one := pairs.flatMap fun (o, n) => homes.flatMap fun h => [([] : List Answer), [.has]].flatMap fun os =>
    bools.map fun c => target o n h os c
  let some_ := [target (some "A") (some "B") ("A", .file "A") [] false, target (some "A") (some "B") ("mine", .file "mine") [] true,
    target (some "A") none ("A", .file "A") [] false, target (some "A") none ("mine", .file "mine") [] true, target none (some "B") ("absent", .absent) [] false,
    target none (some "B") ("mine", .file "mine") [] false, target (some "A") (some "B") ("absent", .absent) [] false]
  (one.map fun t => showUpdate [t]) ++ some_.flatMap fun a => some_.map fun b => showUpdate [a, b]

/-- Two files before an update, what it had made of them when it stopped, and
what they are when it is undone. -/
def undone : Rows :=
  let hs : List Home := [.absent, .file "A", .file "B", .link]
  let sh := showHome ""
  hs.flatMap fun a => hs.flatMap fun b => hs.flatMap fun c => hs.map fun d =>
    let before : Homes := fun p => if p = "one" then a else b
    let now : Homes := fun p => if p = "one" then c else d
    let after := undo (save ["one", "two"] before) now
    [sh a ++ ";" ++ sh b, sh c ++ ";" ++ sh d, sh (after "one") ++ ";" ++ sh (after "two")]

/-- What is there, what is there after an install, and what was put aside. -/
def installs : Rows :=
  homes.map fun (w, h) => match install "A" h with
    | none => [w, "refused", "-"]
    | some (after, aside) => [w, showHome w after, (aside.map (showHome w)).getD "-"]

def showLine : Line → String
  | .url v => "url = " ++ v
  | .other t => t

/-- An address, the lines of the file, those lines after it is set, and the
address that is read then. -/
def urls : Rows :=
  let us := ["https://a/i.json", "https://a/?x=y&z=1", "https://a/#b", "https://a/'b", "https://a/%20", "file:///tmp/i.json", "https://",
    "https://a b", "https://a\"b", "https://a\\b", "http://a", "", "HTTPS://a", " https://a", "ftp://https://a", "https://é"]
  let files : List (List Line) := [[], [.url "\"https://old\""], [.other "# mine", .url "\"https://old\" # why", .other "other = 1"],
    [.other "other = 1", .other "[t]", .other "x = \"url = 1\""], [.url "https://old", .url "\"https://two\""], [.other "", .url "'https://old'"]]
  let sh := fun (ls : List Line) => if ls.isEmpty then "-none-" else "|".intercalate (ls.map showLine)
  us.flatMap fun u => files.map fun f =>
    let out := if accepts u then put u f else f
    [u, sh f, sh out, (read out).getD "default"]

end ModulesVectors
