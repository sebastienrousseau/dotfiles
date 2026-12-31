/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.AiTools
import Vectors.Shared

/-! What `dot ai install`, `update`, `login` and `pattern edit` do and say. -/

namespace AiToolsVectors
open Dotfiles.AiTools Vectors

def status (ok : Bool) : String := if ok then "0" else "1"

/-- p is installed; n and m are not, n has an installer of its own; f is not,
and cannot be; b is not, and its installer fails after it wrote the file. -/
def tool (name : String) : Char → Tool
  | 'p' => ⟨name, true, false, true⟩
  | 'n' => ⟨name, false, true, true⟩
  | 'm' => ⟨name, false, false, true⟩
  | _ => ⟨name, false, true, false⟩

def rosters : List String :=
  "pnmf".toList.flatMap fun a => "pnmf".toList.flatMap fun b => "pfb".toList.map fun c => String.ofList [a, b, c]

/-- the three tools, what is asked, whether it is agreed to; what is
installed, and the status -/
def installs : Rows :=
  rosters.flatMap fun r =>
    let roster := match r.toList with
      | [a, b, c] => [tool "one" a, tool "two" b, tool "six" c]
      | _ => []
    [("all", Target.all), ("native", .native), ("two", .one "two"), ("none", .one "none")].flatMap fun (word, target) =>
      bools.map fun agreed =>
        let (done, ok) := install roster target agreed
        [r, word, flag agreed, " ".intercalate done, status ok]

def says : Says → String
  | .moved => "moved"
  | .upToDate => "current"
  | .unknown => "unknown"
  | .failed => "failed"

/-- the user's own pin (0 is none; 2 is the dotfiles'), the newest release,
whether there is a checkout, what goes well of: writing mise's file,
`[ai_tools]`, putting the file in place, the install; the pins and what is
installed then, and what is said -/
def updates : Rows :=
  [0, 1, 3].flatMap fun own => [none, some 1, some 2, some 3, some 4].flatMap fun latest => bools.flatMap fun checkout =>
    [(true, true, true, true), (false, true, true, true), (true, false, true, true), (true, true, false, true),
      (true, true, true, false)].map fun (a, b, c, d) =>
      let (p, word) := update ⟨2, 2, own, 1⟩ latest checkout ⟨a, b, c, d⟩
      [toString own, (latest.map toString).getD "?", flag checkout, flag a, flag b, flag c, flag d,
        toString p.data, toString p.config, toString p.own, toString p.installed, says word]

/-- after how many steps the move from 2 to 3 is killed; the pin in mise's file,
in its place and in `[ai_tools]` then, and after the next update -/
def kills : Rows :=
  (List.range 4).map fun k =>
    let f := killed 3 k ⟨2, 2, 2⟩
    let g := again 3 f
    [toString k, toString f.config, toString f.deployed, toString f.data, toString g.config, toString g.deployed, toString g.data]

/-- a tool's name is known, it is installed, its installer ends well, it is
there afterwards; the status -/
def singles : Rows :=
  bools.flatMap fun a => bools.flatMap fun b => bools.flatMap fun c => bools.map fun d =>
    [flag a, flag b, flag c, flag d, status (updateOne a b c d)]

/-- a is absent, r ready, l has a login that works, x one that fails, v
answers with an error, e has no sign-in -/
def kind : Char → Login
  | 'e' => ⟨false, true, false, true⟩
  | 'a' => ⟨true, false, false, true⟩
  | 'r' => ⟨true, true, false, true⟩
  | 'l' => ⟨true, true, true, true⟩
  | 'x' => ⟨true, true, true, false⟩
  | _ => ⟨true, true, false, false⟩

/-- two tools, whether they were named, a terminal; how many are said to be
ready, and the status (the roster has a tool that signs in) -/
def logins : Rows :=
  (("arlxve".toList.flatMap fun a => "arlxve".toList.flatMap fun b => bools.flatMap fun named => bools.map fun terminal =>
    let (ready, ok) := login named terminal [kind a, kind b]
    [String.ofList [a, b], flag named, flag terminal, toString ready, status ok]).filter (·.take 2 ≠ ["ee", "no"]))

def patterns : Rows :=
  ["fix", "a b", "", "../x", "/tmp/x", "x/y", ".hidden", "..", ".", "-n", "é", "x.md", "x/", "a..b"].map fun n =>
    [n, ((patternFile n.toList).map String.ofList).getD "refused"]

end AiToolsVectors
