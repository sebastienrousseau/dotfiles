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

/-! Each part of the window keeps its claim: `follow` works out every way
through the program, and what is left is a statement about numbers and flags. -/

set_option maxRecDepth 100000

namespace Proof

theorem rank :
    BodyContractSatisfied Captured.program 0 Captured.body_0 (returns Spec.rank) := by
  follow [.bool, .bool]
  intro a b
  in_numbers [Spec.rank]
  cases a <;> cases b <;> simp [Claim.rank] <;> omega

theorem has_room :
    BodyContractSatisfied Captured.program 1 Captured.body_1 (returns Spec.hasRoom) := by
  follow [size, size]
  intro a la b lb
  in_numbers [Spec.hasRoom]
  simp [Claim.hasRoom] <;> omega

theorem panel :
    BodyContractSatisfied Captured.program 2 Captured.body_2 (returns Spec.panel) := by
  follow [size, .bool]
  intro a la b
  in_numbers [Spec.panel]
  cases b <;> simp [Claim.panel] <;> omega

theorem head :
    BodyContractSatisfied Captured.program 3 Captured.body_3 (returns Spec.head) := by
  follow [size]
  intro a la
  in_numbers [Spec.head]
  simp [Claim.head] <;> omega

theorem foot :
    BodyContractSatisfied Captured.program 4 Captured.body_4 (returns Spec.foot) := by
  follow [size, .bool]
  intro a la b
  in_numbers [Spec.foot]
  cases b <;> simp [Claim.foot] <;> omega

theorem joined :
    BodyContractSatisfied Captured.program 5 Captured.body_5 (returns Spec.joined) := by
  follow [.bool, .bool, .bool]
  intro a b c
  in_numbers [Spec.joined]
  cases a <;> cases b <;> cases c <;> simp [Claim.joined]

theorem later :
    BodyContractSatisfied Captured.program 6 Captured.body_6 (returns Spec.later) := by
  follow [n64, n64]
  intro a la b lb
  in_numbers [Spec.later]
  simp [Claim.later] <;> omega

/-! ## All of them -/

def zero (w : IntWidth) : Val := .scalar ⟨w, false, 0⟩

theorem each (i : DefId) (body : Body)
    (found : Trusted.MirSemantics.getElem? Captured.program.bodies i = some body) :
    BodyVerified Captured.program i body (specs.safety body.identity) := by
  match i, found with
  | 0, found => cases found; exact verified rfl rank _
  | 1, found => cases found; exact verified rfl has_room _
  | 2, found => cases found; exact verified rfl panel _
  | 3, found => cases found; exact verified rfl head _
  | 4, found => cases found; exact verified rfl foot _
  | 5, found => cases found; exact verified rfl joined _
  | 6, found => cases found; exact verified rfl later _
  | _ + 7, found => cases found

theorem property : specs.property Captured.program :=
  ⟨rfl,
    entry_met [.bool false, .bool false] rank rfl rfl rfl,
    entry_met [zero .isize, zero .isize] has_room rfl rfl rfl,
    entry_met [zero .isize, .bool false] panel rfl rfl rfl,
    entry_met [zero .isize] head rfl rfl rfl,
    entry_met [zero .isize, .bool false] foot rfl rfl rfl,
    entry_met [.bool false, .bool false, .bool false] joined rfl rfl rfl,
    entry_met [zero .i64, zero .i64] later rfl rfl rfl,
    trivial⟩

public theorem verify : Expected.claim :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, each, property⟩

end Proof
