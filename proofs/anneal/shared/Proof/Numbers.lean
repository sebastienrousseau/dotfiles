-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Anneal.MirWp
public import Anneal.MirWp.Scalars
public import Anneal.MirWp.V2StepShield
import Init.Omega
import Proof.Values
public import Spec.Meets
import Init.ByCases
import Init.RCases
import Init.PropLemmas
import Init.Data.Bool
import Init.ByCases
import Init.RCases
import Init.PropLemmas
import Init.Data.Bool
import Init.Data.BitVec.Basic
import Init.Data.Nat.Lemmas
import Init.Data.Int.Order
import Anneal.MirWp.Reflection
public import Anneal.MirWp.V2Memory

@[expose] public section

/-! What the proofs of the numbers need: the second version of Anneal's rules
for a program knows the sums that stop at a limit, and has no table of ways to
follow. So each step is followed here, with every number of the program written
as a natural number. -/

set_option linter.unusedSimpArgs false

namespace Proof.Steps

open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp Proof.Values

/-- How a number is stored. It stays closed while a step is followed, so that
the step shows the number itself. -/
def kept (n : Nat) : BitVec 128 := BitVec.ofNat 128 n

/-- A number written in the program, in the same form. -/
theorem written {n : Fin (2 ^ 128)} : BitVec.ofFin n = kept n.val := by
  apply bitVec_eq_of_toNat_eq
  exact (Nat.mod_eq_of_lt n.isLt).symm

/-- The unsigned number `n` of width `w`. -/
noncomputable abbrev num (w : IntWidth) (n : Nat) : Val := .scalar ⟨w, false, kept n⟩

theorem small {w : IntWidth} {n : Nat} (l : n < intWidthModulus w) :
    (kept n).toNat = n := by
  have m : intWidthModulus w ≤ 2 ^ 128 := by cases w <;> decide
  exact Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le l m)

theorem fits {w : IntWidth} {n : Nat} (l : n < intWidthModulus w) :
    ScalarVal.wf ⟨w, false, kept n⟩ = true := by
  unfold ScalarVal.wf
  rw [truncateBits_of_toNat_lt (by rw [small l]; exact l)]
  exact BEq.rfl

theorem decoded {w : IntWidth} {n : Nat} (l : n < intWidthModulus w) :
    decodeScalar ⟨w, false, kept n⟩ = Int.ofNat n := by
  rw [decodeScalar_unsigned_of_lt (by rw [small l]; exact l), small l]

theorem stored {w : IntWidth} {n : Nat} (l : n < intWidthModulus w) :
    truncateBits w (bvOfInt 128 (Int.ofNat n)) = kept n := by
  apply bitVec_eq_of_toNat_eq
  rw [truncateBits_bvOfInt_ofNat_toNat, small l]
  exact Nat.mod_eq_of_lt l

theorem quotient_of {w : IntWidth} {l r : Int} (h : (r == 0) = false) :
    evalArithOp .div w false l r =
      .ok (.scalar ⟨w, false, truncateBits w (bvOfInt 128 (intTdiv l r))⟩) := by
  unfold evalArithOp
  dsimp only
  rw [h, truncateScalar_unsigned_eq]
  simp [BinOp.isUnchecked, BinOp.isOverflowing]

theorem checked {w : IntWidth} {n : Nat} (l : n < intWidthModulus w) :
    checkValV2 (.scalar ⟨w, false, kept n⟩) (.int w false) = true := by
  have h := fits l
  have e : checkValV2 (.scalar ⟨w, false, kept n⟩) (.int w false) =
      checkVal (.scalar ⟨w, false, kept n⟩) (.int w false) := by
    unfold checkValV2; rfl
  rw [e]
  unfold checkVal Val.ty?
  dsimp only
  rw [h]
  exact MirTy.beq_iff.mpr rfl

theorem checked_flag {b : Bool} : checkValV2 (.bool b) .bool = true := by
  unfold checkValV2; rfl

theorem checked_unit : checkValV2 .unit .unit = true := by unfold checkValV2; rfl
theorem checked_none {ty : MirTy} : checkValV2 (.optionVal none) (.option ty) = true := by
  unfold checkValV2; rfl
theorem checked_some {ty : MirTy} {v : Val} (h : checkValV2 v ty = true) :
    checkValV2 (.optionVal (some v)) (.option ty) = true := by
  rw [checkValV2]; exact h

/-! ## Comparisons, as flags that stay closed while a step is followed -/

