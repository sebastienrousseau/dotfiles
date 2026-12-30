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

/-! Each decision of `dot ai` keeps its claim: `follow` works out every way
through the program, and what is left is a statement about numbers and flags. -/

set_option maxRecDepth 100000

namespace Proof

theorem passes_unasked :
    BodyContractSatisfied Captured.program 0 Captured.body_0 (returns Spec.passesUnasked) := by
  follow [n8, n8, .bool]
  intro a la b lb c
  in_numbers [Spec.passesUnasked]
  cases c <;> simp [Claim.passesUnasked, Access.edits, Access.full, Call.read, Call.edit] <;> omega

theorem access_from_disk :
    BodyContractSatisfied Captured.program 1 Captured.body_1 (returns Spec.accessFromDisk) := by
  follow [n8]
  intro a la
  in_numbers [Spec.accessFromDisk]
  simp [Claim.accessFromDisk, Access.supervised, Access.full] <;> omega

theorem verdict :
    BodyContractSatisfied Captured.program 2 Captured.body_2 (returns Spec.verdict) := by
  follow [n8, .bool, .bool]
  intro a la b c
  in_numbers [Spec.verdict]
  cases b <;> cases c <;>
    simp [Claim.verdict, Said.once, Said.session, Said.decline, Told.cancel, Told.allowOnce,
      Told.allowAlways, Told.rejectOnce, Told.rejectAlways] <;>
    omega

theorem is_deliberate :
    BodyContractSatisfied Captured.program 3 Captured.body_3 (returns Spec.isDeliberate) := by
  follow [.bool, .bool, n32, n32]
  intro a b c lc d ld
  in_numbers [Spec.isDeliberate]
  cases a <;> cases b <;> simp [Claim.isDeliberate] <;> omega

theorem answer :
    BodyContractSatisfied Captured.program 4 Captured.body_4 (returns Spec.answer) := by
  follow [n32, .bool, .bool, .bool, n32, n32]
  intro a la b c d e le f lf
  in_numbers [Spec.answer]
  cases b <;> cases c <;> cases d <;>
    simp [Claim.answer, Said.once, Said.session, Said.decline] <;>
    omega

theorem is_read :
    BodyContractSatisfied Captured.program 5 Captured.body_5 (returns Spec.isRead) := by
  follow [.bool, size, size]
  intro a b lb c lc
  in_numbers [Spec.isRead]
  cases a <;> simp [Claim.isRead] <;> omega

theorem opens_first :
    BodyContractSatisfied Captured.program 6 Captured.body_6 (returns Spec.opensFirst) := by
  follow [n8, .bool]
  intro a la b
  in_numbers [Spec.opensFirst]
  cases b <;> simp [Claim.opensFirst, Said.decline] <;> omega

theorem may_click :
    BodyContractSatisfied Captured.program 7 Captured.body_7 (returns Spec.mayClick) := by
  follow [n8, n32]
  intro a la b lb
  in_numbers [Spec.mayClick]
  simp [Claim.mayClick, Said.decline] <;> omega

theorem sends_the_next :
    BodyContractSatisfied Captured.program 12 Captured.body_12 (returns Spec.sendsTheNext) := by
  follow [n8, .bool, size]
  intro a la b c lc
  in_numbers [Spec.sendsTheNext]
  cases b <;> simp [Claim.sendsTheNext, Thread.idle] <;> omega

theorem state_with_questions :
    BodyContractSatisfied Captured.program 11 Captured.body_11
      (returns Spec.stateWithQuestions) := by
  follow [n8, size]
  intro a la b lb
  in_numbers [Spec.stateWithQuestions]
  simp [Claim.stateWithQuestions, Thread.working, Thread.asking] <;> omega

theorem is_busy :
    BodyContractSatisfied Captured.program 8 Captured.body_8 (returns Spec.isBusy) := by
  follow [n8]
  intro a la
  in_numbers [Spec.isBusy]
  simp [Claim.isBusy, Thread.working, Thread.asking] <;> omega

