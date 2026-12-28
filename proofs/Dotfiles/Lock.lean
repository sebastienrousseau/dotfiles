/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# One holder at a time

`lib/dot/lock.sh`: `_dot_lock_take`, `_dot_lock_reclaim`, and the caller's
removal of the link. Any number of processes, interleaved in any way.

Assumed of the system: `ln -s` creates a link or fails, and `mv` renames one,
in one step; a process that ended does not come back under its number. The
look at the renamed links and at the link itself is one step here, though the
shell reads them one after the other.
-/

namespace Dotfiles.Lock

inductive Phase | idle | looking | holding | dead
  deriving DecidableEq, Repr

/-- `link` is whom the lock names. `moved k` is the renamed link number `k`,
while it is the only one that names its holder. -/
structure Machine where
  phase : Nat → Phase
  link : Option Nat
  moved : Nat → Option Nat

def set {β : Type} (f : Nat → β) (i : Nat) (x : β) : Nat → β := fun j => if j = i then x else f j

/-- No renamed link names a running process other than `i`. -/
def clear (m : Machine) (i : Nat) : Prop := ∀ k p, m.moved k = some p → p = i ∨ m.phase p = .dead

inductive Step : Machine → Machine → Prop
  /-- `ln -s $$ LINK` -/
  | make (m : Machine) (i : Nat) : m.phase i = .idle → m.link = none →
      Step m { m with link := some i, phase := set m.phase i .looking }
  | hold (m : Machine) (i : Nat) : m.phase i = .looking → m.link = some i → clear m i →
      Step m { m with phase := set m.phase i .holding }
  /-- It did not get the lock, and removed its own link if that was there. -/
  | giveUp (m : Machine) (i : Nat) : m.phase i = .looking →
      Step m { m with phase := set m.phase i .idle, link := if m.link = some i then none else m.link }
  /-- The caller ends its work and removes the link, whoever it names. -/
  | release (m : Machine) (i : Nat) : m.phase i = .holding →
      Step m { m with phase := set m.phase i .idle, link := none }
  /-- A reclaimer renames the link, whoever it names by now. -/
  | move (m : Machine) (k : Nat) : m.moved k = none →
      Step m { m with moved := set m.moved k m.link, link := none }
  /-- It puts back a link that names another than it expected. -/
  | putBack (m : Machine) (k p : Nat) : m.moved k = some p → m.link = none →
      Step m { m with link := some p, moved := set m.moved k none }
  /-- It drops one that names a dead process. -/
  | drop (m : Machine) (k p : Nat) : m.moved k = some p → m.phase p = .dead →
      Step m { m with moved := set m.moved k none }
  /-- Any process is killed, wherever it is. -/
  | die (m : Machine) (i : Nat) : Step m { m with phase := set m.phase i .dead }

