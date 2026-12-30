-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Spec.Meets
public import Init.Prelude
public import Init.Core

@[expose] public section

/-! What must hold of the numbers of `dot ai`
(`defaults/dot_local/share/dot-ai-tui/src/decide.rs`), whatever they are given.

A claim says what may and may not come out; it does not repeat the code. -/

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

/-! ## The claims, on numbers and flags -/

namespace Claim

/-- Never more than has gone by: the first tick may come at once. Exact as
long as it fits, and then the most there is. -/
def milliseconds (ticks time : Nat) : Prop :=
  time ≤ (ticks - 1) * 100 ∧
  ((ticks - 1) * 100 < 2 ^ 32 → time = (ticks - 1) * 100) ∧
  (2 ^ 32 ≤ (ticks - 1) * 100 → time = 2 ^ 32 - 1)

/-- A share of a hundred: exact, rounded down, as long as a hundredfold fits;
beyond that, never too small and at most 1 too large. -/
def percent (used size share : Nat) : Prop :=
  share ≤ 100 ∧
  (size = 0 → share = 0) ∧
  (0 < size → size ≤ used → share = 100) ∧
  (used < size → used * 100 < (share + 1) * size) ∧
  (used < size → used * 100 < 2 ^ 64 → share * size ≤ used * 100) ∧
  (used < size → share * size ≤ used * 100 + size)

/-- Between its limits, and unchanged where it was there already. -/
def within (value least most result : Nat) : Prop :=
  (least ≤ most → least ≤ result ∧ result ≤ most) ∧
  (least ≤ value → value ≤ most → result = value) ∧
  (value < least → result = least) ∧
  (least ≤ value → most < value → result = most)

/-- The list never takes more than the window. Beside a conversation it is 24
to 34 wide and leaves it at least 46; it takes the whole window only while it
has the keys. -/
def sidebar (columns : Nat) (wanted keys : Bool) (width : Nat) : Prop :=
  width ≤ columns ∧
  (wanted = true → 80 ≤ columns → 24 ≤ width ∧ width ≤ 34 ∧ width + 46 ≤ columns) ∧
  (wanted = false ∨ columns < 80 → keys = true → width = columns) ∧
  (wanted = false ∨ columns < 80 → keys = false → width = 0)

/-- Never more than there is; all of it without a part, and a line less than
what the part leaves otherwise. -/
def beside (columns part left : Nat) : Prop :=
  left ≤ columns ∧
  (part = 0 → left = columns) ∧
  (0 < part → part < columns → left + part + 1 = columns) ∧
  (0 < part → columns ≤ part → left = 0)

/-- One to a hundred columns, with two free ones, or four from 60, and none
that is wasted below a hundred. -/
def text (main width : Nat) : Prop :=
  1 ≤ width ∧ width ≤ 100 ∧
  (3 ≤ main → main < 60 → width + 2 = main) ∧
  (60 ≤ main → main ≤ 104 → width + 4 = main) ∧
  (104 ≤ main → width = 100)

/-- The text stands in the middle, to within one column. -/
def margin (main text left : Nat) : Prop :=
  (text ≤ main → left * 2 + text ≤ main ∧ main ≤ left * 2 + text + 1) ∧
  (main ≤ text → left = 0)

/-- One row at least, ten at most, and no more than a fifth of the window. -/
def boxRows (rows used : Nat) : Prop :=
  1 ≤ used ∧ used ≤ 10 ∧ (used = 1 ∨ used * 5 ≤ rows) ∧ (rows < 55 → rows < (used + 1) * 5)

/-- As far up as there are rows out of sight. -/
def mostUp (all shown most : Nat) : Prop :=
  (shown ≤ all → most + shown = all) ∧ (all ≤ shown → most = 0)

/-- Never past an end, never the wrong way, and by as many rows as were asked
for where there are so many. -/
def scrolled (up rows : Nat) (upward : Bool) (most now : Nat) : Prop :=
  now ≤ most ∧
  (upward = true → (up + rows ≤ most → now = up + rows) ∧ (most ≤ up + rows → now = most)) ∧
  (upward = false → now ≤ up ∧ (up ≤ rows → now = 0) ∧
    (rows ≤ up → up ≤ most → now + rows = up))

/-- One at the end stays there, and one who has scrolled up is as far from the
last row as the new rows take it. -/
def keptInPlace (up before rows now : Nat) : Prop :=
  (up = 0 → now = 0) ∧
  (before = 0 → now = up) ∧
  (0 < up → 0 < before → up + rows < 2 ^ 64 →
    (before ≤ up + rows → now + before = up + rows) ∧ (up + rows ≤ before → now = 0))

/-- The chosen row is among those shown, and no row stays empty for it. -/
def firstShown (chosen shown first : Nat) : Prop :=
  first ≤ chosen ∧
  (0 < shown → chosen < first + shown) ∧
  (0 < shown → shown ≤ chosen → first + shown = chosen + 1) ∧
  (chosen < shown → first = 0)

/-- A limit of 0 is none. Any other is reached exactly when as much was used,
and stays reached whatever more is. -/
def isReached (used limit : Nat) (reached : Bool) : Prop :=
  (limit = 0 → reached = false) ∧
  (0 < limit → (reached = true ↔ limit ≤ used))

