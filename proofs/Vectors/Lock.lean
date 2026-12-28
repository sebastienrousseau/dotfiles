/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## What a run finds at a lock, and what it answers -/

namespace LockVectors
open Dotfiles.Lock Vectors

/-- The run itself is 0, 1 is running and 2 has ended. -/
def alive (p : Nat) : Bool := p < 2

def name (p : Nat) : String := ["me", "live", "dead"].getD p "?"

def showLink : Option Nat → String
  | some p => name p
  | none => "none"

/-- The link and the renamed links, before and after, and the answer. -/
def rows : Rows :=
  [none, some 1, some 2].flatMap fun link => (upTo [1, 2] 3).eraseDups.map fun moved =>
    let (answer, after) := lockLink alive 0 3 ⟨link, moved⟩
    [showLink link, " ".intercalate (moved.map name), if answer = .taken then "taken" else "busy",
      showLink after.link, " ".intercalate (after.moved.map name)]

end LockVectors
