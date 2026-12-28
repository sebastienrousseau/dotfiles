/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## Downloads: every combination in which at most three things go wrong -/

namespace DownloadVectors
open Dotfiles.Download Vectors

def combos : Nat → List (List Bool)
  | 0 => [[]]
  | n + 1 => (combos n).flatMap fun l => [true :: l, false :: l]

def few (l : List Bool) : Bool := l.count false ≤ 3

def b (l : List Bool) (i : Nat) : Bool := l.getD i false

def left : Left → String
  | .before => "before"
  | .nothing => "nothing"
  | .new => "new"

def row (kind : String) (cells : List String) (r : Result) : List String :=
  [kind, " ".intercalate cells, toString r.status, left r.left]

def scripts : Rows := ((combos 6).filter few).map fun l =>
  row "script" (l.map flag) (script ⟨b l 0, b l 1, b l 2, b l 3, b l 4, b l 5⟩)

def assets : Rows := ((combos 7).filter few).flatMap fun l => [0, 1, 2].map fun n =>
  row "asset" (l.map flag ++ [toString n]) (asset ⟨b l 0, b l 1, b l 2, b l 3, n, b l 4, b l 5, b l 6⟩)

def signeds : Rows := ((combos 7).filter few).map fun l =>
  row "signed" (l.map flag) (signed ⟨b l 0, b l 1, b l 2, b l 3, b l 4, b l 5, b l 6⟩)

def rows : Rows := scripts ++ assets ++ signeds

def installer : Rows :=
  ((combos 6).map fun l =>
    ["chezmoi", " ".intercalate (l.map flag), flag (bootstrap ⟨b l 0, b l 1, b l 2, b l 3, b l 4, b l 5⟩)]) ++
  ((combos 6).map fun l =>
    ["source", " ".intercalate (l.map flag), flag (clone ⟨b l 0, b l 1, b l 2, b l 3, b l 4, b l 5⟩)])

end DownloadVectors
