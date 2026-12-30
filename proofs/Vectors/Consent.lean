/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Consent
import Vectors.Shared

/-! Every way a question can be put, and answers to it. -/

namespace ConsentVectors

open Dotfiles.Consent Vectors

def said : Answer → String
  | .typed line => "typed:" ++ String.ofList line
  | .gone => "gone"
  | .gum n => s!"gum:{n}"

def words (s : Setting) : String :=
  " ".intercalate <| [(s.agreed, "agreed"), (s.preview, "preview"), (s.input, "in"), (s.out, "out"),
    (s.err, "err"), (s.unattended, "unattended"), (s.ci, "ci"), (s.quiet, "quiet"), (s.enter, "enter")]
    |>.filterMap fun p => if p.1 then some p.2 else none

def settings : List Setting :=
  bools.flatMap fun agreed => bools.flatMap fun preview => bools.flatMap fun input => bools.flatMap fun out =>
  bools.flatMap fun err => bools.flatMap fun unattended => bools.flatMap fun ci => bools.map fun enter =>
    { agreed, preview, input, out, err, unattended, ci, enter }

def lines : List String :=
  ["", " ", "y", "Y", "yes", "YES", "yEs", " y ", "n", "N", "no", "ye", "yess", "yy", "y n", "-y", "--yes",
   "\\y", "0", "1", "true", "ok", "да", "*", "$(echo y)", "'y'"]

def answers : List Answer :=
  lines.map (fun l => .typed l.toList) ++ [.gone, .gum 0, .gum 1, .gum 2, .gum 124, .gum 130]

def one (s : Setting) (a : Answer) : List String :=
  [words s, said a, toString (status s a), flag (asked s)]

/-- setting, answer, status, whether the question was shown -/
def rows : Rows :=
  (settings.flatMap fun s => [one s (.typed ['y']), one s .gone])
  ++ bools.flatMap fun enter => bools.flatMap fun quiet => answers.map (one { enter, quiet })

end ConsentVectors
