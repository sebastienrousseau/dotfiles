/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## What help and completions list -/

namespace ListingVectors
open Dotfiles Dotfiles.Dispatch Dotfiles.Listing

def rows : List (List String) :=
  let (listed, hidden) := helpAll real
  listed.map (["help", ·]) ++ [["planned", toString hidden]] ++
    ("" :: "help" :: "theme wallpaper set" :: (offered real).filter (children real · ≠ [])).map fun path =>
      ["offer", path, " ".intercalate (children real path)]

end ListingVectors
