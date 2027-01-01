/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Where the program of an AI tool is found

`resolve_agent_bin` in `defaults/dot_local/bin/executable_dot-agent-session`:
the word `claude` in a shell. It looks on PATH, then in the folders where the
installers and mise put programs, and says which of them leads to nothing. On
a Mac it said "command not found" for a Claude whose link was dead, and for
one that `dot ai` could start.
-/

namespace Dotfiles.Find

/-- What a folder has under the name: nothing, a link to a program that is
gone, a file that cannot be run, or a program. -/
inductive Place
  | nothing | dead | plain | runs
deriving DecidableEq, Repr

inductive Answer
  /-- The program in that folder of PATH, counted from 0. -/
  | onPath (at_ : Nat)
  /-- The program in that one of the known folders. -/
  | known (at_ : Nat)
  /-- None, and the link in that known folder is dead: repair it. -/
  | repair (at_ : Nat)
  /-- None: install it. -/
  | missing
deriving DecidableEq, Repr

/-- The last dead link, as the loop leaves it in `broken`. -/
def lastDead (known : List Place) : Option Nat :=
  ((List.range known.length).filter fun i => known[i]? = some .dead).getLast?

def find (path known : List Place) : Answer :=
  match path.findIdx? (· = .runs) with
  | some i => .onPath i
  | none => match known.findIdx? (· = .runs) with
    | some i => .known i
    | none => match lastDead known with
      | some i => .repair i
      | none => .missing

def Answer.starts : Answer → Bool
  | .onPath _ | .known _ => true
  | _ => false

theorem findIdx?_none (l : List Place) : l.findIdx? (· = .runs) = none ↔ .runs ∉ l := by
  rw [List.findIdx?_eq_none_iff]
  constructor
  · intro h m
    simpa using h _ m
  · intro h x m
    simp only [decide_eq_false_iff_not]
    intro e
    exact h (e ▸ m)

/-- **A tool starts exactly when one of the places has it.** -/
theorem starts_iff (path known : List Place) :
    (find path known).starts = true ↔ .runs ∈ path ∨ .runs ∈ known := by
  unfold find
  cases hp : path.findIdx? (· = .runs) with
  | some i =>
    have : Place.runs ∈ path := by
      by_cases m : Place.runs ∈ path
      · exact m
      · rw [(findIdx?_none path).mpr m] at hp; cases hp
    simp [Answer.starts, this]
  | none =>
    have np := (findIdx?_none path).mp hp
    cases hk : known.findIdx? (· = .runs) with
    | some i =>
      have : Place.runs ∈ known := by
        by_cases m : Place.runs ∈ known
        · exact m
        · rw [(findIdx?_none known).mpr m] at hk; cases hk
      simp [Answer.starts, this]
    | none =>
      have nk := (findIdx?_none known).mp hk
      cases lastDead known <;> simp [Answer.starts, np, nk]

/-- **Whatever PATH the shell has,** a tool in a known folder starts: the
word works wherever `dot ai` works. -/
theorem path_does_not_matter (path known : List Place) (h : .runs ∈ known) :
    (find path known).starts = true := (starts_iff path known).mpr (.inr h)

/-- **Repair is the answer only for a dead link,** the one it names, and only
when nothing can be started. -/
theorem repair_names_a_dead_link (path known : List Place) (i : Nat)
    (h : find path known = .repair i) :
    known[i]? = some .dead ∧ .runs ∉ path ∧ .runs ∉ known := by
  have s : ¬ (find path known).starts = true := by rw [h]; simp [Answer.starts]
  rw [starts_iff, not_or] at s
  refine ⟨?_, s⟩
  unfold find at h
  rw [(findIdx?_none path).mpr s.1, (findIdx?_none known).mpr s.2] at h
  cases hd : lastDead known with
  | none => rw [hd] at h; cases h
  | some j =>
    rw [hd] at h
    cases h
    have m := List.mem_of_getLast? hd
    simpa using (List.mem_filter.mp m).2

/-- **No dead link in a known folder is passed over:** "command not found" is
never said of an installation that broke. -/
theorem missing_has_no_dead_link (path known : List Place) (h : find path known = .missing) :
    .dead ∉ known := by
  intro m
  have s : ¬ (find path known).starts = true := by rw [h]; simp [Answer.starts]
  rw [starts_iff, not_or] at s
  unfold find at h
  rw [(findIdx?_none path).mpr s.1, (findIdx?_none known).mpr s.2] at h
  obtain ⟨i, hi, e⟩ := List.mem_iff_getElem.mp m
  have inside : i ∈ (List.range known.length).filter fun i => known[i]? = some .dead := by
    simp [hi, e]
  cases hd : lastDead known with
  | some j => rw [hd] at h; cases h
  | none =>
    rw [lastDead, List.getLast?_eq_none_iff] at hd
    rw [hd] at inside
    cases inside

end Dotfiles.Find
