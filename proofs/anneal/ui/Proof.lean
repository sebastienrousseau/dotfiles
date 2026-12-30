-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Expected
import Proof.Values
import Proof.Steps
import Init.Omega
import Init.ByCases
import Init.RCases
import Init.PropLemmas
import Init.Data.Bool
import Init.Data.BitVec.Basic
import Init.Data.Nat.Lemmas
import Init.Data.Int.Order
open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp Proof.Steps Spec

/-! Each decision of `dot-ui` keeps its claim. A proof follows the program step
by step, takes both ways at a condition that is open, and is left with a
statement about natural numbers. -/

attribute [local irreducible] evalBinOp saturateScalar decodeScalar checkValV2
  execCheckedArith Int.sub Int.add Int.mul kept isEq isLt less plus times over product
set_option maxRecDepth 100000
set_option linter.unusedSimpArgs false
namespace Proof

/-- Below the whole, the cells are what division says. -/
theorem cells_exact {current total : Nat} (h : current < total) :
    Claim.filled current total (current * 24 / total) := by
  have some : 0 < total := by omega
  have above : current * 24 < (current * 24 / total + 1) * total := by
    rw [Nat.mul_comm (_ + 1)]
    exact Nat.lt_mul_div_succ _ some
  have below : current * 24 / total * total ≤ current * 24 := Nat.div_mul_le_self _ _
  have most : current * 24 / total < 24 := (Nat.div_lt_iff_lt_mul some).mpr (by omega)
  unfold Claim.filled
  exact ⟨by omega, by omega, fun _ => above, fun _ _ => below, fun _ => by omega⟩

/-- A cell of a total this large is near enough: the bar shows at most one too
many, and is not full. -/
theorem cells_large {current total cells : Nat} (h : current < total)
    (large : 768614336404564650 < current)
    (shown : cells = current / (total / 24) ∧ cells < 24 ∨
      cells = 23 ∧ 24 ≤ current / (total / 24)) :
    Claim.filled current total cells := by
  generalize part : total / 24 = c at shown
  have low : c * 24 ≤ total := by omega
  have high : total < c * 24 + 24 := by omega
  have above : current < (current / c + 1) * c := by
    rw [Nat.mul_comm (_ + 1)]
    exact Nat.lt_mul_div_succ _ (by omega)
  have below : current / c * c ≤ current := Nat.div_mul_le_self _ _
  generalize current / c = q at above below shown
  have fewer : cells * c ≤ q * c := Nat.mul_le_mul_right _ (by omega)
  have down : cells * total ≤ cells * (c * 24 + 23) := Nat.mul_le_mul_left _ (by omega)
  have split : cells * (c * 24 + 23) = cells * c * 24 + cells * 23 := by
    rw [Nat.mul_add, Nat.mul_assoc]
  have up : (cells + 1) * (c * 24) ≤ (cells + 1) * total := Nat.mul_le_mul_left _ low
  have joined : (cells + 1) * (c * 24) = (cells + 1) * c * 24 := by rw [Nat.mul_assoc]
  have more : current * 24 < (cells + 1) * total := by
    cases shown with
    | inl s => rw [s.1] at up joined ⊢; omega
    | inr s => rw [s.1]; omega
  unfold Claim.filled
  exact ⟨by omega, by omega, fun _ => more, fun _ _ => by omega, fun _ => by omega⟩

theorem within : Returns Captured.program 0 Captured.body_0 Spec.within := by
  enter [size, size, size]
  intro a la b lb c lc
  follow_on
  cases h : isLt a b <;> follow_on
  · cases k : isLt c a <;> to_the_end <;> in_numbers [Spec.within, Claim.within] <;> omega
  · to_the_end <;> in_numbers [Spec.within, Claim.within] <;> omega

theorem list_rows : Returns Captured.program 1 Captured.body_1 Spec.listRows := by
  enter [size]
  intro a la
  follow_on
  cases h : isLt (less a 4) 3 <;> follow_on
  · cases k : isLt 20 (less a 4) <;> to_the_end <;>
      in_numbers [Spec.listRows, Claim.listRows] <;> omega
  · to_the_end <;> in_numbers [Spec.listRows, Claim.listRows] <;> omega

