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
public import Proof.Numbers
public import Spec.Meets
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

/-! How a function is followed step by step to its return, and what that proves
of it. -/

set_option linter.unusedSimpArgs false

namespace Proof.Steps

open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp Proof.Values

/-! ## From the steps of a function to its claim -/

/-- `P` holds of all arguments of the types `types`. -/
def ForAll : List MirTy → (List Val → Prop) → Prop
  | [], P => P []
  | .bool :: types, P => ∀ b, ForAll types (fun rest => P (.bool b :: rest))
  | .int w false :: types, P =>
    ∀ n : Nat, n < intWidthModulus w → ForAll types (fun rest => P (num w n :: rest))
  | _, _ => False

theorem number_of_checked {v : Val} {w : IntWidth} (h : checkValV2 v (.int w false) = true) :
    ∃ n, v = num w n ∧ n < intWidthModulus w := by
  have h : checkVal v (.int w false) = true := by
    cases v with
    | scalar sv => unfold checkValV2 at h; exact h
    | _ => simp [checkValV2] at h
  have ⟨b, e, l⟩ := number_of_typed (type_of_checked h)
  refine ⟨b.toNat, ?_, l⟩
  have same : kept b.toNat = b := by
    apply bitVec_eq_of_toNat_eq
    exact small l
  rw [e]
  show _ = Val.scalar ⟨w, false, kept b.toNat⟩
  rw [same]

theorem flag_of_checked {v : Val} (h : checkValV2 v .bool = true) : ∃ b, v = .bool b := by
  cases v with
  | bool b => exact ⟨b, rfl⟩
  | _ => simp [checkValV2] at h

theorem of_forAll {types : List MirTy} (P : List Val → Prop) {args : List Val}
    (h : ForAll types P) (hv : checkArgsMatchV2 args types = true) : P args := by
  induction types generalizing P args with
  | nil =>
    cases args with
    | nil => exact h
    | cons v vs => cases hv
  | cons ty types ih =>
    cases args with
    | nil => cases hv
    | cons v vs =>
      have ⟨hv, hr⟩ := both hv
      cases ty with
      | bool =>
        obtain ⟨b, rfl⟩ := flag_of_checked hv
        exact ih (fun rest => P (.bool b :: rest)) (h b) hr
      | int w s =>
        cases s with
        | true => exact h.elim
        | false =>
          obtain ⟨n, rfl, l⟩ := number_of_checked hv
          exact ih (fun rest => P (num w n :: rest)) (h n l) hr
      | _ => exact h.elim

/-- Body `i` comes to an end whatever it is given, and `holds` is true of it. -/
def Returns (p : Program) (i : DefId) (body : Body) (holds : List Val → Val → Prop) : Prop :=
  Trusted.MirSemantics.getElem? p.bodies i = some body ∧
  BodyStaticAdmittedV2 p body = true ∧
  ∀ q : Query, ValidEntryArgsV2 body q →
    SatisfiesPostV2 (entryProgForBody p i) q (fun out =>
      ∃ value memory, out = .returned ⟨value, memory⟩ ∧ holds q.args value) ∧
    ¬ DivergesV2 (entryProgForBody p i) q

theorem returns_of_runs {p : Program} {i : DefId} {body : Body} {types : List MirTy}
    {holds : List Val → Val → Prop}
    (hBody : Trusted.MirSemantics.getElem? p.bodies i = some body)
    (hAdm : BodyStaticAdmittedV2 p body = true)
    (hTypes : (body.locals.drop 1).take body.argumentCount = types)
    (h : ∀ calls memory, ForAll types (fun args =>
      RunsV2 (entryProgForBody p i) (fun out =>
        ∃ value memory, out = .returned ⟨value, memory⟩ ∧ holds args value)
        ⟨[⟨i, 0, 0, initLocalsLoop body args 0 body.locals, none, none, none⟩], calls, memory⟩)) :
    Returns p i body holds := by
  subst hTypes
  refine ⟨hBody, hAdm, fun q hv => ?_⟩
  have start := initStateV2_ok_of_admitted (p := entryProgForBody p i) hBody hAdm hv
  have matched : checkArgsMatchV2 q.args ((body.locals.drop 1).take body.argumentCount) = true :=
    hv.2.1
  have runs := of_forAll _ (h q.callerMem (entryMemoryForArgsV2 q.callerMem
    ((body.locals.drop 1).take body.argumentCount) q.args)) matched
  have ⟨fuel, run⟩ := execProgV2_of_runsV2 start runs
  have all := wellFormed_and_spec_of_execV2_base _ _ fuel _ run
  exact ⟨all.1, all.2.1⟩

