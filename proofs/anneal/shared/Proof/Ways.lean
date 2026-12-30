-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Spec
import Init.Omega
import Init.ByCases
import Init.RCases
import Init.PropLemmas
import Init.Data.Bool
import Init.Data.BitVec.Basic
import Init.Data.Nat.Lemmas
import Init.Data.Int.Order
import Proof.Values
public import Anneal.MirSymExec.SymTree
public import Anneal.MirWp.Scalars
import Anneal.MirTotal.Ops

@[expose] public section

/-! What every proof needs: the shape of the arguments a function can be
entered with, and what the comparisons and sums of the program's own numbers
are as natural numbers. -/

namespace Proof.Ways

open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp Anneal.MirSymExec Anneal.MirTotal
open Proof.Values

theorem args_nil {vs : List Val} (h : checkArgsMatch vs [] = true) : vs = [] := by
  cases vs with
  | nil => rfl
  | cons v vs => cases h

theorem args_number {vs : List Val} {w : IntWidth} {tys : List MirTy}
    (h : checkArgsMatch vs (.int w false :: tys) = true) :
    ∃ b rest, vs = .scalar ⟨w, false, b⟩ :: rest ∧ b.toNat < intWidthModulus w ∧
      checkArgsMatch rest tys = true := by
  cases vs with
  | nil => cases h
  | cons v vs =>
    have ⟨hv, hr⟩ := both h
    have ⟨b, e, l⟩ := number_of_typed (type_of_checked hv)
    exact ⟨b, vs, by rw [e], l, hr⟩

theorem args_flag {vs : List Val} {tys : List MirTy}
    (h : checkArgsMatch vs (.bool :: tys) = true) :
    ∃ b rest, vs = .bool b :: rest ∧ checkArgsMatch rest tys = true := by
  cases vs with
  | nil => cases h
  | cons v vs =>
    have ⟨hv, hr⟩ := both h
    have ⟨b, e⟩ := flag_of_typed (type_of_checked hv)
    exact ⟨b, vs, by rw [e], hr⟩

/-! ## Symbolic numbers -/

theorem decoded {w : IntWidth} {b : BitVec 128} (l : b.toNat < intWidthModulus w) :
    decodeScalarComp ⟨w, false, b⟩ = Int.ofNat b.toNat := by
  rw [decodeScalarComp_eq, decodeScalar_unsigned_of_lt l]

/-- `s` stands for an unsigned number of its own width. -/
def Sound (env : SymEnv) (s : SymScalar) : Prop :=
  (s.eval env).width = s.width ∧ (s.eval env).signed = false ∧
    (s.eval env).bits.toNat < intWidthModulus s.width

/-- The number `s` stands for. -/
noncomputable def number (env : SymEnv) (s : SymScalar) : Nat := (s.eval env).bits.toNat

/-- The values a function is entered with, by their place. -/
def envOf : List Val → Nat → Val
  | [], _ => .unit
  | v :: _, 0 => v
  | _ :: vs, i + 1 => envOf vs i

theorem eval_first {w : IntWidth} {b : BitVec 128} {rest : List Val}
    (l : b.toNat < intWidthModulus w) :
    (SymScalar.var 0 w false).eval (envOf (.scalar ⟨w, false, b⟩ :: rest)) = ⟨w, false, b⟩ := by
  unfold SymScalar.eval envOf
  dsimp only
  rw [truncateBitsComp_eq, truncateBits_of_toNat_lt l]

theorem eval_next {w : IntWidth} {i : Nat} {v : Val} {rest : List Val} :
    (SymScalar.var (i + 1) w false).eval (envOf (v :: rest)) =
      (SymScalar.var i w false).eval (envOf rest) := rfl

theorem flag_first {b : Bool} {rest : List Val} :
    (SymBool.var 0).eval (envOf (.bool b :: rest)) = b := rfl

theorem flag_next {i : Nat} {v : Val} {rest : List Val} :
    (SymBool.var (i + 1)).eval (envOf (v :: rest)) = (SymBool.var i).eval (envOf rest) := rfl

theorem eval_not {env : SymEnv} {b : SymBool} : b.not.eval env = !b.eval env :=
  Eq.trans rfl rfl

theorem eval_same {env : SymEnv} {b c : SymBool} :
    (SymBool.bin .eq b c).eval env = (b.eval env == c.eval env) := by
  show (match evalBinOpComp .eq (.bool (b.eval env)) (.bool (c.eval env)) with
    | .ok (.bool r) => r
    | _ => false) = _
  rw [evalBinOpComp_eq]
  rfl

