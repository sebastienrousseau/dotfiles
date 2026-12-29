/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Capture
import Vectors.Generations

/-! ## What a generation holds, for homes, statuses and odd lines -/

namespace CaptureVectors
open Dotfiles.Capture Dotfiles.Rollback Vectors RollbackVectors

/-- What the apply does: lines of the status, and the directories chezmoi
manages, which are there after it. -/
def applies : List (List String × List Path) :=
  [([], []),
   ([" M a"], []),
   ([" M a"], [["a"]]),
   ([" D a"], []),
   ([" D a"], [["a"]]),
   ([" M a", " A a/b"], [["a"]]),
   ([" D a", " D a/b", " D a/b/c"], []),
   ([" M a/b", " M d"], []),
   ([" M a/b", " A a/b/c"], [["a"], ["a", "b"]]),
   (["MM a/b/c", "DA d"], [["a"], ["a", "b"]]),
   (["A  a", "M  a/b", " R d"], []),
   ([" R a", " D d"], []),
   ([" M d", " M d"], []),
   ([" M a/b/c", "", " M a"], []),
   ([" M d", "c"], [])]

def showPath (p : Path) : String := "/".intercalate p

/-- What is saved, each path once, in the order of the names. -/
def saved (h : Home) : String :=
  " ".intercalate (((h.map fun e => s!"{showPath e.1}={showNode e.2}").mergeSort (· ≤ ·)).eraseDups)

/-- The home, the directories after the apply, the status (`;` between its
lines): what is saved, and how many times a path was looked at to save it. -/
def rows : Rows :=
  homes.flatMap fun h => applies.map fun (ls, dirs) =>
    [show_ h, " ".intercalate (dirs.map showPath), ";".intercalate ls] ++
    match capture h dirs ls with
    | none => ["refused", "0"]
    | some s => [saved s, toString s.length]

/-- One line of a status: refused, left out, or the path that is saved. -/
def lines : Rows :=
  let letters := [' ', 'A', 'D', 'M', 'R', '?', 'x']
  let all := letters.flatMap fun a => letters.map fun b => String.ofList [a, b] ++ " d"
  let odd := [" M", " M ", " M  d", " M /d", " M /home/d", "  M d", "M d", " M\td", " Md", " M a b", " M -d", " M *", " M a//b",
    " M d ", " M é", " M a\\b", " A \"d\"", " M .", "d", " ", "M"]
  (all ++ odd).map fun l =>
    [l.replace "\t" "<tab>",
     match parse l.toList with
     | none => "refused"
     | some x => if acts x then showPath x.path else "-"]

end CaptureVectors
