/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Reads
import Vectors.Shared

/-! Each reading command where all is there, where only its needs are, where
one of them is missing, and with an option that does not exist. -/

namespace ReadsVectors
open Dotfiles.Reads Vectors

/-- What the home of the test cannot have: a machine without one fault, and a
report that was signed. Three commands are only seen to fail there. -/
def absent : List Need := [.noFault, .signedReport]

/-- The words that are there, with a space between. -/
def say (words : List String) : String := " ".intercalate (words.filter (· != ""))

/-- the command, its words, what is there; whether every file is as it was,
and whether the command succeeds -/
def rows : Rows :=
  contracts.flatMap fun c =>
    let row (words there : String) (world : Need → Bool) (known : Bool) : List String :=
      let ok := succeeds c world known
      [c.command, words, there, flag !(ok && c.keepsList), flag ok]
    let able := c.needs.filter fun n => !absent.contains n
    [row c.words "all" (!absent.contains ·) true,
     row c.words (say ["only", ", ".intercalate (able.map Need.name)]) able.contains true] ++
    (able.map fun n => row c.words ("no " ++ n.name) (fun m => m != n && !absent.contains m) true) ++
    [row (say [c.words, "--no-such-option"]) "all" (!absent.contains ·) false]

end ReadsVectors
