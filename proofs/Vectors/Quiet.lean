/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Quiet
import Vectors.Shared

/-! Every kind of exit status, with output that a shell could mangle. -/

namespace QuietVectors

open Dotfiles.Quiet Vectors

/-- status, output; status given back, what is shown -/
def rows : Rows :=
  [0, 1, 2, 9, 64, 126, 127, 130, 143, 255].flatMap fun s =>
    ["", "x", "one\\ntwo\\n", " blanks ", "-n", "%s $(x) *"].map fun o =>
      let r := run s o.toList
      [toString s, o, toString r.1, String.ofList r.2]

end QuietVectors
