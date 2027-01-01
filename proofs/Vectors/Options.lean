/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Options
import Vectors.Shared

/-! Each option with an effect of its own, and a phrase that shows it. -/

namespace OptionsVectors
open Dotfiles.Options Vectors

/-- the command, its words, the option, what is given, the phrase; whether it
is there with the option, and without -/
def rows : Rows :=
  cases.map fun c =>
    [c.command, " ".intercalate c.words, " ".intercalate c.option, ", ".intercalate c.given, c.shows, "yes", "no"]

end OptionsVectors