inductive Reachable : Machine → Prop
  /-- Any leftovers of dead processes may be there. -/
  | first (m : Machine) : (∀ i, m.phase i = .idle ∨ m.phase i = .dead) → Reachable m
  | next {m m' : Machine} : Reachable m → Step m m' → Reachable m'

/-- A holder is named somewhere, always. -/
def named (m : Machine) (i : Nat) : Prop := m.link = some i ∨ ∃ k, m.moved k = some i

theorem holders_are_named (m : Machine) (h : Reachable m) :
    (∀ i, m.phase i = .holding → named m i) ∧ ∀ i j, m.phase i = .holding → m.phase j = .holding → i = j := by
  induction h with
  | first m h =>
    refine ⟨fun i hi => ?_, fun i _ hi => ?_⟩ <;> rcases h i with h | h <;> rw [h] at hi <;> cases hi
  | @next m _ _ st ih =>
    obtain ⟨h1, h2⟩ := ih
    -- A step that makes nobody a holder keeps the second part.
    have keep : ∀ {i : Nat} {q : Phase}, q ≠ .holding → ∀ {j : Nat}, set m.phase i q j = .holding →
        m.phase j = .holding ∧ j ≠ i := by
      intro i q hq j hj
      unfold set at hj
      split at hj
      · exact absurd hj hq
      · next hne => exact ⟨hj, hne⟩
    cases st with
    | make i hi hl =>
      refine ⟨fun j hj => ?_, fun a b ha hb => h2 a b (keep (by decide) ha).1 (keep (by decide) hb).1⟩
      rcases h1 j (keep (by decide) hj).1 with h | h
      · rw [hl] at h; cases h
      · exact .inr h
    | hold i hi hl hc =>
      have other : ∀ j, m.phase j = .holding → j = i := by
        intro j hj
        rcases h1 j hj with h | ⟨k, h⟩
        · rw [hl] at h; exact (Option.some.inj h).symm
        · rcases hc k j h with h | h
          · exact h
          · rw [hj] at h; cases h
      have all : ∀ j, set m.phase i .holding j = .holding → j = i := by
        intro j hj
        unfold set at hj
        split at hj
        · assumption
        · exact other j hj
      exact ⟨fun j hj => .inl (by rw [all j hj]; exact hl), fun a b ha hb => (all a ha).trans (all b hb).symm⟩
    | giveUp i hi =>
      refine ⟨fun j hj => ?_, fun a b ha hb => h2 a b (keep (by decide) ha).1 (keep (by decide) hb).1⟩
      obtain ⟨hj, hne⟩ := keep (by decide) hj
      rcases h1 j hj with h | h
      · refine .inl ?_
        show (if m.link = some i then none else m.link) = some j
        rw [h, ite_eq_right]
        exact fun e => hne (Option.some.inj e)
      · exact .inr h
    | release i hi =>
      refine ⟨fun j hj => ?_, fun a b ha hb => h2 a b (keep (by decide) ha).1 (keep (by decide) hb).1⟩
      obtain ⟨hj, hne⟩ := keep (by decide) hj
      exact absurd (h2 j i hj hi) hne
    | move k hk =>
      refine ⟨fun j hj => ?_, h2⟩
      rcases h1 j hj with h | ⟨k', h⟩
      · exact .inr ⟨k, by simp only [set, ite_true]; exact h⟩
      · refine .inr ⟨k', ?_⟩
        have : k' ≠ k := by rintro rfl; rw [hk] at h; cases h
        simp only [set, this, ite_false]; exact h
    | putBack k p hk hl =>
      refine ⟨fun j hj => ?_, h2⟩
      rcases h1 j hj with h | ⟨k', h⟩
      · rw [hl] at h; cases h
      · by_cases e : k' = k
        · subst e; rw [hk] at h; exact .inl h
        · exact .inr ⟨k', by simp only [set, e, ite_false]; exact h⟩
    | drop k p hk hp =>
      refine ⟨fun j hj => ?_, h2⟩
      rcases h1 j hj with h | ⟨k', h⟩
      · exact .inl h
      · by_cases e : k' = k
        · subst e; rw [hk] at h; cases h; rw [hp] at hj; cases hj
        · exact .inr ⟨k', by simp only [set, e, ite_false]; exact h⟩
    | die i =>
      refine ⟨fun j hj => ?_, fun a b ha hb => h2 a b (keep (by decide) ha).1 (keep (by decide) hb).1⟩
      exact h1 j (keep (by decide) hj).1

/-- **At most one process holds a lock**, whoever starts, is killed or
reclaims a dead holder's lock, at any moment. -/
theorem at_most_one_holder (m : Machine) (h : Reachable m) (i j : Nat) (hi : m.phase i = .holding)
    (hj : m.phase j = .holding) : i = j := (holders_are_named m h).2 i j hi hj

/-! ## What one run answers -/

/-- What a run finds: whom the link names, whom the renamed links name.
`none` is a link that is not there. -/
structure Found where
  link : Option Nat
  moved : List Nat

inductive Answer | taken | busy
  deriving DecidableEq, Repr

/-- What is left of the renamed links when the look at them stops at the first
that names another running process: those of dead ones before it are gone. -/
def swept (alive : Nat → Bool) (me : Nat) : List Nat → List Nat
  | [] => []
  | p :: ps => if alive p then if p = me then p :: swept alive me ps else p :: ps else swept alive me ps

/-- `_dot_lock_take` in a run that is alone: `none` when it did not get it. -/
def take (alive : Nat → Bool) (me : Nat) (f : Found) : Option Found × Found :=
  match f.link with
  | some _ => (none, f)
  | none =>
    if f.moved.any fun p => alive p && p ≠ me then (none, ⟨none, swept alive me f.moved⟩)
    else let f := ⟨some me, swept alive me f.moved⟩; (some f, f)

/-- `dot_lock_link` in a run that is alone; three tries. -/
def lockLink (alive : Nat → Bool) (me : Nat) : Nat → Found → Answer × Found
  | 0, f => (.busy, f)
  | tries + 1, f =>
    match take alive me f with
    | (some f, _) => (.taken, f)
    | (none, f) =>
      match f.link with
      | some p => if alive p then (.busy, f) else lockLink alive me tries { f with link := none }
      | none => lockLink alive me tries f

/-- **A dead holder's lock can be taken**: when nobody named is running, a
run that is alone gets it by its second try. -/
theorem dead_holders_lock_can_be_taken (alive : Nat → Bool) (me : Nat) (f : Found) (tries : Nat)
    (hl : ∀ p, f.link = some p → alive p = false) (hm : ∀ p ∈ f.moved, alive p = false) :
    (lockLink alive me (tries + 2) f).1 = .taken ∧ (lockLink alive me (tries + 2) f).2.link = some me := by
  have free : ∀ n, lockLink alive me (n + 1) ⟨none, f.moved⟩ = (.taken, ⟨some me, swept alive me f.moved⟩) := by
    intro n
    have : (f.moved.any fun p => alive p && p ≠ me) = false :=
      List.any_eq_false.mpr fun p hp => by simp [hm p hp]
    simp only [lockLink, take, this, Bool.false_eq_true, ite_false]
  obtain ⟨link, moved⟩ := f
  cases link with
  | none => rw [free]; simp
  | some p =>
    have : lockLink alive me (tries + 2) ⟨some p, moved⟩ = lockLink alive me (tries + 1) ⟨none, moved⟩ := by
      rw [lockLink]; simp [take, hl p rfl]
    rw [this, free]; simp

/-- A running holder keeps it, and the link goes on naming that holder. -/
theorem running_holder_keeps_it (alive : Nat → Bool) (me p tries : Nat) (moved : List Nat) (h : alive p = true) :
    lockLink alive me (tries + 1) ⟨some p, moved⟩ = (.busy, ⟨some p, moved⟩) := by
  simp [lockLink, take, h]

end Dotfiles.Lock
