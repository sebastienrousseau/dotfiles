/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Merge
import Vectors.Shared

/-! Settings, a patch, and the two together. -/

namespace MergeVectors

open Dotfiles.Merge Vectors

mutual
def json : Json → String
  | .leaf t => t
  | .object f => "{" ++ fields f ++ "}"
def fields : Fields → String
  | .nil => ""
  | .cons k v .nil => s!"\"{k}\": {json v}"
  | .cons k v rest => s!"\"{k}\": {json v}, {fields rest}"
end

def of (l : List (String × Json)) : Fields := l.foldr (fun f r => .cons f.1 f.2 r) .nil

def values : List (Option Json) :=
  [none, some (.leaf "1"), some (.object .nil), some (.object (of [("x", .leaf "2")])),
   some (.object (of [("y", .leaf "\"t\""), ("x", .object (of [("z", .leaf "null")]))]))]

def objects : List Fields :=
  values.flatMap fun a => values.map fun b =>
    of ((a.map (("a", ·))).toList ++ (b.map (("b", ·))).toList)

/-- settings, patch, result, keys looked at -/
def rows : Rows :=
  objects.flatMap fun t => objects.map fun p =>
    [json (.object t), json (.object p), json (.object (merge t p)), toString (steps t p)]

end MergeVectors
