/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Flags
import Vectors.Shared

/-! Every flag, what a host says of it, and its value. -/

namespace FlagsVectors

open Dotfiles.Flags Vectors

/-- what every flag is set to on the host, flag, value -/
def rows : Rows :=
  [none, some true, some false].flatMap fun said => Dotfiles.Table.flags.map fun f =>
    [(said.map flag).getD "-", f.1, ((value (fun _ => said) f.1).map flag).getD "none"]

end FlagsVectors
