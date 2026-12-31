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

/-! Each number of `dot ai` keeps its claim. A proof follows the program step
by step, takes both ways at a condition that is open, and is left with a
statement about natural numbers. -/

attribute [local irreducible] evalBinOp saturateScalar decodeScalar checkValV2
  execCheckedArith Int.sub Int.add Int.mul kept isEq isLt less plus times over product
set_option maxRecDepth 100000
set_option linter.unusedSimpArgs false
namespace Proof

/-- Below the whole, a part of a hundred is what division says. -/
theorem share_exact {used size : Nat} (h : used < size) :
    Claim.percent used size (used * 100 / size) := by
  have some : 0 < size := by omega
  have above : used * 100 < (used * 100 / size + 1) * size := by
    rw [Nat.mul_comm (_ + 1)]
    exact Nat.lt_mul_div_succ _ some
  have below : used * 100 / size * size ≤ used * 100 := Nat.div_mul_le_self _ _
  have most : used * 100 / size < 100 := (Nat.div_lt_iff_lt_mul some).mpr (by omega)
  unfold Claim.percent
  exact ⟨by omega, by omega, by omega, fun _ => above, fun _ _ => below, fun _ => by omega⟩

/-- A hundredth of a size this large is near enough: the share is at most one
too large. -/
theorem share_large {used size : Nat} (h : used < size) (large : 184467440737095516 < used) :
    Claim.percent used size (used / (size / 100)) := by
  generalize part : size / 100 = c
  have most : 100 < c := by omega
  have low : c * 100 ≤ size := by omega
  have high : size < c * 100 + 100 := by omega
  have above : used < (used / c + 1) * c := by
    rw [Nat.mul_comm (_ + 1)]
    exact Nat.lt_mul_div_succ _ (by omega)
  have below : used / c * c ≤ used := Nat.div_mul_le_self _ _
  have share : used / c ≤ 100 := by
    apply Nat.le_of_lt_succ
    apply (Nat.div_lt_iff_lt_mul (by omega)).mpr
    omega
  generalize used / c = q at above below share ⊢
  have up : (q + 1) * (c * 100) ≤ (q + 1) * size := Nat.mul_le_mul_left _ low
  have down : q * size ≤ q * (c * 100 + 99) := Nat.mul_le_mul_left _ (by omega)
  have split : q * (c * 100 + 99) = q * c * 100 + q * 99 := by
    rw [Nat.mul_add, Nat.mul_assoc]
  have joined : (q + 1) * (c * 100) = (q + 1) * c * 100 := by rw [Nat.mul_assoc]
  unfold Claim.percent
  exact ⟨share, by omega, by omega, fun _ => by omega, fun _ _ => by omega, fun _ => by omega⟩

theorem milliseconds : Returns Captured.program 0 Captured.body_0 Spec.milliseconds := by
  enter [n32]
  intro a la
  to_the_end <;> in_numbers [Spec.milliseconds, Claim.milliseconds] <;> omega

theorem percent : Returns Captured.program 1 Captured.body_1 Spec.percent := by
  enter [n64, n64]
  intro a la b lb
  have hundred : isEq 100 0 = false := differ (by omega)
  follow_on
  cases h : isLt a b <;> follow_on
  · cases k : isEq b 0 <;> to_the_end <;> in_numbers [Spec.percent, Claim.percent] <;> omega
  · have h' := below h
    have some : isEq b 0 = false := differ (by omega)
    follow_on
    cases k : isLt (over 18446744073709551615 100) a
    · have k' := not_below k
      unfold over at k'
      have fits : a * 100 < 18446744073709551616 := by omega
      to_the_end
      in_numbers [Spec.percent]
      exact share_exact h'
    · have k' := below k
      unfold over at k'
      have part : isEq (over b 100) 0 = false := differ (by unfold over; omega)
      to_the_end
      in_numbers [Spec.percent]
      exact share_large h' (by omega)

theorem within : Returns Captured.program 2 Captured.body_2 Spec.within := by
  enter [size, size, size]
  intro a la b lb c lc
  follow_on
  cases h : isLt a b <;> follow_on
  · cases k : isLt c a <;> to_the_end <;> in_numbers [Spec.within, Claim.within] <;> omega
  · to_the_end <;> in_numbers [Spec.within, Claim.within] <;> omega