noncomputable def isEq (a b : Nat) : Bool := decide (a = b)
noncomputable def isLt (a b : Nat) : Bool := decide (a < b)
theorem below {a b : Nat} (h : isLt a b = true) : a < b := of_decide_eq_true h
theorem not_below {a b : Nat} (h : isLt a b = false) : ¬ a < b := of_decide_eq_false h
theorem reaches {a b : Nat} (h : ¬ a < b) : isLt a b = false := decide_eq_false h
theorem differ {a b : Nat} (h : a ≠ b) : isEq a b = false := decide_eq_false h
/-- A sum, a product or a difference that stops at the limits of its width, and
a quotient. -/
noncomputable def plus (w : IntWidth) (a b : Nat) : Nat := min (a + b) (intWidthModulus w - 1)
noncomputable def times (w : IntWidth) (a b : Nat) : Nat := min (a * b) (intWidthModulus w - 1)
noncomputable def less (a b : Nat) : Nat := a - b
noncomputable def product (a b : Nat) : Nat := a * b
noncomputable def over (a b : Nat) : Nat := a / b

section
variable {w : IntWidth} {a b : Nat}
  (ha : a < intWidthModulus w) (hb : b < intWidthModulus w)
include ha hb

theorem eq_num : evalBinOp .eq (num w a) (num w b) = .ok (.bool (isEq a b)) := by
  rw [(evalBinOp_cmp_eq w false _ _).1, decoded ha, decoded hb]
  apply congrArg (fun x => Except.ok (Val.bool x))
  unfold isEq; rw [Bool.eq_iff_iff]; simp; omega

theorem ne_num : evalBinOp .ne (num w a) (num w b) = .ok (.bool (!isEq a b)) := by
  rw [(evalBinOp_cmp_eq w false _ _).2.1, decoded ha, decoded hb]
  apply congrArg (fun x => Except.ok (Val.bool x))
  unfold isEq; rw [Bool.eq_iff_iff]; simp; omega

theorem lt_num : evalBinOp .lt (num w a) (num w b) = .ok (.bool (isLt a b)) := by
  rw [(evalBinOp_cmp_eq w false _ _).2.2.1, decoded ha, decoded hb]
  apply congrArg (fun x => Except.ok (Val.bool x))
  unfold isLt; rw [Bool.eq_iff_iff]; simp

theorem le_num : evalBinOp .le (num w a) (num w b) = .ok (.bool (!isLt b a)) := by
  rw [(evalBinOp_cmp_eq w false _ _).2.2.2.1, decoded ha, decoded hb]
  apply congrArg (fun x => Except.ok (Val.bool x))
  unfold isLt; rw [Bool.eq_iff_iff]; simp

theorem gt_num : evalBinOp .gt (num w a) (num w b) = .ok (.bool (isLt b a)) := by
  rw [(evalBinOp_cmp_eq w false _ _).2.2.2.2.1, decoded ha, decoded hb]
  apply congrArg (fun x => Except.ok (Val.bool x))
  unfold isLt; rw [Bool.eq_iff_iff]; simp

theorem ge_num : evalBinOp .ge (num w a) (num w b) = .ok (.bool (!isLt a b)) := by
  rw [(evalBinOp_cmp_eq w false _ _).2.2.2.2.2, decoded ha, decoded hb]
  apply congrArg (fun x => Except.ok (Val.bool x))
  unfold isLt; rw [Bool.eq_iff_iff]; simp

/-- A product that fits is the product. -/
theorem mul_num (h : a * b < intWidthModulus w) :
    evalBinOp .mul (num w a) (num w b) = .ok (num w (product a b)) := by
  rw [evalBinOp_mul_unsigned_eq w (by rw [small ha]; exact ha) (by rw [small hb]; exact hb),
    small ha, small hb]
  show _ = Except.ok (Val.scalar ⟨w, false, kept (a * b)⟩)
  rw [show Nat.mod (a * b) (intWidthModulus w) = a * b from Nat.mod_eq_of_lt h]
  rfl

/-- A difference that is not below zero is the difference. -/
theorem sub_num (h : isLt a b = false) :
    evalBinOp .sub (num w a) (num w b) = .ok (num w (less a b)) := by
  have h : ¬ a < b := of_decide_eq_false h
  rw [evalBinOp_sub_unsigned_eq w (by rw [small ha]; exact ha) (by rw [small hb]; exact hb),
    small ha, small hb]
  show _ = Except.ok (Val.scalar ⟨w, false, kept (a - b)⟩)
  rw [show a + (intWidthModulus w - b) = a - b + intWidthModulus w by omega,
    show Nat.mod (a - b + intWidthModulus w) (intWidthModulus w) = a - b from
      (Nat.add_mod_right _ _).trans (Nat.mod_eq_of_lt (by omega))]
  rfl

