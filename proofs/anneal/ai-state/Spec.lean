-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Spec.Returns
public import Init.Prelude
public import Init.Core

@[expose] public section

/-! What must hold of what `dot ai` tells the rest of `dot`, and asks the
terminal (`defaults/dot_local/share/dot-ai/src/decide.rs`), whatever it is
given. -/

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

namespace Thread
abbrev idle : Nat := 0
abbrev failed : Nat := 3
abbrev gone : Nat := 4
end Thread

namespace Claim

/-- An agent that works, asks or has failed is always told as it is, and one
at rest as long as it is here. Nothing else is told than these and "gone". -/
def told (state : Nat) (loaded : Bool) (says : Nat) : Prop :=
  says ≤ Thread.gone ∧
  (Thread.idle < state → state ≤ Thread.failed → says = state) ∧
  (state = Thread.idle → loaded = true → says = state) ∧
  (state = Thread.idle → loaded = false → says = Thread.gone) ∧
  (Thread.failed < state → says = Thread.gone)

/-- The terminal around is asked exactly by a screen in a tmux with colours,
and never for an echo, which would ask without end. -/
def asksAround (inTmux plain echo asks : Bool) : Prop :=
  asks = true ↔ inTmux = true ∧ plain = false ∧ echo = false

end Claim

def told : List Val → Val → Prop
  | [.scalar state, .bool loaded], .scalar r => Claim.told (value state) loaded (value r)
  | _, _ => False

def asksAround : List Val → Val → Prop
  | [.bool inTmux, .bool plain, .bool echo], .bool r => Claim.asksAround inTmux plain echo r
  | _, _ => False

noncomputable def specs : Specs := ContractSpecs [
  entry "rust-path-v1::told" [n8, .bool] n8 told,
  entry "rust-path-v1::asks_around" [.bool, .bool, .bool] .bool asksAround]

end Spec

end