theorem sidebar : Returns Captured.program 3 Captured.body_3 Spec.sidebar := by
  enter [size, .bool, .bool]
  intro a la b c
  have four : isEq 4 0 = false := differ (by omega)
  cases b <;> cases c <;> follow_on
  · to_the_end <;> in_numbers [Spec.sidebar, Claim.sidebar] <;> omega
  · to_the_end <;> in_numbers [Spec.sidebar, Claim.sidebar] <;> omega
  all_goals
    cases h : isLt a 80 <;> follow_on
    · cases k : isLt (over a 4) 24 <;> follow_on
      · cases m : isLt 34 (over a 4) <;> to_the_end <;>
          in_numbers [Spec.sidebar, Claim.sidebar] <;> omega
      · to_the_end <;> in_numbers [Spec.sidebar, Claim.sidebar] <;> omega
    · to_the_end <;> in_numbers [Spec.sidebar, Claim.sidebar] <;> omega

theorem beside : Returns Captured.program 4 Captured.body_4 Spec.beside := by
  enter [size, size]
  intro a la b lb
  cases h : isEq b 0 <;> to_the_end <;> in_numbers [Spec.beside, Claim.beside] <;> omega

theorem text : Returns Captured.program 5 Captured.body_5 Spec.text := by
  enter [size]
  intro a la
  follow_on
  cases h : isLt a 60 <;> follow_on
  · cases k : isLt (less a 4) 1 <;> follow_on
    · cases m : isLt 100 (less a 4) <;> to_the_end <;> in_numbers [Spec.text, Claim.text] <;> omega
    · to_the_end <;> in_numbers [Spec.text, Claim.text] <;> omega
  · cases k : isLt (less a 2) 1 <;> follow_on
    · cases m : isLt 100 (less a 2) <;> to_the_end <;> in_numbers [Spec.text, Claim.text] <;> omega
    · to_the_end <;> in_numbers [Spec.text, Claim.text] <;> omega

theorem margin : Returns Captured.program 6 Captured.body_6 Spec.margin := by
  enter [size, size]
  intro a la b lb
  have two : isEq 2 0 = false := differ (by omega)
  to_the_end <;> in_numbers [Spec.margin, Claim.margin] <;> omega

theorem box_rows : Returns Captured.program 7 Captured.body_7 Spec.boxRows := by
  enter [size]
  intro a la
  have five : isEq 5 0 = false := differ (by omega)
  follow_on
  cases h : isLt (over a 5) 1 <;> follow_on
  · cases k : isLt 10 (over a 5) <;> to_the_end <;>
      in_numbers [Spec.boxRows, Claim.boxRows] <;> omega
  · to_the_end <;> in_numbers [Spec.boxRows, Claim.boxRows] <;> omega

theorem most_up : Returns Captured.program 8 Captured.body_8 Spec.mostUp := by
  enter [size, size]
  intro a la b lb
  to_the_end <;> in_numbers [Spec.mostUp, Claim.mostUp] <;> omega

theorem scrolled : Returns Captured.program 9 Captured.body_9 Spec.scrolled := by
  enter [size, size, .bool, size]
  intro a la b lb c d ld
  cases c <;> follow_on
  · cases h : isLt (less a b) 0 <;> follow_on
    · cases k : isLt d (less a b) <;> to_the_end <;>
        in_numbers [Spec.scrolled, Claim.scrolled] <;> omega
    · to_the_end <;> in_numbers [Spec.scrolled, Claim.scrolled] <;> omega
  · cases h : isLt (plus .isize a b) 0 <;> follow_on
    · cases k : isLt d (plus .isize a b) <;> to_the_end <;>
        in_numbers [Spec.scrolled, Claim.scrolled] <;> omega
    · to_the_end <;> in_numbers [Spec.scrolled, Claim.scrolled] <;> omega

theorem kept_in_place : Returns Captured.program 10 Captured.body_10 Spec.keptInPlace := by
  enter [size, size, size]
  intro a la b lb c lc
  cases h : isEq a 0 <;> follow_on
  · cases k : isEq b 0 <;> to_the_end <;> in_numbers [Spec.keptInPlace, Claim.keptInPlace] <;> omega
  · to_the_end <;> in_numbers [Spec.keptInPlace, Claim.keptInPlace] <;> omega

