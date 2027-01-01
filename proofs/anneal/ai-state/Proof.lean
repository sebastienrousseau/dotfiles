-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Expected
import Proof.Ways
import Init.Omega
import Init.ByCases
import Init.RCases
import Init.PropLemmas
import Init.Data.Bool
import Init.Data.BitVec.Basic
import Init.Data.Nat.Lemmas
import Init.Data.Int.Order
import Anneal.MirSymExec.SymTree
open Trusted.MirAst Trusted.MirSemantics Anneal.MirSymExec
open Anneal.MirSymExecCall Anneal.MirSymExec.SymTree
open Spec Proof.Ways Anneal.MirWp

/-! What the rest of `dot` is told keeps its claim: `follow` works out every way
through the program, and what is left is a statement about numbers and flags. -/

set_option maxRecDepth 100000

namespace Proof

theorem told :
    BodyContractSatisfied Captured.program 0 Captured.body_0 (returns Spec.told) := by
  follow [n8, .bool]
  intro a la b
  in_numbers [Spec.told]
  cases b <;> simp [Claim.told, Thread.idle, Thread.failed, Thread.gone] <;> omega

theorem asks_around :
    BodyContractSatisfied Captured.program 1 Captured.body_1 (returns Spec.asksAround) := by
  follow [.bool, .bool, .bool]
  intro a b c
  in_numbers [Spec.asksAround]
  cases a <;> cases b <;> cases c <;> simp [Claim.asksAround]

/-! ## All of them -/

def zero (w : IntWidth) : Val := .scalar ⟨w, false, 0⟩

theorem each (i : DefId) (body : Body)
    (found : Trusted.MirSemantics.getElem? Captured.program.bodies i = some body) :
    BodyVerified Captured.program i body (specs.safety body.identity) := by
  match i, found with
  | 0, found => cases found; exact verified rfl told _
  | 1, found => cases found; exact verified rfl asks_around _
  | _ + 2, found => cases found

theorem property : specs.property Captured.program :=
  ⟨rfl,
    entry_met [zero .i8, .bool false] told rfl rfl rfl,
    entry_met [.bool false, .bool false, .bool false] asks_around rfl rfl rfl,
    trivial⟩

public theorem verify : Expected.claim :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, each, property⟩

end Proof