theorem eval_lit {env : SymEnv} {w : IntWidth} {b : BitVec 128}
    (l : b.toNat < intWidthModulus w) :
    (SymScalar.lit ⟨w, false, b⟩).eval env = ⟨w, false, b⟩ := by
  unfold SymScalar.eval
  dsimp only
  rw [truncateBitsComp_eq, truncateBits_of_toNat_lt l]

theorem width_var {i : Nat} {w : IntWidth} {s : Bool} : (SymScalar.var i w s).width = w :=
  Eq.trans rfl rfl
theorem width_lit {v : ScalarVal} : (SymScalar.lit v).width = v.width := Eq.trans rfl rfl

theorem sound_first {w : IntWidth} {b : BitVec 128} {rest : List Val}
    (l : b.toNat < intWidthModulus w) :
    Sound (envOf (.scalar ⟨w, false, b⟩ :: rest)) (.var 0 w false) := by
  unfold Sound
  rw [eval_first l]
  exact ⟨rfl, rfl, l⟩

theorem sound_next {w : IntWidth} {i : Nat} {v : Val} {rest : List Val} :
    Sound (envOf (v :: rest)) (.var (i + 1) w false) =
      Sound (envOf rest) (.var i w false) := Eq.trans rfl rfl

theorem sound_lit {env : SymEnv} {w : IntWidth} {b : BitVec 128}
    (l : b.toNat < intWidthModulus w) : Sound env (.lit ⟨w, false, b⟩) := by
  unfold Sound
  rw [eval_lit l]
  exact ⟨rfl, rfl, l⟩

section
variable {env : SymEnv} {l r : SymScalar}

theorem same_width (w : IntWidth) :
    (!(intWidthBeqComp w w && boolBeqComp false false)) = false := by cases w <;> rfl

theorem int_eq (a b : Nat) : ((a : Int) = (b : Int)) = (a = b) := by
  apply propext; omega

theorem cmp_eq (hl : Sound env l) (hr : Sound env r) (hw : l.width = r.width) :
    (SymBool.cmp .eq l r).eval env = decide (number env l = number env r) := by
  unfold SymBool.eval evalBinOpComp
  unfold Sound at hl hr
  unfold number
  rw [← hw] at hr
  generalize l.eval env = x at hl ⊢
  generalize r.eval env = y at hr ⊢
  obtain ⟨wx, sx, bx⟩ := x
  obtain ⟨wy, sy, by'⟩ := y
  obtain ⟨rfl, rfl, lx⟩ := hl
  obtain ⟨rfl, rfl, ly⟩ := hr
  simp only at lx ly
  simp only [decoded lx, decoded ly, binOpIsShiftComp, same_width, intBeqComp_eq_beq]
  rw [Bool.eq_iff_iff]
  constructor <;> (intro h; simp at h ⊢; omega)

theorem cmp_ne (hl : Sound env l) (hr : Sound env r) (hw : l.width = r.width) :
    (SymBool.cmp .ne l r).eval env = decide (number env l ≠ number env r) := by
  unfold SymBool.eval evalBinOpComp
  unfold Sound at hl hr
  unfold number
  rw [← hw] at hr
  generalize l.eval env = x at hl ⊢
  generalize r.eval env = y at hr ⊢
  obtain ⟨wx, sx, bx⟩ := x
  obtain ⟨wy, sy, by'⟩ := y
  obtain ⟨rfl, rfl, lx⟩ := hl
  obtain ⟨rfl, rfl, ly⟩ := hr
  simp only at lx ly
  simp only [decoded lx, decoded ly, binOpIsShiftComp, same_width, intBeqComp_eq_beq]
  rw [Bool.eq_iff_iff]
  constructor <;> (intro h; simp at h ⊢; omega)

theorem cmp_lt (hl : Sound env l) (hr : Sound env r) (hw : l.width = r.width) :
    (SymBool.cmp .lt l r).eval env = decide (number env l < number env r) := by
  unfold SymBool.eval evalBinOpComp
  unfold Sound at hl hr
  unfold number
  rw [← hw] at hr
  generalize l.eval env = x at hl ⊢
  generalize r.eval env = y at hr ⊢
  obtain ⟨wx, sx, bx⟩ := x
  obtain ⟨wy, sy, by'⟩ := y
  obtain ⟨rfl, rfl, lx⟩ := hl
  obtain ⟨rfl, rfl, ly⟩ := hr
  simp only at lx ly
  simp only [decoded lx, decoded ly, binOpIsShiftComp, same_width, intBltComp_eq_dec]
  rw [Bool.eq_iff_iff]
  constructor <;> (intro h; simp at h ⊢; omega)

