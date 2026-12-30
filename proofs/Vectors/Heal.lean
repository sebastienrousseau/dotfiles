/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Heal
import Vectors.Shared

/-! What `dot doctor fix` mends and says. -/

namespace HealVectors
open Dotfiles.Heal Vectors

def thing : Char → Repair
  | 'w' => ⟨.broken, true, true⟩
  | 'x' => ⟨.broken, false, true⟩
  | 'd' => ⟨.broken, true, false⟩
  | 'u' => ⟨.unknown, true, true⟩
  | 's' => ⟨.yours, true, true⟩
  | 'W' => ⟨.wanted, true, true⟩
  | 'X' => ⟨.wanted, false, true⟩
  | _ => ⟨.fine, true, true⟩

/-- A tool that is missing, mise's tools, the drift, a broken link, a missing
file, a missing folder; f is fine, w can be mended, x cannot, u is unknown,
s changed in the source only, d is declined, W and X are wanted, and work or
not. One apply writes the drifted files and the missing one, so a w for the
file goes with no w or x for the drift. -/
def homes : List String :=
  ["ffffff", "wfffff", "xfffff", "fWffff", "fXffff", "ffwfff", "ffxfff", "ffufff", "ffsfff", "fffwff", "fffxff", "fffdff",
   "ffffwf", "ffffxf", "fffffw", "fffffx", "wffwww", "wfwwxw", "xfxxxx", "ffuwfw", "xfsfff", "ffwdfx", "fXfffw", "ffsfww"]

def words : Words → String
  | .healthy => "healthy" | .preview => "preview" | .done => "done" | .noFix => "no fix" | .silent => "nothing"

/-- a preview, the home; what of it is fine afterwards, how many "Would"s, the
three counts, what is said, the status -/
def rows : Rows :=
  bools.flatMap fun dry => (homes.filter fun h => !dry || !h.toList.contains 'd').map fun h =>
    let l := h.toList.map thing
    let r := report dry l
    let left := String.ofList (h.toList.map fun c => if repair dry (thing c) = .fixed then 'f' else c)
    [flag dry, h, left, toString (l.countP fun t => repair dry t = .said), toString r.issues, toString r.fixes, toString r.failed,
      words r.words, toString (status r)]

end HealVectors
