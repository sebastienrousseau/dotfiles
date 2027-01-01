/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What a report of several parts adds up to

Every `check`, `verify` and `status` command of `dot` looks at one or more
things and ends with one exit status. `dot_parts_ok` of `lib/dot/parts.sh` is
that decision; the commands that count for themselves answer the same.
-/

namespace Dotfiles.Parts

/-- What one part of a check came to. -/
inductive Part
  /-- good -/
  | ok
  /-- worth knowing, and no fault: something optional is off -/
  | warn
  /-- a fault -/
  | fail
  /-- no answer: a tool is missing or stopped, a file cannot be read -/
  | unknown
  deriving DecidableEq, Repr

/-- `--strict` counts a warning as a fault. -/
def good (strict : Bool) : Part → Bool
  | .ok => true
  | .warn => !strict
  | .fail => false
  | .unknown => false

/-- Whether the command ends with 0. -/
def success (strict : Bool) (parts : List Part) : Bool :=
  !parts.isEmpty && parts.all (good strict)

/-- **0 says that every part was looked at and is good or a warning**, and
that there was a part. -/
theorem success_means_each_part_is_good (parts : List Part) :
    success false parts = true ↔ parts ≠ [] ∧ ∀ p ∈ parts, p = .ok ∨ p = .warn := by
  have e : ∀ p : Part, good false p = true ↔ p = .ok ∨ p = .warn := by intro p; cases p <;> decide
  simp [success, e]

/-- **A failed part is never reported as a success**, whatever the others are. -/
theorem a_failed_part_is_no_success (strict : Bool) (parts : List Part) (h : .fail ∈ parts) :
    success strict parts = false := by
  simp only [success, Bool.and_eq_false_iff, List.all_eq_false]
  exact .inr ⟨_, h, by simp [good]⟩

/-- **A part that gave no answer is never reported as a success.** -/
theorem an_unanswered_part_is_no_success (strict : Bool) (parts : List Part) (h : .unknown ∈ parts) :
    success strict parts = false := by
  simp only [success, Bool.and_eq_false_iff, List.all_eq_false]
  exact .inr ⟨_, h, by simp [good]⟩

/-- **Looking at nothing is no success.** -/
theorem nothing_looked_at_is_no_success (strict : Bool) : success strict [] = false := rfl

/-- **The order of the parts does not matter.** -/
theorem order_does_not_matter (strict : Bool) {a b : List Part} (h : a.Perm b) :
    success strict a = success strict b := by
  have e : a.all (good strict) = b.all (good strict) := by
    rw [Bool.eq_iff_iff, List.all_eq_true, List.all_eq_true]
    exact ⟨fun g x hx => g x (h.mem_iff.mpr hx), fun g x hx => g x (h.mem_iff.mp hx)⟩
  have l : a.isEmpty = b.isEmpty := by
    rw [Bool.eq_iff_iff, List.isEmpty_iff, List.isEmpty_iff]
    exact ⟨fun g => List.nil_perm.mp (g ▸ h), fun g => List.perm_nil.mp (g ▸ h)⟩
  simp only [success, e, l]

/-- **Looking at more never turns a fault into a success.** -/
theorem more_parts_hide_no_fault (strict : Bool) (parts more : List Part) (h : parts ≠ [])
    (g : success strict (parts ++ more) = true) : success strict parts = true := by
  simp only [success, List.all_append, Bool.and_eq_true] at *
  exact ⟨by simpa using h, g.2.1⟩

/-- **`--strict` passes nothing that the plain check fails.** -/
theorem strict_is_never_softer (parts : List Part) (h : success true parts = true) :
    success false parts = true := by
  simp only [success, Bool.and_eq_true, List.all_eq_true] at *
  refine ⟨h.1, fun p hp => ?_⟩
  have := h.2 p hp
  cases p <;> simp_all [good]

/-!
## Which parts of `dot` are on

`dot cli remove` switches a part off and `dot cli install` switches it on
(`plugins/cli/libexec/parts.sh`); `_dot_table_fragments` of `lib/dot/names.sh`
reads the commands of those that are on.
-/

/-- What `dot` itself needs. -/
def needed (part : String) : Bool := ["cli", "config", "ui"].contains part

/-- The parts whose commands there are, of `all`, with `off` in the file. -/
def on (off all : List String) : List String :=
  all.filter fun p => needed p || !off.contains p

/-- `dot cli install PART`: every line but that part's. -/
def switchOn (off : List String) (part : String) : List String := off.filter (· != part)

/-- **What `dot` needs is there, whatever the file says**, so that a part can
always be switched on again. -/
theorem needed_is_always_on (off all : List String) (p : String) (h : p ∈ all)
    (n : needed p = true) : p ∈ on off all := by
  simp [on, h, n]

/-- **Switching a part off takes that one alone.** -/
theorem others_stay_on (off all : List String) (p q : String) (h : q ≠ p) :
    q ∈ on (p :: off) all ↔ q ∈ on off all := by
  simp [on, h]

/-- **A part that is switched on again is there**, and the others are as they were. -/
theorem switched_on_is_there (off all : List String) (p : String) (h : p ∈ all) :
    p ∈ on (switchOn off p) all ∧ ∀ q, q ≠ p → (q ∈ on (switchOn off p) all ↔ q ∈ on off all) := by
  refine ⟨by simp [on, switchOn, h], fun q hq => ?_⟩
  simp [on, switchOn, hq]

end Dotfiles.Parts
