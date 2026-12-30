/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Restore
import Vectors.Shared

/-! ## Source trees with work in them, and a commit to go back to -/

namespace RestoreVectors
open Dotfiles.Restore Vectors

/-- The files of the commit that is restored. -/
def theirs : List Path := [["a"], ["b", "c"], ["with space", "d"]]

def paths : List Path :=
  [["a"], ["a", "x"], ["a", "x", "y"], ["a.txt"], ["b"], ["b", "c"], ["b", "c", "z"], ["b", "d"], ["bc"],
   ["with space"], ["with space", "d"], ["with"], ["*"], ["-a"]]

def kinds : List (String × Kind) :=
  [("committed", .committed), ("marked", .marked), ("changed", .changed), ("staged", .changed), ("deleted", .deleted),
   ("untracked", .untracked), ("ignored", .untracked), ("hidden", .hidden), ("skipped", .hidden)]

/-- Two files at once: the word for the test, and the file. -/
def two : List (List (String × File)) :=
  let f := fun w k p => (w, (⟨k, p⟩ : File))
  [[f "changed" .changed ["a"], f "untracked" .untracked ["b"]],
   [f "changed" .changed ["a"], f "untracked" .untracked ["b", "d"]],
   [f "changed" .changed ["a"], f "hidden" .hidden ["z"]],
   [f "changed" .changed ["z"], f "hidden" .hidden ["a"]],
   [f "deleted" .deleted ["a"], f "marked" .marked ["z"]],
   [f "deleted" .deleted ["a"], f "hidden" .hidden ["z"]],
   [f "marked" .marked ["b", "c"], f "ignored" .untracked ["with"]],
   [f "untracked" .untracked ["a"], f "untracked" .untracked ["b"]],
   [f "untracked" .untracked ["b"], f "hidden" .hidden ["a"]]]

def showPath (p : Path) : String := "/".intercalate p

/-- Where the work in a file is after it: still there, in the stash, or gone,
as committed or never there. -/
def fate (r : Repo) (stash : List Path) (f : File) : String :=
  if f.kind = .deleted then "gone"
  else if !replaced id r.theirs f.path then "there"
  else if f.path ∈ stash then "stash"
  else "gone"

def row (trouble : String) (fs : List (String × File)) (r : Repo) : List String :=
  [trouble, ";".intercalate (fs.map fun f => f.1 ++ ":" ++ showPath f.2.path)] ++
  match keep (if trouble = "any-case" then anyCase else exactly) r with
  | .noAnswer => ["no-answer", ""]
  | .inTheWay p => ["in-the-way:" ++ showPath p, ""]
  | .unsaved => ["unsaved", ""]
  | .go stash => ["go", " ".intercalate (r.files.map (fate r stash))]

/-- Names for a disk where `A` and `a` are one. -/
def cased : List Path :=
  [["A"], ["a"], ["A", "x"], ["A.txt"], ["B"], ["B", "C"], ["b", "C", "z"], ["b", "D"], ["With Space"], ["z"], ["Z", "y"],
   ["é"], ["É", "x"], ["b", "é"], ["b", "é", "x"], ["z", "é"], ["b", "ç"], ["with", "é"], ["K"], ["aé"]]

/-- `first_clash` by itself: the files of REF, a file here, and how names are
compared. -/
def names : Rows :=
  let theirss : List (List Path) := [[["a"], ["b", "c"]], [["é"]], [["b", "É", "c"]], [["Z", "Y", "é"], ["q"]], [["Straße"]], [["A", "B", "C"]], []]
  theirss.flatMap fun ts => (cased ++ [["b", "x"], ["z", "y"], ["z", "x"], ["strasse"], ["a", "b", "c", "d"], ["a", "b"]]).flatMap fun p =>
    [("", exactly), ("any-case", anyCase)].map fun (w, fold) =>
      [w, ";".intercalate (ts.map showPath), showPath p, if clash fold ts p then "clash" else "free"]

def rows : Rows :=
  let sets := [] :: (kinds.flatMap fun k => paths.map fun p => [(k.1, (⟨k.2, p⟩ : File))]) ++ two
  (sets.map fun fs => row "" fs ⟨fs.map (·.2), theirs, true, true⟩) ++
  (cased.flatMap fun p => [("untracked", Kind.untracked), ("hidden", .hidden)].map fun (w, k) =>
    row "any-case" [(w, ⟨k, p⟩)] ⟨[⟨k, p⟩], theirs, true, true⟩) ++
  [("broken-index", false, true), ("no-stash", true, false)].flatMap fun (w, answers, saves) =>
    [[("changed", (⟨.changed, ["a"]⟩ : File))], [("untracked", ⟨.untracked, ["b"]⟩)], [("changed", ⟨.changed, ["z"]⟩)]].map fun fs =>
      row w fs ⟨fs.map (·.2), theirs, answers, saves⟩

end RestoreVectors
