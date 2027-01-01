/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## A tool on PATH and in three of the known folders, in every state -/

namespace FindVectors
open Dotfiles.Find Vectors

def letter : Place → String
  | .nothing => "-"
  | .dead => "dead"
  | .plain => "plain"
  | .runs => "runs"

def says : Answer → String
  | .onPath _ => "path"
  | .known i => s!"known {i}"
  | .repair i => s!"repair {i}"
  | .missing => "missing"

def all : List Place := [.nothing, .dead, .plain, .runs]

def rows : Rows :=
  all.flatMap fun p => all.flatMap fun a => all.flatMap fun b => all.map fun c =>
    [letter p, letter a, letter b, letter c, says (find [p] [a, b, c])]

end FindVectors