theorem cmp_le (hl : Sound env l) (hr : Sound env r) (hw : l.width = r.width) :
    (SymBool.cmp .le l r).eval env = decide (number env l ≤ number env r) := by
  unfold SymBool.eval evalBinOpComp
  unfold Sound at hl hr
  unfold number
  rw [← hw] at hr
  generalize l.eval env = x at hl ⊢
  generalize r.eval env = y at hr ⊢
  obtain ⟨wx, sx, bx⟩ := x
  obtain ⟨wy, sy, by'⟩ := y
  obtain ⟨rfl, rfl, lx⟩ := hl
  obtain ⟨rfl, rfl, ly⟩ := hr
  simp only at lx ly
  simp only [decoded lx, decoded ly, binOpIsShiftComp, same_width, intBleComp_eq_dec]
  rw [Bool.eq_iff_iff]
  constructor <;> (intro h; simp at h ⊢; omega)

theorem cmp_gt (hl : Sound env l) (hr : Sound env r) (hw : l.width = r.width) :
    (SymBool.cmp .gt l r).eval env = decide (number env r < number env l) := by
  unfold SymBool.eval evalBinOpComp
  unfold Sound at hl hr
  unfold number
  rw [← hw] at hr
  generalize l.eval env = x at hl ⊢
  generalize r.eval env = y at hr ⊢
  obtain ⟨wx, sx, bx⟩ := x
  obtain ⟨wy, sy, by'⟩ := y
  obtain ⟨rfl, rfl, lx⟩ := hl
  obtain ⟨rfl, rfl, ly⟩ := hr
  simp only at lx ly
  simp only [decoded lx, decoded ly, binOpIsShiftComp, same_width, intBltComp_eq_dec]
  rw [Bool.eq_iff_iff]
  constructor <;> (intro h; simp at h ⊢; omega)

theorem cmp_ge (hl : Sound env l) (hr : Sound env r) (hw : l.width = r.width) :
    (SymBool.cmp .ge l r).eval env = decide (number env r ≤ number env l) := by
  unfold SymBool.eval evalBinOpComp
  unfold Sound at hl hr
  unfold number
  rw [← hw] at hr
  generalize l.eval env = x at hl ⊢
  generalize r.eval env = y at hr ⊢
  obtain ⟨wx, sx, bx⟩ := x
  obtain ⟨wy, sy, by'⟩ := y
  obtain ⟨rfl, rfl, lx⟩ := hl
  obtain ⟨rfl, rfl, ly⟩ := hr
  simp only at lx ly
  simp only [decoded lx, decoded ly, binOpIsShiftComp, same_width, intBleComp_eq_dec]
  rw [Bool.eq_iff_iff]
  constructor <;> (intro h; simp at h ⊢; omega)

end

theorem modulus_i8 : intWidthModulus .i8 = 256 := Eq.trans rfl rfl
theorem modulus_i32 : intWidthModulus .i32 = 4294967296 := Eq.trans rfl rfl
theorem modulus_i64 : intWidthModulus .i64 = 18446744073709551616 := Eq.trans rfl rfl
theorem modulus_isize : intWidthModulus .isize = 18446744073709551616 := Eq.trans rfl rfl

/-! ## From the tree of a function to its contract -/

open Anneal.MirSymExecCall Anneal.MirSymExec.SymTree

/-- `P` holds of all arguments of the types `types`. -/
def ForAll : List MirTy → (List Val → Prop) → Prop
  | [], P => P []
  | .bool :: types, P => ∀ b, ForAll types (fun rest => P (.bool b :: rest))
  | .int w false :: types, P =>
    ∀ b : BitVec 128, b.toNat < intWidthModulus w →
      ForAll types (fun rest => P (.scalar ⟨w, false, b⟩ :: rest))
  | _, _ => False

theorem of_forAll {types : List MirTy} (P : List Val → Prop) {args : List Val}
    (h : ForAll types P) (hv : checkArgsMatch args types = true) : P args := by
  induction types generalizing P args with
  | nil => cases args_nil hv; exact h
  | cons ty types ih =>
    cases ty with
    | bool =>
      obtain ⟨b, rest, rfl, hr⟩ := args_flag hv
      exact ih (fun rest => P (.bool b :: rest)) (h b) hr
    | int w s =>
      cases s with
      | true => exact h.elim
      | false =>
        obtain ⟨b, rest, rfl, l, hr⟩ := args_number hv
        exact ih (fun rest => P (.scalar ⟨w, false, b⟩ :: rest)) (h b l) hr
    | _ => exact h.elim