theorem first_shown : Returns Captured.program 11 Captured.body_11 Spec.firstShown := by
  enter [size, size]
  intro a la b lb
  to_the_end <;> in_numbers [Spec.firstShown, Claim.firstShown] <;> omega

theorem kept_after : Returns Captured.program 12 Captured.body_12 Spec.keptAfter := by
  enter [size, size, .bool]
  intro a la b lb c
  cases c <;> to_the_end <;> in_numbers [Spec.keptAfter, Claim.keptAfter] <;> omega

theorem cut_back : Returns Captured.program 13 Captured.body_13 Spec.cutBack := by
  enter [n64, n64, n64]
  intro a la b lb c lc
  follow_on
  cases h : isEq c 0 <;> follow_on
  · cases k : isEq a b <;> follow_on
    · to_the_end <;> in_numbers [Spec.cutBack, Claim.cutBack] <;> omega
    · cases m : isLt b c <;> to_the_end <;> in_numbers [Spec.cutBack, Claim.cutBack] <;> omega
  · to_the_end <;> in_numbers [Spec.cutBack, Claim.cutBack] <;> omega

theorem is_reached : Returns Captured.program 14 Captured.body_14 Spec.isReached := by
  enter [n64, n64]
  intro a la b lb
  cases h : isLt 0 b <;> cases k : isLt a b <;> to_the_end <;>
    in_numbers [Spec.isReached, Claim.isReached] <;> omega

/-! ## All of them -/

theorem each (i : DefId) (body : Body)
    (found : Trusted.MirSemantics.getElem? Captured.program.bodies i = some body) :
    BodyVerifiedWithCallSafetyV2 Captured.program i body specs := by
  match i, found with
  | 0, found => cases found; exact verified milliseconds _
  | 1, found => cases found; exact verified percent _
  | 2, found => cases found; exact verified within _
  | 3, found => cases found; exact verified sidebar _
  | 4, found => cases found; exact verified beside _
  | 5, found => cases found; exact verified text _
  | 6, found => cases found; exact verified margin _
  | 7, found => cases found; exact verified box_rows _
  | 8, found => cases found; exact verified most_up _
  | 9, found => cases found; exact verified scrolled _
  | 10, found => cases found; exact verified kept_in_place _
  | 11, found => cases found; exact verified first_shown _
  | 12, found => cases found; exact verified kept_after _
  | 13, found => cases found; exact verified cut_back _
  | 14, found => cases found; exact verified is_reached _
  | _ + 15, found => cases found

theorem property : claims Captured.program :=
  ⟨meets milliseconds rfl rfl [num .i32 0] (by admitted),
    meets percent rfl rfl [num .i64 0, num .i64 0] (by admitted),
    meets within rfl rfl [num .isize 0, num .isize 0, num .isize 0] (by admitted),
    meets sidebar rfl rfl [num .isize 0, .bool false, .bool false] (by admitted),
    meets beside rfl rfl [num .isize 0, num .isize 0] (by admitted),
    meets text rfl rfl [num .isize 0] (by admitted),
    meets margin rfl rfl [num .isize 0, num .isize 0] (by admitted),
    meets box_rows rfl rfl [num .isize 0] (by admitted),
    meets most_up rfl rfl [num .isize 0, num .isize 0] (by admitted),
    meets scrolled rfl rfl [num .isize 0, num .isize 0, .bool false, num .isize 0] (by admitted),
    meets kept_in_place rfl rfl [num .isize 0, num .isize 0, num .isize 0] (by admitted),
    meets first_shown rfl rfl [num .isize 0, num .isize 0] (by admitted),
    meets kept_after rfl rfl [num .isize 0, num .isize 0, .bool false] (by admitted),
    meets cut_back rfl rfl [num .i64 0, num .i64 0, num .i64 0] (by admitted),
    meets is_reached rfl rfl [num .i64 0, num .i64 0] (by admitted)⟩

public theorem verify : Expected.claim :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, each, property⟩

end Proof
