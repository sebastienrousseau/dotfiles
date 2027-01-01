/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.DryRuns
import Vectors.Shared

/-! Each command that has a dry run, and what the preview leaves. -/

namespace DryRunsVectors
open Dotfiles.DryRuns Vectors

/-- the command, its words, what is given, the yes, a phrase; whether the
preview succeeds, whether the phrase is there, what it leaves, and whether the
real run changes something in the same home -/
def rows : Rows :=
  cases.map fun c =>
    [c.command, " ".intercalate c.words, ", ".intercalate c.given, " ".intercalate c.agreed, c.shows,
     "yes", "yes", ", ".intercalate c.leaves, "yes"]

end DryRunsVectors
