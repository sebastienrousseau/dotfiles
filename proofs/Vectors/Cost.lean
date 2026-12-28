/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Cost
import Vectors.Dispatch

/-! Every spelling, and near misses, with the passes it takes to find it. -/

namespace CostVectors

open Dotfiles.Dispatch Dotfiles.Cost DispatchVectors

/-- words, passes over the table -/
def rows : List (List String) :=
  (spellings.flatMap fun ws => [ws, misspelt ws, ws ++ ["zz", "--x"]]).eraseDups.map fun ws =>
    [" ".intercalate ws, toString (resolvePasses real ws)]

end CostVectors
