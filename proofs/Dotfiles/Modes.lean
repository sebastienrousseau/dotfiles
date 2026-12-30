/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Under which profile a command starts

`_agent_ready` of `plugins/agent/libexec/sandbox.sh`, through which `dot agent
mode run`, `dot agent delegate run` and `dot agent checkpoint replay` start a
command, and `dot agent mode set`, which keeps a profile for later. The
policy guard asks more or less of an agent by its profile.
-/

namespace Dotfiles.Modes

/-- `agent-profiles.json`, as far as it matters here. -/
structure Config where
  strict : Bool
  /-- each role with the profiles it may use -/
  roles : List (String × List String)
  /-- each profile, and whether an agent under it may delegate -/
  profiles : List (String × Bool)
  delegation : Bool
  /-- each delegate with its profile -/
  delegates : List (String × String)

def get {α : Type} (l : List (String × α)) (name : String) : Option α := (l.find? (·.1 == name)).map (·.2)

inductive Answer
  | refused
  /-- it starts, and the role is not meant for it -/
  | warned (profile : String)
  | starts (profile : String)
deriving DecidableEq, Repr

def exists_ (c : Config) (profile : String) : Bool := (get c.profiles profile).isSome
def allows (c : Config) (role profile : String) : Bool := ((get c.roles role).getD []).contains profile

/-- Whether a role may use a profile. -/
def admit (c : Config) (role profile : String) : Answer :=
  if !exists_ c profile then .refused
  else if allows c role profile then .starts profile
  else if c.strict then .refused
  else .warned profile

inductive Way
  | set (profile : String)
  /-- the first word may name a profile, else it is the command's -/
  | run (word : String)
  | delegate (name : String)
  | replay (profile : String)
deriving Repr

def ask (c : Config) (role current : String) : Way → Answer
  | .set p => admit c role p
  | .run word => admit c role (if exists_ c word then word else current)
  | .replay p => admit c role p
  | .delegate name =>
    if !c.delegation || (get c.profiles current) != some true then .refused
    else match get c.delegates name with
      | none => .refused
      | some p => admit c role p

theorem admit_facts (c : Config) (role profile p : String)
    (h : admit c role profile = .starts p ∨ admit c role profile = .warned p) :
    exists_ c p = true ∧ (allows c role p = true ∨ c.strict = false) := by
  unfold admit at h
  cases e : exists_ c profile <;> cases a : allows c role profile <;> cases s : c.strict <;>
    simp_all <;> (subst h; simp_all)

theorem ask_admits (c : Config) (role current : String) (w : Way) :
    ask c role current w = .refused ∨ ∃ profile, ask c role current w = admit c role profile := by
  cases w with
  | set p => exact .inr ⟨p, rfl⟩
  | run word => exact .inr ⟨_, rfl⟩
  | replay p => exact .inr ⟨p, rfl⟩
  | delegate name =>
    simp only [ask]
    split
    · exact .inl rfl
    · split
      · exact .inl rfl
      · exact .inr ⟨_, rfl⟩

/-- **Strict means strict:** where roles are enforced, no command gives a
profile the role may not use, whichever way it is asked for. -/
theorem no_way_around_the_role (c : Config) (role current p : String) (w : Way) (strict : c.strict = true)
    (h : ask c role current w = .starts p ∨ ask c role current w = .warned p) :
    allows c role p = true := by
  rcases ask_admits c role current w with r | ⟨q, r⟩
  · simp [r] at h
  · rw [r] at h
    rcases (admit_facts c role q p h).2 with a | a
    · exact a
    · simp [strict] at a

/-- **Nothing starts under a profile that is not there,** which has no
limits written down. -/
theorem no_unknown_profile (c : Config) (role current p : String) (w : Way)
    (h : ask c role current w = .starts p ∨ ask c role current w = .warned p) :
    exists_ c p = true := by
  rcases ask_admits c role current w with r | ⟨q, r⟩
  · simp [r] at h
  · rw [r] at h; exact (admit_facts c role q p h).1

