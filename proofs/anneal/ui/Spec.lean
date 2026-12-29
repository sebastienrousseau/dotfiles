-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Spec.Meets
public import Init.Prelude
public import Init.Core

@[expose] public section

/-! What must hold of the decisions of `dot-ui`
(`defaults/dot_local/share/dot-ui/src/decide.rs`), whatever they are given.

A claim says what may and may not come out; it does not repeat the code. -/

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

/-! ## The claims, on numbers and flags -/

namespace Claim

/-- Between its limits, and unchanged where it was there already. -/
def within (value least most result : Nat) : Prop :=
  (least ≤ most → least ≤ result ∧ result ≤ most) ∧
  (least ≤ value → value ≤ most → result = value) ∧
  (value < least → result = least) ∧
  (least ≤ value → most < value → result = most)

/-- A list has 3 to 20 rows, and the four around it are left free where the
window has room for three. -/
def listRows (height rows : Nat) : Prop :=
  3 ≤ rows ∧ rows ≤ 20 ∧
  (height ≤ 7 → rows = 3) ∧
  (7 ≤ height → height ≤ 24 → rows + 4 = height) ∧
  (24 ≤ height → rows = 20)

/-- One step at most, never past the first line, and downward never past the
last. -/
def cursorAfter (cursor count : Nat) (downward : Bool) (next : Nat) : Prop :=
  (downward = false → (cursor = 0 → next = 0) ∧ (0 < cursor → next + 1 = cursor)) ∧
  (downward = true → (0 < count → next < count) ∧ (count = 0 → next = 0) ∧
    (cursor + 1 < count → next = cursor + 1) ∧
    (0 < count → count ≤ cursor + 1 → next + 1 = count))

/-- The cursor is in sight, and nothing moves while it was already. -/
def firstShown (top cursor rows first : Nat) : Prop :=
  0 < rows → cursor + 1 < 2 ^ 64 →
    first ≤ cursor ∧ cursor < first + rows ∧
    (top ≤ cursor → cursor < top + rows → first = top)

/-- The bar is full when all is done, and never before; until then it shows no
less than is done, and at most one cell more. -/
def filled (current total cells : Nat) : Prop :=
  cells ≤ 24 ∧
  (cells = 24 ↔ total ≤ current) ∧
  (current < total → current * 24 < (cells + 1) * total) ∧
  (current < total → current * 24 < 2 ^ 64 → cells * total ≤ current * 24) ∧
  (current < total → cells * total ≤ current * 24 + total)

/-- Every step is shown but one that does not apply. -/
def isShown (state : Nat) (shown : Bool) : Prop :=
  shown = true ↔ state ≠ 5

/-- At the end nothing runs any more; what still did counts as left out, never
as done, and every other state stays. -/
def stateAtTheEnd (state last : Nat) : Prop :=
  last ≠ 0 ∧ (state = 0 → last = 2) ∧ (state ≠ 0 → last = state)

end Claim

/-! ## The claims, on what the program is given and gives back -/

def within : List Val → Val → Prop
  | [.scalar v, .scalar least, .scalar most], .scalar r =>
    Claim.within (value v) (value least) (value most) (value r)
  | _, _ => False

def listRows : List Val → Val → Prop
  | [.scalar height], .scalar r =>
    Claim.listRows (value height) (value r)
  | _, _ => False

def cursorAfter : List Val → Val → Prop
  | [.scalar cursor, .scalar count, .bool downward], .scalar r =>
    Claim.cursorAfter (value cursor) (value count) downward (value r)
  | _, _ => False

def firstShown : List Val → Val → Prop
  | [.scalar top, .scalar cursor, .scalar rows], .scalar r =>
    Claim.firstShown (value top) (value cursor) (value rows) (value r)
  | _, _ => False

def filled : List Val → Val → Prop
  | [.scalar current, .scalar total], .scalar r =>
    Claim.filled (value current) (value total) (value r)
  | _, _ => False

def isShown : List Val → Val → Prop
  | [.scalar state], .bool r =>
    Claim.isShown (value state) r
  | _, _ => False

def stateAtTheEnd : List Val → Val → Prop
  | [.scalar state], .scalar r =>
    Claim.stateAtTheEnd (value state) (value r)
  | _, _ => False

def claims (p : Program) : Prop :=
  Meets p "rust-path-v1::within" [size, size, size] size within ∧
  Meets p "rust-path-v1::list_rows" [size] size listRows ∧
  Meets p "rust-path-v1::cursor_after" [size, size, .bool] size cursorAfter ∧
  Meets p "rust-path-v1::first_shown" [size, size, size] size firstShown ∧
  Meets p "rust-path-v1::filled" [n64, n64] n64 filled ∧
  Meets p "rust-path-v1::is_shown" [n8] .bool isShown ∧
  Meets p "rust-path-v1::state_at_the_end" [n8] n8 stateAtTheEnd

def specs : SpecsV2 where
  property := claims

end Spec

end
