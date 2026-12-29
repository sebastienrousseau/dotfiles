/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-! How the vectors write what the models answer. -/

namespace Vectors

abbrev Rows := List (List String)

def opt : Option Nat → String
  | some n => toString n
  | none => "never"

def flag (b : Bool) : String := if b then "yes" else "no"

def bools : List Bool := [true, false]

/-- Every list of up to `n` of these. -/
def upTo {α : Type} (l : List α) : Nat → List (List α)
  | 0 => [[]]
  | n + 1 => [] :: l.flatMap fun x => (upTo l n).map (x :: ·)

end Vectors