theorem div_num (h : isEq b 0 = false) :
    evalBinOp .div (num w a) (num w b) = .ok (num w (over a b)) := by
  have zero : (Int.ofNat b == 0) = false := by
    cases b with
    | zero => cases h
    | succ b => rfl
  have quotient : intTdiv (Int.ofNat a) (Int.ofNat b) = Int.ofNat (a / b) := rfl
  dsimp only [evalBinOp]
  rw [decoded ha, decoded hb]
  have same : (!(IntWidth.beq w w && (false == false))) = false := by cases w <;> rfl
  simp only [BinOp.isShift, same, Bool.false_eq_true, ite_false]
  rw [quotient_of zero, quotient, stored (Nat.lt_of_le_of_lt (Nat.div_le_self a b) ha)]
  rfl
end

/-! ## Sums that stop at a limit -/

theorem carried {n : Nat} (l : n < 2 ^ 128) : (bvOfInt 128 (Int.ofNat n)).toNat = n := by
  rw [bvOfInt_ofNat_toNat]
  exact Nat.mod_eq_of_lt l

theorem saturated {w : IntWidth} {n : Nat} :
    saturateScalar w false (Int.ofNat n) =
      .ok ⟨w, false, kept (min n (intWidthModulus w - 1))⟩ := by
  unfold saturateScalar truncateScalarWithHostOverflow
  rw [truncateScalar_unsigned_eq]
  dsimp only
  have m : intWidthModulus w ≤ 2 ^ 128 := by cases w <;> decide
  by_cases l : n < intWidthModulus w
  · have host : intHostOverflow false (Int.ofNat n) = false := by
      unfold intHostOverflow
      simp
      omega
    have same : bvOfInt 128 (Int.ofNat n) = kept n := by
      apply bitVec_eq_of_toNat_eq
      rw [carried (by omega), small l]
    have least : min n (intWidthModulus w - 1) = n := by omega
    rw [host, stored l, same, least]
    simp
  · have most : min n (intWidthModulus w - 1) = intWidthModulus w - 1 := by omega
    have over : (intHostOverflow false (Int.ofNat n) ||
        truncateBits w (bvOfInt 128 (Int.ofNat n)) != bvOfInt 128 (Int.ofNat n)) = true := by
      by_cases big : n < 2 ^ 128
      · have other : truncateBits w (bvOfInt 128 (Int.ofNat n)) ≠ bvOfInt 128 (Int.ofNat n) := by
          intro e
          have e := congrArg BitVec.toNat e
          rw [truncateBits_bvOfInt_ofNat_toNat, carried big] at e
          have : Nat.mod n (intWidthModulus w) < intWidthModulus w :=
            Nat.mod_lt _ (intWidth_modulus_pos w)
          omega
        rw [bne_iff_ne.mpr other, Bool.or_true]
      · have host : intHostOverflow false (Int.ofNat n) = true := by
          unfold intHostOverflow
          simp
          omega
        rw [host]
        rfl
    have limit : truncateBits w (bvOfInt 128 (unsignedMaxInt w)) =
        kept (intWidthModulus w - 1) := by cases w <;> rfl
    have negative : decide (Int.ofNat n < 0) = false := by simp
    rw [over, most, limit, negative]
    simp

theorem saturated_below {w : IntWidth} {n : Nat} :
    saturateScalar w false (Int.negSucc n) = .ok ⟨w, false, kept 0⟩ := by
  unfold saturateScalar truncateScalarWithHostOverflow
  rw [truncateScalar_unsigned_eq]
  have negative : decide (Int.negSucc n < 0) = true := by simp
  have host : intHostOverflow false (Int.negSucc n) = true := by
    unfold intHostOverflow
    simp
  dsimp only
  rw [host, negative]
  simp
  rfl

section
variable {w : IntWidth} {a b : Nat}

theorem less_fits {limit : Nat} (l : a < limit) : less a b < limit := by
  unfold less; omega
theorem over_fits {limit : Nat} (l : a < limit) : over a b < limit :=
  Nat.lt_of_le_of_lt (Nat.div_le_self a b) l
theorem product_fits {limit : Nat} (l : a * b < limit) : product a b < limit := l
theorem plus_fits : plus .isize a b < 18446744073709551616 := by
  have m : intWidthModulus .isize = 18446744073709551616 := rfl
  unfold plus; omega
theorem times_fits : times .i32 a b < 4294967296 := by
  have m : intWidthModulus .i32 = 4294967296 := rfl
  unfold times; omega