/-- **An agent hands on only what it is allowed to:** delegation is on, its
own profile may delegate, and the delegate is a known one, with its own
profile and not the one of who asks. -/
theorem delegates_are_known (c : Config) (role current name p : String)
    (h : ask c role current (.delegate name) = .starts p ∨ ask c role current (.delegate name) = .warned p) :
    c.delegation = true ∧ get c.profiles current = some true ∧ get c.delegates name = some p := by
  simp only [ask] at h
  split at h
  · simp at h
  · rename_i no
    simp only [Bool.or_eq_true, Bool.not_eq_true', bne_iff_ne, ne_eq, not_or, Bool.not_eq_false,
      Classical.not_not] at no
    refine ⟨no.1, no.2, ?_⟩
    split at h
    · simp at h
    · rename_i q hq
      rw [hq]
      unfold admit at h
      congr 1
      split at h <;> (try split at h) <;> (try split at h) <;> simp_all

/-! ## A checkpoint -/

/-- `dot agent checkpoint save`: the profile and the command that are kept;
none without a command. -/
def save (c : Config) (current : String) : List String → Option (String × List String)
  | [] => none
  | word :: rest =>
    if exists_ c word then (if rest = [] then none else some (word, rest))
    else some (current, word :: rest)

/-- **A checkpoint is the run it was made from:** replayed, it is refused or
started exactly as `dot agent run` with the same words, under the same
profile, and no word of the command is lost or added. -/
theorem a_checkpoint_is_the_same_run (c : Config) (role current word profile : String) (rest argv : List String)
    (h : save c current (word :: rest) = some (profile, argv)) :
    ask c role current (.replay profile) = ask c role current (.run word) ∧
      (word :: rest = argv ∨ word :: rest = profile :: argv) := by
  simp only [save] at h
  split at h
  · rename_i e
    split at h
    · cases h
    · cases h
      exact ⟨by simp [ask, e], .inr rfl⟩
  · rename_i e
    cases h
    exact ⟨by simp [ask, e], .inl rfl⟩

/-! ## What is kept -/

/-- The lines `NAME=value` of the state file. -/
abbrev State := List (String × String)

/-- The last line with a name counts; "" is none. -/
def read (s : State) (name : String) : String := ((s.reverse.find? (·.1 == name)).map (·.2)).getD ""

/-- `dot agent mode set`; `asked` is "" without an option for the sandbox. -/
def keep (s : State) (asked profile : String) (limits : State) : State :=
  let line (name value : String) : State := if value = "" then [] else [(name, value)]
  line "ROLE" (read s "ROLE") ++ line "SANDBOX" (if asked = "" then read s "SANDBOX" else asked) ++
    [("PROFILE", profile)] ++ limits

/-- The lines of the profile's limits have names of their own. -/
def Apart (limits : State) : Prop := ∀ l ∈ limits, l.1 ≠ "ROLE" ∧ l.1 ≠ "SANDBOX" ∧ l.1 ≠ "PROFILE"

theorem read_append (a b : State) (name : String) (h : ∀ l ∈ b, l.1 ≠ name) :
    read (a ++ b) name = read a name := by
  have : b.reverse.find? (·.1 == name) = none :=
    List.find?_eq_none.mpr fun l hl => by simpa using h l (List.mem_reverse.mp hl)
  simp [read, List.find?_append, this]

/-- **A new mode keeps the role,** and with it what the role may not do. -/
theorem the_role_stays (s : State) (asked profile : String) (limits : State) (h : Apart limits) :
    read (keep s asked profile limits) "ROLE" = read s "ROLE" := by
  unfold keep
  rw [read_append _ _ _ fun l hl => (h l hl).1]
  generalize read s "ROLE" = role
  generalize (if asked = "" then read s "SANDBOX" else asked) = box
  by_cases a : role = "" <;> by_cases b : box = "" <;> simp [read, a, b]

/-- **The sandbox stays as it was set,** unless an option says otherwise. -/
theorem the_sandbox_stays (s : State) (asked profile : String) (limits : State) (h : Apart limits) :
    read (keep s asked profile limits) "SANDBOX" = if asked = "" then read s "SANDBOX" else asked := by
  unfold keep
  rw [read_append _ _ _ fun l hl => (h l hl).2.1]
  generalize read s "ROLE" = role
  generalize (if asked = "" then read s "SANDBOX" else asked) = box
  by_cases a : role = "" <;> by_cases b : box = "" <;> simp [read, a, b]

/-- **The mode that was asked for is the one that counts.** -/
theorem the_profile_is_the_one_asked_for (s : State) (asked profile : String) (limits : State)
    (h : Apart limits) : read (keep s asked profile limits) "PROFILE" = profile := by
  unfold keep
  rw [read_append _ _ _ fun l hl => (h l hl).2.2]
  simp [read]

end Dotfiles.Modes
