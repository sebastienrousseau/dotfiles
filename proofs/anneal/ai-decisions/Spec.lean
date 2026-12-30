-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
module
prelude
public import Trusted.MirSemantics
public import Spec.Returns
public import Init.Prelude
public import Init.Core

@[expose] public section

/-! What must hold of the decisions of `dot ai`
(`defaults/dot_local/share/dot-ai-tui/src/decide.rs`), whatever they are given.

A claim says what may and may not happen; it does not repeat the code. Each one
also says that the call returns, for every argument there is: it neither stops
the program nor runs on without end. -/

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

namespace Access
abbrev supervised : Nat := 0
abbrev edits : Nat := 1
abbrev auto : Nat := 2
abbrev full : Nat := 3
end Access

namespace Call
abbrev read : Nat := 0
abbrev edit : Nat := 1
end Call

namespace Said
abbrev nothing : Nat := 0
abbrev once : Nat := 1
abbrev session : Nat := 2
abbrev decline : Nat := 3
end Said

namespace Told
abbrev cancel : Nat := 0
abbrev allowOnce : Nat := 1
abbrev allowAlways : Nat := 2
abbrev rejectOnce : Nat := 3
abbrev rejectAlways : Nat := 4
end Told

namespace Thread
abbrev idle : Nat := 0
abbrev working : Nat := 1
abbrev asking : Nat := 2
abbrev failed : Nat := 3
end Thread

/-! ## The claims, on numbers and flags -/

namespace Claim

/-- Nothing passes without a question but full access, or a read or an edit
that stays inside the project while edits are allowed; and those do pass. -/
def passesUnasked (access kind : Nat) (leaves passes : Bool) : Prop :=
  (passes = true → access = Access.full ∨
    (access = Access.edits ∧ leaves = false ∧ (kind = Call.read ∨ kind = Call.edit))) ∧
  (access = Access.full → passes = true) ∧
  (access = Access.edits → leaves = false → kind = Call.read → passes = true) ∧
  (access = Access.edits → leaves = false → kind = Call.edit → passes = true)

/-- A file never gives full access; what it holds is kept otherwise, and what
is no access at all asks for everything. -/
def accessFromDisk (kept access : Nat) : Prop :=
  access ≠ Access.full ∧
  (kept < Access.full → access = kept) ∧
  (Access.full ≤ kept → access = Access.supervised)

/-- The agent is told no more than the person said. -/
def verdict (said : Nat) (once always : Bool) (told : Nat) : Prop :=
  told ≤ Told.rejectAlways ∧
  -- Nothing is allowed without a yes, and "this time" is not "from now on".
  (told = Told.allowOnce → (said = Said.once ∨ said = Said.session) ∧ once = true) ∧
  (told = Told.allowAlways → said = Said.session ∧ always = true) ∧
  -- Nothing is refused for good that can be refused for this time.
  (told = Told.rejectOnce → said = Said.decline ∧ once = true) ∧
  (told = Told.rejectAlways → said = Said.decline ∧ once = false ∧ always = true) ∧
  -- What was said is passed on where the agent offers it.
  (said = Said.once → once = true → told = Told.allowOnce) ∧
  (said = Said.session → always = true → told = Told.allowAlways) ∧
  (said = Said.session → once = true → told ≠ Told.cancel) ∧
  (said = Said.decline → (once = true ∨ always = true) → told ≠ Told.cancel)

/-- A letter counts only for a question in sight for 700 ms, with the keys in
an empty box and no other letter for 300 ms; and then it does count. -/
def isDeliberate (inSight ready : Bool) (shown quiet : Nat) (counts : Bool) : Prop :=
  counts = true ↔ inSight = true ∧ ready = true ∧ 700 ≤ shown ∧ 300 ≤ quiet

/-- No letter allows anything before 700 ms in sight and 300 ms of quiet, `y`
never allows more than this time, `a` only what the agent offers, and `n` is a
no at once. -/
def answer (letter : Nat) (lasting inSight ready : Bool) (shown quiet said : Nat) : Prop :=
  said ≤ Said.decline ∧
  (said = Said.once ∨ said = Said.session →
    inSight = true ∧ ready = true ∧ 700 ≤ shown ∧ 300 ≤ quiet) ∧
  (said = Said.once → letter = 'y'.toNat) ∧
  (said = Said.session → letter = 'a'.toNat ∧ lasting = true) ∧
  (said = Said.decline ↔ letter = 'n'.toNat ∧ inSight = true ∧ ready = true) ∧
  (inSight = true → ready = true → 700 ≤ shown → 300 ≤ quiet →
    (letter = 'y'.toNat → said = Said.once) ∧
    (letter = 'a'.toNat → lasting = true → said = Said.session))