theorem meets {p : Program} {i : DefId} {body : Body} {name : String} {types : List MirTy}
    {ret : MirTy} {holds : List Val → Val → Prop} (h : Returns p i body holds)
    (hName : stringBeq body.identity name = true)
    (hType : bodyMatchesContractSignature body ⟨false, types, ret⟩ = true)
    (args : List Val) (hv : ValidEntryArgsV2 body { args := args }) :
    Spec.Meets p name types ret holds :=
  ⟨i, body, h.1, hName, hType, ⟨_, hv⟩, h.2.2⟩

theorem verified {p : Program} {i : DefId} {body : Body} {holds : List Val → Val → Prop}
    (h : Returns p i body holds) (condition : Query → Prop) :
    BodyVerifiedV2 p i body condition :=
  ⟨h.1, h.2.1, fun q hv _ => (h.2.2 q hv).1.1⟩

/-- Shows that a function can be given these arguments. -/
macro "admitted" : tactic => `(tactic| with_unfolding_all exact ⟨rfl, rfl, rfl, rfl, rfl⟩)

/-- Settles what is known of the numbers in a step. -/
macro "known" : tactic => `(tactic| simp (maxDischargeDepth := 6) only [*, written, checked,
  checked_flag, checked_unit, checked_none, checked_some, decoded, sub_stops,
  add_stops, mul_stops, less_fits, product_fits, plus_fits, times_fits, over_fits, eq_num,
  ne_num, lt_num, le_num,
  gt_num, ge_num, mul_num, sub_num, div_num, checked_sub, checked_sub_none, Nat.reduceLT,
  modulus_i8, modulus_i32, modulus_i64, modulus_isize])

/-- Works out a single step. -/
macro "work_out" : tactic => `(tactic| (
  (conv => lhs; reduce) <;>
  (try known) <;>
  (conv => lhs; reduce) <;>
  (try (erw [pick_false ?small]; case small => known)) <;>
  (conv => lhs; reduce) <;>
  exact rfl))

/-- A step that works out `x op y` and keeps the outcome. It goes by the names
of its parts and not by calculation: with a number of the program in it, the
kernel would take minutes to check the calculation. -/
theorem step_of_operator {p : Program} {body : Body} {bb : BasicBlock} {i : DefId}
    {b n : Nat} {l l₁ l₂ l₃ : List LocalSlot} {calls : CallerMemory} {memory : MemoryState}
    {place : Option Place} {after : Option BasicBlockId} {callers : List FrameState}
    {to : LocalId} {op : BinOp} {x y : Operand} {ty : MirTy} {u v r : Val}
    (hBody : Trusted.MirSemantics.getElem? p.bodies i = some body)
    (hBlock : Trusted.MirSemantics.getElem? body.basicBlocks b = some bb)
    (hStep : Trusted.MirSemantics.getElem? bb.statements n =
      some (.assign ⟨to, []⟩ (.binaryOp op x y)))
    (hType : placeStaticTyV2 body.locals ⟨to, []⟩ = some ty)
    (hOp : (match op with | .offset => false | _ => true) = true)
    (hLeft : evalPrimitiveOperandV2 body.locals l memory x = .ok (u, l₁, memory))
    (hRight : evalPrimitiveOperandV2 body.locals l₁ memory y = .ok (v, l₂, memory))
    (hValue : evalBinOp op u v = .ok r)
    (hCheck : checkValV2 r ty = true)
    (hKeep : (match Trusted.MirSemantics.getElem? l₂ to with
      | some (.immediate _) => setElem? l₂ to (.immediate (some r))
      | _ => none) = some l₃) :
    evalStepV2 p ⟨⟨i, b, n, l, none, place, after⟩ :: callers, calls, memory⟩ =
      .step ⟨⟨i, b, n + 1, l₃, none, place, after⟩ :: callers, calls, memory⟩ := by
  refine evalStepV2_assign_local_callers (f := ⟨i, b, n, l, none, place, after⟩) hBody hBlock
    hStep hType (v := r) (l1 := l₂) (m1 := memory) ?_ ?_ ?_
  · unfold evalRvalueV2
    cases op with
    | offset => cases hOp
    | _ => dsimp only; rw [hLeft]; dsimp only; rw [hRight]; dsimp only; rw [hValue]
  · unfold writePlaceDestV2
    rw [hCheck]
    split at hKeep
    · next h => dsimp only; rw [h]; dsimp only; rw [hKeep]; rfl
    · cases hKeep
  · cases op with
    | offset => cases hOp
    | _ => rfl

/-- What a number written in the program stands for. -/
theorem constant {types : List MirTy} {l : List LocalSlot} {memory : MemoryState}
    {w : IntWidth} {n : Nat} (h : n < intWidthModulus w) :
    evalPrimitiveOperandV2 types l memory
      (.constant ⟨.int w false, .scalar (BitVec.ofNat 128 n)⟩) = .ok (num w n, l, memory) := by
  have same : truncateBits w (BitVec.ofNat 128 n) = BitVec.ofNat 128 n :=
    truncateBits_of_toNat_lt (by
      show (kept n).toNat < _
      rw [small h]; exact h)
  unfold evalPrimitiveOperandV2 evalOperandToSlotV2
  dsimp only
  unfold evalConstLit
  dsimp only
  rw [same, bne_self_eq_false]
  rfl

/-- Works out a number of the program, or what a variable holds. -/
macro "operand" : tactic => `(tactic| first
  | (refine constant ?fits; case fits => known)
  | ((conv => lhs; reduce) <;> exact rfl))

