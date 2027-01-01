/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Forms
import Vectors.Shared

/-! Each form of each reading command, and what it answers. -/

namespace FormsVectors
open Dotfiles.Forms Vectors

/-- the command, its words, what is given, a phrase; whether it succeeds, the
kind of answer, whether the phrase is there, whether the command says something
else without its options, what it writes, and the rows that it stands for -/
def rows : Rows :=
  forms.map fun f =>
    [f.command, " ".intercalate f.words, f.given, f.shows, flag f.ok, f.answer.name, "yes",
     if f.words.any isOption then flag !f.usual else "-", ", ".intercalate f.writes, "; ".intercalate f.stands]

end FormsVectors
