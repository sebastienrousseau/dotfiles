-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Init.Prelude
public import Init.Core

@[expose] public section

/-! What it means that a function of a program meets a claim. -/

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

/-- The program has a function of this name and these types. Whatever it is
given, it does nothing that is undefined and comes to an end; that end is a
return, not a panic, and `holds` is true of what it gives back. -/
def Meets (p : Program) (name : String) (params : List MirTy) (ret : MirTy)
    (holds : List Val → Val → Prop) : Prop :=
  ∃ (i : DefId) (body : Body),
    Trusted.MirSemantics.getElem? p.bodies i = some body ∧
    stringBeq body.identity name = true ∧
    bodyMatchesContractSignature body ⟨false, params, ret⟩ = true ∧
    (∃ q : Query, ValidEntryArgsV2 body q) ∧
    ∀ q : Query, ValidEntryArgsV2 body q →
      SatisfiesPostV2 (entryProgForBody p i) q (fun out =>
        ∃ value memory, out = .returned ⟨value, memory⟩ ∧ holds q.args value) ∧
      ¬ DivergesV2 (entryProgForBody p i) q

abbrev n8 : MirTy := .int .i8 false
abbrev n32 : MirTy := .int .i32 false
abbrev n64 : MirTy := .int .i64 false
abbrev size : MirTy := .int .isize false

abbrev value (v : ScalarVal) : Nat := v.bits.toNat

end Spec

end