theorem is_over :
    BodyContractSatisfied Captured.program 9 Captured.body_9 (returns Spec.isOver) := by
  follow [n8, n8]
  intro a la b lb
  in_numbers [Spec.isOver]
  simp [Claim.isOver, Thread.working, Thread.asking] <;> omega

theorem rings :
    BodyContractSatisfied Captured.program 10 Captured.body_10 (returns Spec.rings) := by
  follow [n8, n8, .bool]
  intro a la b lb c
  in_numbers [Spec.rings]
  cases c <;>
    simp [Claim.rings, Thread.idle, Thread.working, Thread.asking, Thread.failed] <;> omega

theorem urgency :
    BodyContractSatisfied Captured.program 13 Captured.body_13 (returns Spec.urgency) := by
  follow [n8, .bool]
  intro a la b
  in_numbers [Spec.urgency]
  cases b <;> simp [Claim.urgency, Thread.working, Thread.asking, Thread.failed] <;> omega

theorem turn_in_list :
    BodyContractSatisfied Captured.program 14 Captured.body_14 (returns Spec.turnInList) := by
  follow [n8, .bool]
  intro a la b
  in_numbers [Spec.turnInList]
  cases b <;> simp [Claim.turnInList, Thread.working, Thread.asking, Thread.failed] <;> omega

/-! ## All of them -/

def zero (w : IntWidth) : Val := .scalar ⟨w, false, 0⟩

theorem each (i : DefId) (body : Body)
    (found : Trusted.MirSemantics.getElem? Captured.program.bodies i = some body) :
    BodyVerified Captured.program i body (specs.safety body.identity) := by
  match i, found with
  | 0, found => cases found; exact verified rfl passes_unasked _
  | 1, found => cases found; exact verified rfl access_from_disk _
  | 2, found => cases found; exact verified rfl verdict _
  | 3, found => cases found; exact verified rfl is_deliberate _
  | 4, found => cases found; exact verified rfl answer _
  | 5, found => cases found; exact verified rfl is_read _
  | 6, found => cases found; exact verified rfl opens_first _
  | 7, found => cases found; exact verified rfl may_click _
  | 8, found => cases found; exact verified rfl is_busy _
  | 9, found => cases found; exact verified rfl is_over _
  | 10, found => cases found; exact verified rfl rings _
  | 11, found => cases found; exact verified rfl state_with_questions _
  | 12, found => cases found; exact verified rfl sends_the_next _
  | 13, found => cases found; exact verified rfl urgency _
  | 14, found => cases found; exact verified rfl turn_in_list _
  | _ + 15, found => cases found

theorem property : specs.property Captured.program :=
  ⟨rfl,
    entry_met [zero .i8, zero .i8, .bool false] passes_unasked rfl rfl rfl,
    entry_met [zero .i8] access_from_disk rfl rfl rfl,
    entry_met [zero .i8, .bool false, .bool false] verdict rfl rfl rfl,
    entry_met [.bool false, .bool false, zero .i32, zero .i32] is_deliberate rfl rfl rfl,
    entry_met [zero .i32, .bool false, .bool false, .bool false, zero .i32, zero .i32]
      answer rfl rfl rfl,
    entry_met [.bool false, zero .isize, zero .isize] is_read rfl rfl rfl,
    entry_met [zero .i8, .bool false] opens_first rfl rfl rfl,
    entry_met [zero .i8, zero .i32] may_click rfl rfl rfl,
    entry_met [zero .i8, .bool false, zero .isize] sends_the_next rfl rfl rfl,
    entry_met [zero .i8, zero .isize] state_with_questions rfl rfl rfl,
    entry_met [zero .i8] is_busy rfl rfl rfl,
    entry_met [zero .i8, zero .i8] is_over rfl rfl rfl,
    entry_met [zero .i8, zero .i8, .bool false] rings rfl rfl rfl,
    entry_met [zero .i8, .bool false] urgency rfl rfl rfl,
    entry_met [zero .i8, .bool false] turn_in_list rfl rfl rfl,
    trivial⟩

public theorem verify : Expected.claim :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, each, property⟩

end Proof