theorem sub_stops (l : a < intWidthModulus w) :
    saturateScalar w false (Int.sub (Int.ofNat a) (Int.ofNat b)) =
      .ok ⟨w, false, kept (less a b)⟩ := by
  show saturateScalar w false (Int.ofNat a - Int.ofNat b) = _
  unfold less
  by_cases h : b ≤ a
  · rw [show Int.ofNat a - Int.ofNat b = Int.ofNat (a - b) by simp; omega, saturated,
      show min (a - b) (intWidthModulus w - 1) = a - b by omega]
  · rw [show Int.ofNat a - Int.ofNat b = Int.negSucc (b - a - 1) by simp; omega,
      saturated_below, show a - b = 0 by omega]

theorem add_stops :
    saturateScalar w false (Int.add (Int.ofNat a) (Int.ofNat b)) =
      .ok ⟨w, false, kept (plus w a b)⟩ := saturated

theorem mul_stops :
    saturateScalar w false (Int.mul (Int.ofNat a) (Int.ofNat b)) =
      .ok ⟨w, false, kept (times w a b)⟩ := saturated
end

/-! ## One step after the other -/

theorem pick_false {α : Type} {p : Prop} {f : false.Reflects p → α} {g : true.Reflects p → α}
    {c : Bool} {h : c.Reflects p} (hc : c = false) :
    @Bool.rec (fun x => x.Reflects p → α) f g c h = f (hc ▸ h) := by
  subst hc
  rfl

theorem modulus_i8 : intWidthModulus .i8 = 256 := Eq.trans rfl rfl
theorem modulus_i32 : intWidthModulus .i32 = 4294967296 := Eq.trans rfl rfl
theorem modulus_i64 : intWidthModulus .i64 = 18446744073709551616 := Eq.trans rfl rfl
theorem modulus_isize : intWidthModulus .isize = 18446744073709551616 := Eq.trans rfl rfl

/-- A checked difference is the difference, or nothing below zero. -/
theorem checked_sub {w : IntWidth} {a b : Nat} {memory : MemoryState}
    (ha : a < intWidthModulus w) (hb : b < intWidthModulus w) (h : isLt a b = false) :
    execCheckedArith .sub w false ⟨w, false, kept a⟩ ⟨w, false, kept b⟩ memory =
      .ok (.optionVal (some (num w (less a b))), memory) := by
  have h : ¬ a < b := of_decide_eq_false h
  have l : a - b < intWidthModulus w := by omega
  have big : intWidthModulus w ≤ 2 ^ 128 := by cases w <;> decide
  unfold execCheckedArith
  dsimp only
  rw [decoded ha, decoded hb,
    show Int.ofNat a - Int.ofNat b = Int.ofNat (a - b) by simp; omega]
  unfold truncateScalarWithHostOverflow
  rw [truncateScalar_unsigned_eq]
  have host : intHostOverflow false (Int.ofNat (a - b)) = false := by
    unfold intHostOverflow
    simp
    omega
  have same : bvOfInt 128 (Int.ofNat (a - b)) = kept (a - b) := by
    apply bitVec_eq_of_toNat_eq
    rw [carried (by omega), small l]
  dsimp only
  rw [host, stored l, same, bne_self_eq_false]
  rfl

theorem checked_sub_none {w : IntWidth} {a b : Nat} {memory : MemoryState}
    (ha : a < intWidthModulus w) (hb : b < intWidthModulus w) (h : isLt a b = true) :
    execCheckedArith .sub w false ⟨w, false, kept a⟩ ⟨w, false, kept b⟩ memory =
      .ok (.optionVal none, memory) := by
  have h : a < b := of_decide_eq_true h
  unfold execCheckedArith
  dsimp only
  rw [decoded ha, decoded hb,
    show Int.ofNat a - Int.ofNat b = Int.negSucc (b - a - 1) by simp; omega]
  unfold truncateScalarWithHostOverflow
  rw [truncateScalar_unsigned_eq]
  have host : intHostOverflow false (Int.negSucc (b - a - 1)) = true := by
    unfold intHostOverflow
    simp
  dsimp only
  rw [host]
  simp

/-- What is stored of a number is the number. -/
theorem held_i8 {n : Nat} (l : n < 256) : (kept n).toNat = n :=
  small (w := .i8) l
theorem held_i32 {n : Nat} (l : n < 4294967296) : (kept n).toNat = n :=
  small (w := .i32) l
theorem held_i64 {n : Nat} (l : n < 18446744073709551616) : (kept n).toNat = n :=
  small (w := .i64) l

end Proof.Steps

end
