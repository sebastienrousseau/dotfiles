/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Dispatch

/-!
# What it costs to find a command

`_dot_resolve` of `lib/dot/names.sh` looks at the table as one text. A pass
is one search through it, by a pattern or a regular expression. The bounds
are for every table: what a new command adds is a longer text, not another
pass. How long a pass takes is measured (`make bench`), not proved.
-/

namespace Dotfiles.Cost

open Dotfiles.Dispatch
open Dotfiles.Table (Row)

/-- `_dot_record`: a key of another shape is not looked up. -/
def recordPasses (key : String) : Nat := if keyOk key then 1 else 0

/-- `_dot_longest`: whether the words so far start a key, then its record. -/
def longestPasses (l : List Row) : Nat → String → List String → Nat
  | 0, _, _ => 0
  | _, _, [] => 0
  | fuel + 1, key, w :: ws =>
    let key := join key w
    if someKey l key then 1 + recordPasses key + longestPasses l fuel key ws else 1

/-- `_dot_built`. -/
def builtPasses (t : Tables) (ws : List String) : Nat :=
  let c := longest t.commands ws
  longestPasses t.commands 6 "" ws +
    (if 0 < c.2 then recordPasses (joined (ws.take c.2)) else 0) + longestPasses t.runs 6 "" ws

/-- `_dot_resolve`. -/
def resolvePasses (t : Tables) (ws : List String) : Nat :=
  let d := word ws 0
  let dom := record t.domains d
  let bare := (dom.map (·.b)).getD ""
  recordPasses d + builtPasses t ws +
    if 0 < (built t ws).used then 0
    else if noVerb (word ws 1) then
      if bare ≠ "" then 0 else builtPasses t [d, (dom.map (·.a)).getD ""]
    else
      let o := join d (word ws 1)
      recordPasses o + match record t.objects o with
        | some r => if noVerb (word ws 2) then builtPasses t [d, word ws 1, r.a] else 0
        | none => if bare ≠ "" then 1 else 0

theorem recordPasses_le (key : String) : recordPasses key ≤ 1 := by
  unfold recordPasses; split <;> omega

theorem longestPasses_le (l : List Row) (fuel : Nat) (key : String) (ws : List String) :
    longestPasses l fuel key ws ≤ 2 * fuel ∧ longestPasses l fuel key ws ≤ 2 * ws.length := by
  induction fuel generalizing key ws with
  | zero => simp [longestPasses]
  | succ n ih =>
    cases ws with
    | nil => simp [longestPasses]
    | cons w ws =>
      have := ih (join key w) ws
      have := recordPasses_le (join key w)
      simp only [longestPasses, List.length_cons]
      split <;> omega

theorem builtPasses_le (t : Tables) (ws : List String) :
    builtPasses t ws ≤ 25 ∧ builtPasses t ws ≤ 4 * ws.length + 1 := by
  have a := longestPasses_le t.commands 6 "" ws
  have b := longestPasses_le t.runs 6 "" ws
  have c := recordPasses_le (joined (ws.take (longest t.commands ws).2))
  simp only [builtPasses]
  split <;> omega

/-- **A command is found in at most 40 passes over the table**, however many
commands there are, and however many words follow. -/
theorem resolve_is_bounded (t : Tables) (ws : List String) : resolvePasses t ws ≤ 40 := by
  simp only [resolvePasses]
  generalize ((record t.domains (word ws 0)).map (·.a)).getD "" = verb
  generalize ((record t.domains (word ws 0)).map (·.b)).getD "" = bare
  have h1 := recordPasses_le (word ws 0)
  have h2 := (builtPasses_le t ws).1
  have h3 := (builtPasses_le t [word ws 0, verb]).2
  have h4 := recordPasses_le (join (word ws 0) (word ws 1))
  simp only [List.length_cons, List.length_nil] at h3
  split
  · omega
  · split
    · split <;> omega
    · cases record t.objects (join (word ws 0) (word ws 1)) with
      | none => dsimp only; split <;> omega
      | some r =>
        have h5 := (builtPasses_le t [word ws 0, word ws 1, r.a]).2
        simp only [List.length_cons, List.length_nil] at h5
        dsimp only; split <;> omega

end Dotfiles.Cost
