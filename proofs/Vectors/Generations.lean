/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## Generations: their order, pruning, and rollbacks of small homes -/

namespace GenerationVectors
open Dotfiles.Generations Vectors

/-- What the folder holds. -/
def folders : List (List Gen) :=
  let g := fun name seq => (⟨name, seq, none⟩ : Gen)
  [[],
   [g "backup_20260101_000000_pre_apply" 1, g "backup_20260102_000000_pre_apply" 2,
    g "backup_20260103_000000_pre_rollback" 3, g "backup_20260104_000000_pre_apply" 4],
   -- A clock that went back, and names of older versions.
   [g "backup_20260105_000000_pre_apply" 1, g "backup_20250101_000000_pre_apply" 2, g "backup-20240101-000000" 0,
    g "backup_20240202_000000" 0, g "backup_20240202_000000_x" 0, g "backup-20270101" 0],
   [g "backup-1" 0, g "backup_1" 0, g "backup_10" 10, g "backup_9" 9, g "backup_2" 9]]

def names (gs : List Gen) : String := " ".intercalate (gs.map (·.name))
def show_ (gs : List Gen) : String :=
  " ".intercalate (gs.map fun g => s!"{g.name}:{g.seq}:{g.undone.getD "-"}")

/-- The folder, the limit and what is needed: the list, and what stays. -/
def pruned : Rows :=
  folders.flatMap fun gs => ([] :: gs.map fun g => [g.name]).flatMap fun needed => [1, 2, 10].map fun limit =>
    [show_ gs, toString limit, " ".intercalate needed, names (sorted gs), names (keep limit needed 0 (sorted gs))]

/-- Rolling back `n` times, each time to the default: the marks after it, in
the order of the list, and the next default. -/
def settled : Rows :=
  folders.flatMap fun gs => (List.range 4).map fun n =>
    let step := fun l => match next l with
      | some g => settle g.name "backup_9_pre_rollback" false l
      | none => l
    let l := Nat.repeat step n (sorted gs)
    [show_ gs, toString n, show_ l, ((next l).map (·.name)).getD "-"]

end GenerationVectors

namespace RollbackVectors
open Dotfiles.Rollback Vectors

/-- Homes over the paths `a`, `a/b`, `a/b/c` and `d`, in which what is above
something is a directory. -/
def homes : List Home :=
  [[],
   [(["a"], .dir 755), (["a", "b"], .file 644 1), (["d"], .file 600 2)],
   [(["a"], .dir 700), (["a", "b"], .dir 755), (["a", "b", "c"], .file 755 3), (["d"], .link 1)],
   [(["a"], .file 644 4)],
   [(["a"], .link 2), (["d"], .dir 755)],
   [(["a"], .dir 755), (["a", "b"], .link 3), (["d"], .file 644 2)],
   [(["a"], .dir 755), (["a", "b"], .dir 700), (["d"], .file 600 5)]]

def paths : List Path := [["a"], ["a", "b"], ["a", "b", "c"], ["d"]]

/-- What a generation of these paths holds. -/
def saves (h : Home) (ps : List Path) : Home := ps.map fun p => (p, get h p)

def showNode : Node → String
  | .absent => "absent"
  | .file m c => s!"file:{m}:{c}"
  | .link t => s!"link:{t}"
  | .dir m => s!"dir:{m}"

def show_ (h : Home) : String := " ".intercalate (paths.map fun p => "/".intercalate p ++ "=" ++ showNode (get h p))

/-- The home when it was saved, which paths were, the home before the
rollback: the home after it, and whether it succeeds. -/
def rows : Rows :=
  homes.flatMap fun old => [paths, [["a"], ["d"]], [["a", "b"], ["a", "b", "c"]]].flatMap fun ps => homes.map fun new =>
    let (h, ok) := rollback (saves old ps) new
    [show_ old, " ".intercalate (ps.map ("/".intercalate ·)), show_ new, show_ h, if ok then "0" else "1"]

end RollbackVectors
