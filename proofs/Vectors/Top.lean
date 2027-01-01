/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Top
import Vectors.Shared

/-! Each word of `dot top`, with no program, an old one and a new one. -/

namespace TopVectors

open Dotfiles.Top Vectors

def name : Answer → String
  | .program => "program"
  | .install => "install"
  | .card => "card"
  | .unknown => "unknown"

def programs : List (String × Program) :=
  [ ("none", none)
  , ("knows nothing", some [])
  , ("knows record", some ["record"])
  , ("knows record report clean", some ["record", "report", "clean"]) ]

/-- the program, the word, what happens -/
def rows : Rows :=
  programs.flatMap fun (label, p) =>
    ["", "record", "report", "clean"].map fun word => [label, word, name (answer p word)]

end TopVectors
