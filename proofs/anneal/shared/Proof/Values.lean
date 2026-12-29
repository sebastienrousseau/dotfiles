-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Anneal.MirWp.Scalars
import Init.Omega
import Init.ByCases
import Init.RCases
import Init.PropLemmas
import Init.Data.Bool
import Init.Data.BitVec.Basic
import Init.Data.Nat.Lemmas
import Init.Data.Int.Order
import Anneal.MirWp.Reflection

@[expose] public section

/-! The values a function can be given: what a number or a flag looks like that
the checks at the entry let through. -/

namespace Proof.Values

open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp

theorem both {a b : Bool} (h : (a && b) = true) : a = true ∧ b = true := by
  cases a <;> cases b <;> first | exact ⟨rfl, rfl⟩ | cases h

theorem type_of_checked {v : Val} {ty : MirTy} (h : checkVal v ty = true) :
    v.ty? = some ty := by
  unfold checkVal at h
  cases hv : v.ty? with
  | none => rw [hv] at h; cases h
  | some t => rw [hv] at h; rw [MirTy.beq_iff.mp h]

theorem below_of_fixed {w : IntWidth} {b : BitVec 128}
    (h : (truncateBits w b == b) = true) : b.toNat < intWidthModulus w := by
  have e : truncateBits w b = b := eq_of_beq h
  rw [← e, toNat_truncateBits]
  exact Nat.mod_lt _ (intWidth_modulus_pos w)

theorem number_of_typed {v : Val} {w : IntWidth} (h : v.ty? = some (.int w false)) :
    ∃ b, v = .scalar ⟨w, false, b⟩ ∧ b.toNat < intWidthModulus w := by
  unfold Val.ty? at h
  split at h
  case h_1 sv =>
    obtain ⟨w', s, b⟩ := sv
    split at h
    case isTrue hw =>
      injection h with h; injection h with h1 h2
      subst h1 h2
      exact ⟨b, rfl, below_of_fixed hw⟩
    case isFalse => cases h
  all_goals first | (cases h; done) | (split at h <;> cases h)

theorem flag_of_typed {v : Val} (h : v.ty? = some .bool) : ∃ b, v = .bool b := by
  unfold Val.ty? at h
  split at h
  case h_2 b => exact ⟨b, rfl⟩
  all_goals first | (cases h; done) | (split at h <;> cases h)

end Proof.Values

end
