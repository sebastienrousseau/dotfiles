/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Whole
import Vectors.Shared

/-! What is under a file's name after a run, and what a backup holds. -/

namespace WholeVectors
open Dotfiles.Whole Vectors

def runs : List (String × Run) := [("killed", .killed), ("fails", .failed), ("empty", .empty), ("writes", .wrote 3)]
def content : Option Nat → String
  | none => "none"
  | some 1 => "old"
  | some 2 => "late"
  | some _ => "new"
def says : Says → String | .written => "0" | .notWritten => "1" | .there => "2"

/-- replace, the file before, one that comes late, how the command ends; the
file after, whether a part is left, whether the command ran, the status -/
def writes : Rows :=
  bools.flatMap fun r => [none, some 1].flatMap fun b => [none, some 2].flatMap fun l => runs.map fun (name, run) =>
    let w := write r b l run
    [flag r, content b, content l, name, content w.file, flag w.part, flag w.ran, if run = .killed && w.ran then "killed" else says w.says]

/-- the command, the file before, how the work ends; the file after and
whether the command fails -/
def commands : Rows :=
  bools.flatMap fun backup => [none, some 1].flatMap fun b => (if backup then runs else runs.filter (·.1 ≠ "empty")).map fun (name, run) =>
    let w := write false b none run
    [if backup then "backup" else "snapshot", content b, name, content w.file, flag (fails backup w.says)]

def words (s : String) : Path := (s.splitOn "/").filter (· ≠ "")

def files : List String :=
  ["home/u/a", "home/u/.cache/c", "home/u/.cachet", "home/u/.local/share/Trash/t", "home/u/.backups/old", "home/u/.backups2/x",
   "home/u/w [1]*/b", "home/u/w 1/b"]

/-- the folder saved, where backups are kept; the files in it -/
def backups : Rows :=
  [("home/u", "home/u/.backups"), ("home/u", "disk"), ("home/u", "home"), ("home/u", "home/u/w [1]*"), ("home/u", "home/u/.cache"),
   ("home/u", "home/u"), ("home/u/w [1]*", "home/u/.backups"), ("home", "home/u/.backups"), ("home/u/.backups", "home/u")].map
    fun (src, dir) => [src, dir, ";".intercalate (files.filter fun f => holds ["home", "u"] (words src) (words dir) (words f))]

/-- which tar, its status; whether the backup is kept -/
def tars : Rows := bools.flatMap fun g => [0, 1, 2, 64].map fun n => [if g then "gnu" else "bsd", toString n, flag (whole g n)]

end WholeVectors