/-- The question counts as read once it was opened, or when all its lines are
beside the answers. -/
def isRead (opened : Bool) (lines room : Nat) (read : Bool) : Prop :=
  (read = true → opened = true ∨ lines ≤ room) ∧
  (opened = true → read = true) ∧
  (lines ≤ room → read = true)

/-- Nothing that allows is taken before the question was read; a no always is. -/
def opensFirst (said : Nat) (read opens : Bool) : Prop :=
  (opens = false → said = Said.decline ∨ read = true) ∧
  (said = Said.decline → opens = false) ∧
  (read = true → opens = false)

/-- A click allows nothing before the question was in sight for 700 ms; a no
counts at once. -/
def mayClick (said shown : Nat) (counts : Bool) : Prop :=
  (counts = true → said = Said.decline ∨ 700 ≤ shown) ∧
  (said = Said.decline → counts = true) ∧
  (700 ≤ shown → counts = true)

/-- A turn runs while the agent works or waits for an answer, and only then. -/
def isBusy (state : Nat) (busy : Bool) : Prop :=
  busy = true ↔ state = Thread.working ∨ state = Thread.asking

/-- A turn is over when it ran before and does not now. -/
def isOver (before after : Nat) (over : Bool) : Prop :=
  over = true ↔ (before = Thread.working ∨ before = Thread.asking) ∧
    after ≠ Thread.working ∧ after ≠ Thread.asking

/-- The bell never calls one who looks on. It calls once for a question, and
at the end of a turn, and for nothing else. -/
def rings (before after : Nat) (seen calls : Bool) : Prop :=
  (seen = true → calls = false) ∧
  (before = after → calls = false) ∧
  (seen = false → before ≠ Thread.asking → after = Thread.asking → calls = true) ∧
  (seen = false → before = Thread.working ∨ before = Thread.asking →
    after = Thread.idle ∨ after = Thread.failed → calls = true) ∧
  (after = Thread.working → calls = false) ∧
  (before ≠ Thread.working → before ≠ Thread.asking → after ≠ Thread.asking → calls = false)

/-- A running turn asks as long as a question is left and works otherwise; a
turn that is over does not start again. -/
def stateWithQuestions (state left next : Nat) : Prop :=
  (state = Thread.working ∨ state = Thread.asking →
    (0 < left → next = Thread.asking) ∧ (left = 0 → next = Thread.working)) ∧
  (state ≠ Thread.working → state ≠ Thread.asking → next = state)

/-- A message goes out by itself only if one waits and the turn before it went
well and was not stopped. -/
def sendsTheNext (state : Nat) (stopped : Bool) (waiting : Nat) (sends : Bool) : Prop :=
  sends = true ↔ state = Thread.idle ∧ stopped = false ∧ 0 < waiting

/-- An open question comes before all else, then a failure, then a result that
was not seen; 0 is nothing. -/
def urgency (state : Nat) (unseen : Bool) (place : Nat) : Prop :=
  place ≤ 4 ∧
  (place = 1 ↔ state = Thread.asking) ∧
  (place = 2 ↔ state = Thread.failed) ∧
  (place = 4 ↔ state = Thread.working) ∧
  (place = 3 → unseen = true) ∧
  (place = 0 → unseen = false)

/-- In the list an open question stands before all else, whether or not it was
seen, and nothing that was seen stands among what needs the person. A failure
nobody saw stands before a result nobody saw, and those before an agent at
work; 4 is all that is at rest. -/
def turnInList (state : Nat) (unseen : Bool) (turn : Nat) : Prop :=
  turn ≤ 4 ∧
  (turn = 0 ↔ state = Thread.asking) ∧
  (turn = 3 ↔ state = Thread.working) ∧
  (turn = 1 ↔ state = Thread.failed ∧ unseen = true) ∧
  (turn = 2 → unseen = true) ∧
  (turn = 4 → unseen = false)

end Claim

