/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Aliases
import Vectors.Shared

/-! What a host chooses, and the categories each of the two layers holds. -/

namespace AliasesVectors

open Dotfiles.Aliases Vectors

def folder : Category → String
  | .diskUsage => "disk-usage"
  | c => ((reprStr c).splitOn ".").getLastD ""

def name : Ecosystem → String
  | .python => "python"
  | .node => "node"
  | .rust => "rust"
  | .network => "network"
  | .legacy => "legacy"

def sets : List Ecosystem → List (List Ecosystem)
  | [] => [[]]
  | e :: es => (sets es).flatMap fun s => [s, e :: s]

def chosen : List (Option (List Ecosystem)) :=
  none :: ((sets [.python, .node, .rust, .network, .legacy]).filter (· ≠ [])).map some

/-- Every set of ecosystems with nothing else chosen, and every other choice
with a few of them. -/
def choices : List Choice :=
  chosen.map (⟨false, ·, true, true⟩) ++
  [none, some [.legacy], some [.python, .network]].flatMap fun e =>
    bools.flatMap fun m => [(true, false), (false, true), (false, false)].map fun (s, v) => ⟨m, e, s, v⟩

/-- profile, ecosystems, buckets system and svn, the core layer, the lazy one -/
def rows : Rows :=
  choices.map fun h =>
    let list (layer : Choice → Category → Bool) :=
      String.intercalate " " ((all.filter (layer h)).map folder)
    [if h.minimal then "minimal" else "standard",
     (h.ecosystems.map fun es => String.intercalate "," (es.map name)).getD "all",
     flag h.system, flag h.svn, list eager, list lazy]

end AliasesVectors