/-- What went to the disk is counted, up to the most there is, and nothing
else is. -/
def keptAfter (kept more : Nat) (written : Bool) (now : Nat) : Prop :=
  kept ≤ now ∧
  (written = false → now = kept) ∧
  (written = true → kept + more < 2 ^ 64 → now = kept + more) ∧
  (written = true → 2 ^ 64 ≤ kept + more → now = 2 ^ 64 - 1)

/-- A file is cut back only while it ends where this write ended, and by just
what this write put in. -/
def cutBack (length last written : Nat) : Option Nat → Prop
  | some to => 0 < written ∧ length = last ∧ to + written = last
  | none => written = 0 ∨ length ≠ last ∨ last < written

end Claim

/-! ## The claims, on what the program is given and gives back -/

def milliseconds : List Val → Val → Prop
  | [.scalar ticks], .scalar r =>
    Claim.milliseconds (value ticks) (value r)
  | _, _ => False

def percent : List Val → Val → Prop
  | [.scalar used, .scalar size], .scalar r => Claim.percent (value used) (value size) (value r)
  | _, _ => False

def within : List Val → Val → Prop
  | [.scalar v, .scalar least, .scalar most], .scalar r =>
    Claim.within (value v) (value least) (value most) (value r)
  | _, _ => False

def sidebar : List Val → Val → Prop
  | [.scalar columns, .bool wanted, .bool keys], .scalar r =>
    Claim.sidebar (value columns) wanted keys (value r)
  | _, _ => False

def beside : List Val → Val → Prop
  | [.scalar columns, .scalar part], .scalar r =>
    Claim.beside (value columns) (value part) (value r)
  | _, _ => False

def text : List Val → Val → Prop
  | [.scalar main], .scalar r =>
    Claim.text (value main) (value r)
  | _, _ => False

def margin : List Val → Val → Prop
  | [.scalar main, .scalar text], .scalar r =>
    Claim.margin (value main) (value text) (value r)
  | _, _ => False

def boxRows : List Val → Val → Prop
  | [.scalar rows], .scalar r => Claim.boxRows (value rows) (value r)
  | _, _ => False

def mostUp : List Val → Val → Prop
  | [.scalar all, .scalar shown], .scalar r =>
    Claim.mostUp (value all) (value shown) (value r)
  | _, _ => False

def scrolled : List Val → Val → Prop
  | [.scalar up, .scalar rows, .bool upward, .scalar most], .scalar r =>
    Claim.scrolled (value up) (value rows) upward (value most) (value r)
  | _, _ => False

def keptInPlace : List Val → Val → Prop
  | [.scalar up, .scalar before, .scalar rows], .scalar r =>
    Claim.keptInPlace (value up) (value before) (value rows) (value r)
  | _, _ => False

def firstShown : List Val → Val → Prop
  | [.scalar chosen, .scalar shown], .scalar r =>
    Claim.firstShown (value chosen) (value shown) (value r)
  | _, _ => False

def isReached : List Val → Val → Prop
  | [.scalar used, .scalar limit], .bool r => Claim.isReached (value used) (value limit) r
  | _, _ => False

def keptAfter : List Val → Val → Prop
  | [.scalar kept, .scalar more, .bool written], .scalar r =>
    Claim.keptAfter (value kept) (value more) written (value r)
  | _, _ => False

def cutBack : List Val → Val → Prop
  | [.scalar length, .scalar last, .scalar written], .optionVal none =>
    Claim.cutBack (value length) (value last) (value written) none
  | [.scalar length, .scalar last, .scalar written], .optionVal (some (.scalar r)) =>
    Claim.cutBack (value length) (value last) (value written) (some (value r))
  | _, _ => False

def claims (p : Program) : Prop :=
  Meets p "rust-path-v1::milliseconds" [n32] n32 milliseconds ∧
  Meets p "rust-path-v1::percent" [n64, n64] n64 percent ∧
  Meets p "rust-path-v1::within" [size, size, size] size within ∧
  Meets p "rust-path-v1::sidebar" [size, .bool, .bool] size sidebar ∧
  Meets p "rust-path-v1::beside" [size, size] size beside ∧
  Meets p "rust-path-v1::text" [size] size text ∧
  Meets p "rust-path-v1::margin" [size, size] size margin ∧
  Meets p "rust-path-v1::box_rows" [size] size boxRows ∧
  Meets p "rust-path-v1::most_up" [size, size] size mostUp ∧
  Meets p "rust-path-v1::scrolled" [size, size, .bool, size] size scrolled ∧
  Meets p "rust-path-v1::kept_in_place" [size, size, size] size keptInPlace ∧
  Meets p "rust-path-v1::first_shown" [size, size] size firstShown ∧
  Meets p "rust-path-v1::kept_after" [size, size, .bool] size keptAfter ∧
  Meets p "rust-path-v1::cut_back" [n64, n64, n64] (.option n64) cutBack ∧
  Meets p "rust-path-v1::is_reached" [n64, n64] .bool isReached

def specs : SpecsV2 where
  property := claims

end Spec

end