/-! ## The claims, on what the program is given and gives back -/

def passesUnasked : List Val → Val → Prop
  | [.scalar access, .scalar kind, .bool leaves], .bool r =>
    Claim.passesUnasked (value access) (value kind) leaves r
  | _, _ => False

def accessFromDisk : List Val → Val → Prop
  | [.scalar kept], .scalar r => Claim.accessFromDisk (value kept) (value r)
  | _, _ => False

def verdict : List Val → Val → Prop
  | [.scalar said, .bool once, .bool always], .scalar r =>
    Claim.verdict (value said) once always (value r)
  | _, _ => False

def isDeliberate : List Val → Val → Prop
  | [.bool inSight, .bool ready, .scalar shown, .scalar quiet], .bool r =>
    Claim.isDeliberate inSight ready (value shown) (value quiet) r
  | _, _ => False

def answer : List Val → Val → Prop
  | [.scalar letter, .bool lasting, .bool inSight, .bool ready, .scalar shown, .scalar quiet],
      .scalar r =>
    Claim.answer (value letter) lasting inSight ready (value shown) (value quiet) (value r)
  | _, _ => False

def mayClick : List Val → Val → Prop
  | [.scalar said, .scalar shown], .bool r => Claim.mayClick (value said) (value shown) r
  | _, _ => False

def sendsTheNext : List Val → Val → Prop
  | [.scalar state, .bool stopped, .scalar waiting], .bool r =>
    Claim.sendsTheNext (value state) stopped (value waiting) r
  | _, _ => False

def stateWithQuestions : List Val → Val → Prop
  | [.scalar state, .scalar left], .scalar r =>
    Claim.stateWithQuestions (value state) (value left) (value r)
  | _, _ => False

def isBusy : List Val → Val → Prop
  | [.scalar state], .bool r => Claim.isBusy (value state) r
  | _, _ => False

def urgency : List Val → Val → Prop
  | [.scalar state, .bool unseen], .scalar r => Claim.urgency (value state) unseen (value r)
  | _, _ => False

def turnInList : List Val → Val → Prop
  | [.scalar state, .bool unseen], .scalar r => Claim.turnInList (value state) unseen (value r)
  | _, _ => False

def isRead : List Val → Val → Prop
  | [.bool opened, .scalar lines, .scalar room], .bool r =>
    Claim.isRead opened (value lines) (value room) r
  | _, _ => False

def opensFirst : List Val → Val → Prop
  | [.scalar said, .bool read], .bool r => Claim.opensFirst (value said) read r
  | _, _ => False

def isOver : List Val → Val → Prop
  | [.scalar before, .scalar after], .bool r => Claim.isOver (value before) (value after) r
  | _, _ => False

def rings : List Val → Val → Prop
  | [.scalar before, .scalar after, .bool seen], .bool r =>
    Claim.rings (value before) (value after) seen r
  | _, _ => False

noncomputable def specs : Specs := ContractSpecs [
  entry "rust-path-v1::passes_unasked" [n8, n8, .bool] .bool passesUnasked,
  entry "rust-path-v1::access_from_disk" [n8] n8 accessFromDisk,
  entry "rust-path-v1::verdict" [n8, .bool, .bool] n8 verdict,
  entry "rust-path-v1::is_deliberate" [.bool, .bool, n32, n32] .bool isDeliberate,
  entry "rust-path-v1::answer" [n32, .bool, .bool, .bool, n32, n32] n8 answer,
  entry "rust-path-v1::is_read" [.bool, size, size] .bool isRead,
  entry "rust-path-v1::opens_first" [n8, .bool] .bool opensFirst,
  entry "rust-path-v1::may_click" [n8, n32] .bool mayClick,
  entry "rust-path-v1::sends_the_next" [n8, .bool, size] .bool sendsTheNext,
  entry "rust-path-v1::state_with_questions" [n8, size] n8 stateWithQuestions,
  entry "rust-path-v1::is_busy" [n8] .bool isBusy,
  entry "rust-path-v1::is_over" [n8, n8] .bool isOver,
  entry "rust-path-v1::rings" [n8, n8, .bool] .bool rings,
  entry "rust-path-v1::urgency" [n8, .bool] n8 urgency,
  entry "rust-path-v1::turn_in_list" [n8, .bool] n8 turnInList]

end Spec

end
