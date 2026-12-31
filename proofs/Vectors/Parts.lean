/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Parts
import Vectors.Shared

/-! Sets of parts, alone and as each command can meet them. -/

namespace PartsVectors

open Dotfiles.Parts Vectors

def name : Part → String
  | .ok => "ok"
  | .warn => "warn"
  | .fail => "fail"
  | .unknown => "unknown"

def words (ps : List Part) : String := " ".intercalate (ps.map name)

/-- parts, whether that is a success -/
def rows : Rows :=
  (upTo [.ok, .warn, .fail, .unknown] 3).eraseDups.map fun ps => [words ps, flag (success false ps)]

/-- A command, whether it is strict, and what each of its parts can be. -/
def commands : List (String × Bool × List (List Part)) :=
  let okFail := [Part.ok, .fail]
  let okUnknown := [Part.ok, .unknown]
  let judged := [Part.ok, .fail, .unknown]
  [ ("agent status", false, [okFail, okUnknown])
  , ("agent check", false, [judged, okFail])
  , ("agent card check", false, [okUnknown, [.ok, .warn]])
  , ("agent card check --strict", true, [okUnknown, [.ok, .warn]])
  , ("ai check", false, [[.ok, .warn, .unknown], [.ok, .warn, .fail]])
  , ("cli hook status", false, [okUnknown, okUnknown])
  , ("config status", false, [[.ok, .warn, .unknown]])
  , ("config check --check", false, [judged, judged])
  , ("fleet status", false, [[.ok, .warn, .unknown]])
  , ("mcp check", false, [judged, okUnknown, okUnknown])
  , ("secret check", false, [okUnknown, okFail, judged])
  , ("system icloud status", false, [okUnknown, [.ok, .warn, .fail], [.ok, .warn, .fail]]) ]

/-- One of each, in every combination. -/
def product : List (List Part) → List (List Part)
  | [] => [[]]
  | choices :: rest => choices.flatMap fun p => (product rest).map (p :: ·)

/-- command, its parts, whether it ends with 0 -/
def real : Rows :=
  commands.flatMap fun (command, strict, choices) =>
    (product choices).map fun ps => [command, words ps, flag (success strict ps)]

/-- the names in the file, the parts that are on -/
def switches : Rows :=
  (upTo ["ai", "cli", "fleet"] 3).eraseDups.map fun off =>
    [" ".intercalate off, " ".intercalate (on off ["ai", "cli", "config", "fleet", "ui"])]

end PartsVectors
