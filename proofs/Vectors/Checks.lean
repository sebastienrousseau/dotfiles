/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Checks
import Vectors.Shared

/-! Sets of results, and the score and the exit status that come of them. -/

namespace ChecksVectors

open Dotfiles.Checks Vectors

def name : Result → String
  | .pass => "pass"
  | .warn => "warn"
  | .fail => "fail"

/-- results, score of `dot doctor status`, exit status of both -/
def rows : Rows :=
  ((upTo [.pass, .warn, .fail] 4).filter (· ≠ [])).eraseDups.map fun rs =>
    [String.intercalate " " (rs.map name), toString (score rs), toString (exit rs)]

/-- points as `given/most`, score, grade -/
def points : Rows :=
  (((upTo [(0, 5), (3, 5), (5, 5), (10, 10), (0, 10)] 3).filter (· ≠ [])).eraseDups.map fun ps =>
    [String.intercalate " " (ps.map fun p => s!"{p.1}/{p.2}"), toString (security ps), grade (security ps)])
  ++ (List.range 101).map fun n => [s!"{n}/100", toString (security [(n, 100)]), grade n]

end ChecksVectors