theorem cursor_after : Returns Captured.program 2 Captured.body_2 Spec.cursorAfter := by
  enter [size, size, .bool]
  intro a la b lb c
  cases c <;> follow_on
  · to_the_end <;> in_numbers [Spec.cursorAfter, Claim.cursorAfter] <;> omega
  · cases h : isLt (plus .isize a 1) b <;> to_the_end <;>
      in_numbers [Spec.cursorAfter, Claim.cursorAfter] <;> omega

theorem first_shown : Returns Captured.program 3 Captured.body_3 Spec.firstShown := by
  enter [size, size, size]
  intro a la b lb c lc
  follow_on
  cases h : isLt a (less (plus .isize b 1) c) <;> follow_on
  · cases k : isLt b a <;> to_the_end <;> in_numbers [Spec.firstShown, Claim.firstShown] <;> omega
  · to_the_end <;> in_numbers [Spec.firstShown, Claim.firstShown] <;> omega

theorem filled : Returns Captured.program 4 Captured.body_4 Spec.filled := by
  enter [n64, n64]
  intro a la b lb
  have cells : isEq 24 0 = false := differ (by omega)
  follow_on
  cases h : isLt a b <;> follow_on
  · to_the_end <;> in_numbers [Spec.filled, Claim.filled] <;> omega
  · have h' := below h
    have some : isEq b 0 = false := differ (by omega)
    follow_on
    cases k : isLt (over 18446744073709551615 24) a
    · have k' := not_below k
      unfold over at k'
      have fits : a * 24 < 18446744073709551616 := by omega
      to_the_end
      in_numbers [Spec.filled]
      exact cells_exact h'
    · have k' := below k
      unfold over at k'
      have part : isEq (over b 24) 0 = false := differ (by unfold over; omega)
      have less_one : isLt 24 1 = false := reaches (by omega)
      follow_on
      cases m : isLt (over a (over b 24)) 24 <;> to_the_end <;> in_numbers [Spec.filled] <;>
        exact cells_large h' (by omega) (by omega)

theorem is_shown : Returns Captured.program 5 Captured.body_5 Spec.isShown := by
  enter [n8]
  intro a la
  cases h : isEq a 5 <;> to_the_end <;> in_numbers [Spec.isShown, Claim.isShown] <;> omega

theorem state_at_the_end : Returns Captured.program 6 Captured.body_6 Spec.stateAtTheEnd := by
  enter [n8]
  intro a la
  cases h : isEq a 0 <;> to_the_end <;>
      in_numbers [Spec.stateAtTheEnd, Claim.stateAtTheEnd] <;> omega

/-! ## All of them -/

theorem each (i : DefId) (body : Body)
    (found : Trusted.MirSemantics.getElem? Captured.program.bodies i = some body) :
    BodyVerifiedWithCallSafetyV2 Captured.program i body specs := by
  match i, found with
  | 0, found => cases found; exact verified within _
  | 1, found => cases found; exact verified list_rows _
  | 2, found => cases found; exact verified cursor_after _
  | 3, found => cases found; exact verified first_shown _
  | 4, found => cases found; exact verified filled _
  | 5, found => cases found; exact verified is_shown _
  | 6, found => cases found; exact verified state_at_the_end _
  | _ + 7, found => cases found

theorem property : claims Captured.program :=
  ⟨meets within rfl rfl [num .isize 0, num .isize 0, num .isize 0] (by admitted),
    meets list_rows rfl rfl [num .isize 0] (by admitted),
    meets cursor_after rfl rfl [num .isize 0, num .isize 0, .bool false] (by admitted),
    meets first_shown rfl rfl [num .isize 0, num .isize 0, num .isize 0] (by admitted),
    meets filled rfl rfl [num .i64 0, num .i64 0] (by admitted),
    meets is_shown rfl rfl [num .i8 0] (by admitted),
    meets state_at_the_end rfl rfl [num .i8 0] (by admitted)⟩

public theorem verify : Expected.claim :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, each, property⟩

end Proof