/-- Follows the program over an operator. -/
macro "operator" : tactic => `(tactic| (
  refine runsV2_step (step_of_operator (u := ?u) (v := ?v) (r := ?r) (l₁ := ?l₁) (l₂ := ?l₂)
    (l₃ := ?l₃) rfl rfl rfl rfl rfl ?left ?right ?value ?check ?keep) ?rest
  case left => operand
  case right => operand
  case value => known <;> exact rfl
  case check => known
  case keep => (conv => lhs; reduce) <;> exact rfl))

/-- Follows the program by one step, unless it is at its end or at a condition
that is not known yet. -/
macro "one_step" : tactic => `(tactic| first
  | operator
  | (refine runsV2_step (s' := ?after) ?now ?rest
     case now => work_out))

/-- Follows the program to its end, or to a condition that is not known yet. -/
macro "follow_on" : tactic => `(tactic| repeat one_step)

/-- Follows the program from its last condition until it returns. -/
macro "to_the_end" : tactic => `(tactic| (
  follow_on
  refine runsV2_done (out := ?out) ?now ?post
  case now => work_out
  refine ⟨_, _, rfl, ?_⟩))

/-- Says what came out as numbers and flags. -/
macro "in_numbers" "[" ds:Lean.Parser.Tactic.simpLemma,* "]" : tactic => `(tactic| (
  simp only [$ds,*, Spec.value]
  try simp (maxDischargeDepth := 6) only [held_i8, held_i32, held_i64, less_fits, product_fits,
  plus_fits, times_fits,
    over_fits, Nat.reduceLT, *]
  try simp only [isEq, isLt, decide_eq_true_eq, decide_eq_false_iff_not] at *
  try simp only [less, plus, times, product, over, modulus_i8, modulus_i32, modulus_i64,
  modulus_isize,
    reduceCtorEq, true_iff, false_iff, false_implies, true_implies, forall_const, false_or,
    or_false, true_or, or_true, and_self,
    implies_true, and_true, true_and] at *))

/-- Starts to follow a function whose arguments have these types. -/
macro "enter" types:term : tactic => `(tactic| (
  refine returns_of_runs (types := $types) ?body ?admitted rfl ?_
  case body => with_unfolding_all rfl
  case admitted => with_unfolding_all rfl
  intro calls memory
  dsimp only [ForAll, Spec.n8, Spec.n32, Spec.n64, Spec.size]
  try simp only [modulus_i8, modulus_i32, modulus_i64, modulus_isize]))

end Proof.Steps

end
