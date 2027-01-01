/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Scenes
import Vectors.Shared

/-! Lines that somebody types, and how each ends. -/

namespace ScenesVectors
open Dotfiles.Scenes Vectors

/-- the command, its words, what is given; the status, what is said, what
changes; the rows of the matrix -/
def rows : Rows :=
  scenes.map fun s => [s.command, s.words, s.given, toString s.status, s.says,
    if s.changes == "" then "nothing" else s.changes, " ;; ".intercalate s.rows]

end ScenesVectors
