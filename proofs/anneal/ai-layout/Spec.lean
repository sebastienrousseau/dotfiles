-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Spec.Returns
public import Init.Prelude
public import Init.Core

@[expose] public section

/-! What must hold of the shares of a window and of the order of the threads in
`dot ai` (`defaults/dot_local/share/dot-ai-tui/src/decide.rs`), and of what is
kept when two screens show one thread. Each claim also says that the call
returns, for every argument there is. -/

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

/-! ## The claims, on numbers and flags -/

namespace Claim

/-- Every pinned thread stands before every other, and a settled one behind
its own kind. -/
def rank (pinned settled : Bool) (place : Nat) : Prop :=
  place ≤ 3 ∧ (place < 2 ↔ pinned = true) ∧ (place % 2 = 1 ↔ settled = true)

/-- Something is shown from 24 columns by 10 rows. -/
def hasRoom (columns rows : Nat) (has : Bool) : Prop :=
  has = true ↔ 24 ≤ columns ∧ 10 ≤ rows

/-- The panel is 34 wide or not there, comes only when it is wanted, and
leaves the conversation at least 72 columns and a line between. -/
def panel (room : Nat) (wanted : Bool) (width : Nat) : Prop :=
  (width = 0 ∨ width = 34) ∧
  (width = 34 ↔ wanted = true ∧ 72 + 1 + 34 ≤ room)

/-- One to three rows, and few in a low window. -/
def head (rows used : Nat) : Prop :=
  1 ≤ used ∧ used ≤ 3 ∧ (rows < 24 → used = 1) ∧ (24 ≤ rows → used = 3)

/-- At most one row, and always one for a notice. -/
def foot (rows : Nat) (notice : Bool) (used : Nat) : Prop :=
  used ≤ 1 ∧ (notice = true → used = 1) ∧
  (notice = false → (used = 1 ↔ 16 ≤ rows))

/-- A flag changed here is kept, and one that was not is as the other screen
left it. -/
def joined (was ours theirs kept : Bool) : Prop :=
  (ours ≠ was → kept = ours) ∧ (ours = was → kept = theirs)

/-- One of the two times, and neither is later than it. -/
def later (ours theirs kept : Nat) : Prop :=
  ours ≤ kept ∧ theirs ≤ kept ∧ (kept = ours ∨ kept = theirs)

end Claim

/-! ## The claims, on what the program is given and gives back -/

def rank : List Val → Val → Prop
  | [.bool pinned, .bool settled], .scalar r => Claim.rank pinned settled (value r)
  | _, _ => False

def hasRoom : List Val → Val → Prop
  | [.scalar columns, .scalar rows], .bool r => Claim.hasRoom (value columns) (value rows) r
  | _, _ => False

def panel : List Val → Val → Prop
  | [.scalar room, .bool wanted], .scalar r => Claim.panel (value room) wanted (value r)
  | _, _ => False

def head : List Val → Val → Prop
  | [.scalar rows], .scalar r => Claim.head (value rows) (value r)
  | _, _ => False

def foot : List Val → Val → Prop
  | [.scalar rows, .bool notice], .scalar r => Claim.foot (value rows) notice (value r)
  | _, _ => False

def joined : List Val → Val → Prop
  | [.bool was, .bool ours, .bool theirs], .bool r => Claim.joined was ours theirs r
  | _, _ => False

def later : List Val → Val → Prop
  | [.scalar ours, .scalar theirs], .scalar r =>
    Claim.later (value ours) (value theirs) (value r)
  | _, _ => False

noncomputable def specs : Specs := ContractSpecs [
  entry "rust-path-v1::rank" [.bool, .bool] n8 rank,
  entry "rust-path-v1::has_room" [size, size] .bool hasRoom,
  entry "rust-path-v1::panel" [size, .bool] size panel,
  entry "rust-path-v1::head" [size] size head,
  entry "rust-path-v1::foot" [size, .bool] size foot,
  entry "rust-path-v1::joined" [.bool, .bool, .bool] .bool joined,
  entry "rust-path-v1::later" [n64, n64] n64 later]

end Spec

end
