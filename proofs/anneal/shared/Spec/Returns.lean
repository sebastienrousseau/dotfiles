-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Init.Prelude
public import Init.Core

@[expose] public section

/-! The kinds of argument, and what it means that a call returns. -/

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

/-- Returns, without a panic and without running on. -/
noncomputable def returns (holds : List Val → Val → Prop) : FnContract where
  postReturn := fun q out => holds q.args out.ret
  effects := EffectMask.totalNormal

abbrev n8 : MirTy := .int .i8 false
abbrev n32 : MirTy := .int .i32 false
abbrev n64 : MirTy := .int .i64 false
abbrev size : MirTy := .int .isize false

noncomputable def entry (name : String) (params : List MirTy) (ret : MirTy)
    (holds : List Val → Val → Prop) : ContractEntry where
  identity := name
  contract := returns holds
  signature := some ⟨false, params, ret⟩

abbrev value (v : ScalarVal) : Nat := v.bits.toNat

end Spec

end
