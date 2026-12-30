/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Fonts
import Vectors.Shared

/-! Which fonts are there after an install. -/

namespace FontsVectors
open Dotfiles.Fonts Vectors

def folder : Folder → String | .none => "none" | .old => "old" | .new => "new"

def font (before : Folder) (name how : String) : Font := ⟨name.toList, before, how ≠ "lost", how = "good"⟩

/-- how each of the three fonts goes: good, lost on the way, or torn when
it is unpacked; a word of the list may be no name -/
def lists : List (List (String × String)) :=
  let three := fun a b c => [("JetBrainsMono", a), ("FiraCode", b), ("Iosevka", c)]
  [three "good" "good" "good", three "lost" "good" "good", three "good" "torn" "good", three "good" "good" "lost",
   three "lost" "torn" "lost", [("3270", "torn")], [("iA-Writer", "good")]] ++
  ["../x", "--force", "a/b", "a.b", "a_b", "$HOME", "*", "-", "é"].map fun w => [("FiraCode", "good"), (w, "good")]

/-- the system, whether an older font is there, the names and how each goes;
what each folder then holds (on a Mac what Homebrew installed), which were
unpacked, the status -/
def rows : Rows :=
  ["linux", "mac"].flatMap fun system => [Folder.none, .old].flatMap fun before =>
    (lists.filter fun l => system = "linux" || l.all (·.2 ≠ "torn")).map fun l =>
      let fonts := l.map fun (n, how) => font before n how
      let r := install fonts
      let given := if system = "linux" then unpacked fonts else []
      [system, folder before, " ".intercalate (l.map (·.1)), " ".intercalate (l.map (·.2)),
        " ".intercalate (r.1.map fun x => folder x.2), " ".intercalate (given.map fun f => String.ofList f.name), toString r.2]

end FontsVectors
