/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Version
import Vectors.Shared

/-! Pairs of versions, and whether the first is as new as the second. -/

namespace VersionVectors

open Dotfiles.Version Vectors

def some_ : List Version :=
  [0, 1, 9, 10].flatMap fun a => [0, 2, 10].flatMap fun b => [0, 8, 577].map fun c => ⟨a, b, c⟩

def text (v : Version) : String := s!"{v.major}.{v.minor}.{v.patch}"

def rows : Rows := some_.flatMap fun a => some_.map fun b => [text a, text b, flag (ge a b)]

end VersionVectors