/-- The arguments a function is followed with: a name for each. -/
def named (i : Nat) : List MirTy → List SymVal
  | [] => []
  | .bool :: types => .bool (.var i) :: named (i + 1) types
  | .int w s :: types => .scalar (.var i w s) :: named (i + 1) types
  | _ :: types => .conc .unit :: named (i + 1) types

/-- A function that is safe to call satisfies `Spec.returns holds` when every
way through it ends in a value of which `holds` is true. -/
theorem returns_of_tree {p : Program} {i : DefId} {body : Body} {types : List MirTy}
    {t : SymPathTree} {holds : List Val → Val → Prop}
    (hBody : Trusted.MirSemantics.getElem? p.bodies i = some body)
    (hAdm : BodyStaticAdmitted p body = true)
    (hTypes : (body.locals.drop 1).take body.argumentCount = types)
    (hTree : symProgExecTree (entryProgForBody p i) [] 200
      (symProgEntry i body (named 0 types)) = some t)
    (h : ForAll types (fun args =>
      (named 0 types).map (SymVal.eval (envOf args)) = args ∧
        SymTreeHolds (entryProgForBody p i) (envOf args) (holds args) t)) :
    BodyContractSatisfied p i body (Spec.returns holds) := by
  subst hTypes
  exact bodyContractSatisfied_of_symProgExecTree hBody hAdm hTree
    (fun args hv _ => ⟨envOf args, (of_forAll _ h hv).1,
      (of_forAll _ h hv).2.mono (fun _ _ => trivial)⟩)
    (fun args hv _ => ⟨envOf args, (of_forAll _ h hv).1, (of_forAll _ h hv).2⟩)

/-- A function that satisfies a contract without a condition runs without a
fault whatever it is given. -/
theorem verified {p : Program} {i : DefId} {body : Body} {holds : List Val → Val → Prop}
    (safe : body.isUnsafe = false) (h : BodyContractSatisfied p i body (Spec.returns holds))
    (condition : List Val → Prop) : BodyVerified p i body condition :=
  ⟨h.1, h.2.1, fun args hv _ =>
    (h.2.2 args hv).1 (fun isNot => by rw [safe] at isNot; cases isNot)⟩

/-- An entry of the specification is met by body `i`, which can be called. -/
theorem entry_met {p : Program} {i : DefId} {body : Body} {name : String}
    {types : List MirTy} {ret : MirTy} {holds : List Val → Val → Prop} (args : List Val)
    (h : BodyContractSatisfied p i body (Spec.returns holds))
    (hName : stringBeq body.identity name = true)
    (hType : bodyMatchesContractSignature body ⟨false, types, ret⟩ = true)
    (hArgs : checkArgsMatch args ((body.locals.drop 1).take body.argumentCount) = true) :
    bodySatisfiesContractEntry p (Spec.entry name types ret holds) :=
  ⟨i, body, h.1, hName, hType, h, fun _ => ⟨args, hArgs, fun _ => trivial, trivial⟩⟩

/-- Follows the function through its program: what is left is, for all
arguments, what comes out at the end of each way. -/
macro "follow" types:term : tactic => `(tactic| (
  refine returns_of_tree (types := $types) (t := ?t) rfl rfl rfl ?tree ?_
  case tree => conv => lhs; reduce
  dsimp only [ForAll, Spec.n8, Spec.n32, Spec.n64, Spec.size, SymTreeHolds]
  try simp only [modulus_i8, modulus_i32, modulus_i64, modulus_isize]))

/-- Says each way's conditions and its result as numbers and flags. -/
macro "in_numbers" "[" ds:Lean.Parser.Tactic.simpLemma,* "]" : tactic => `(tactic| (
  simp [*, $ds,*, named, List.map, SymVal.eval, eval_first, eval_next, flag_first, flag_next,
    eval_lit, eval_not, eval_same,
    cmp_eq, cmp_lt, cmp_gt, cmp_ge, cmp_le, cmp_ne, sound_first, sound_next, sound_lit,
    width_var, width_lit, number,
    modulus_i8, modulus_i32, modulus_i64, modulus_isize, condsHold, Spec.value]))

end Proof.Ways

end
