/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## What a home gets with no flag, each alone, all but each, and all -/

namespace EffectsVectors
open Dotfiles.Effects Vectors

def name : System → String
  | .linux => "linux"
  | .darwin => "darwin"

def shown (system : System) (on : String → Bool) : String :=
  ", ".intercalate ((effects.filter (gets system on)).map (·.what))

def hosts : List (String × (String → Bool)) :=
  let flags := Dotfiles.Table.flags.map (·.1)
  [("none", fun _ => false), ("all", fun _ => true)]
    ++ flags.map (fun f => (s!"only {f}", (· == f)))
    ++ flags.map (fun f => (s!"all but {f}", (· != f)))

/-- system, the flags that are on, and what comes with them -/
def rows : Rows :=
  [System.linux, .darwin].flatMap fun system => hosts.map fun (what, on) =>
    [name system, what, shown system on]

end EffectsVectors
