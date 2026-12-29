/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Cert
import Vectors.Shared

/-! Every state in which a certificate can be asked for or removed. -/

namespace CertVectors

open Dotfiles.Cert Vectors

def worlds : List World :=
  bools.flatMap fun url => bools.flatMap fun step => bools.flatMap fun caKey => bools.flatMap fun key =>
  bools.flatMap fun cert => bools.map fun works => { url, step, caKey, key, cert, works }

def words (w : World) : String :=
  " ".intercalate <| [(w.url, "url"), (w.step, "step"), (w.caKey, "ca-key"), (w.key, "key"), (w.cert, "cert"),
    (w.works, "works")].filterMap fun p => if p.1 then some p.2 else none

def who : Signer → String
  | .step => "step"
  | .local => "local"
  | _ => "none"

/-- state, success of `new`, who signed, success of `remove`, whether the CA was asked -/
def rows : Rows :=
  worlds.map fun w => [words w, flag (issued w), who (signedBy w), flag (removed w), flag (asked w)]

end CertVectors
