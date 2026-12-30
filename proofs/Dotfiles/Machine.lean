/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What `dot system` may change

`plugins/system`: the phases of `dot system update` and what may be removed
at its end, `dot system clean`, `dot system schedule` and `dot system icloud
apply`. What mise, git, the scheduler and macOS answer is a hypothesis; what
dot does with the answer is here.
-/

namespace Dotfiles.Machine

/-! ## Steps, each on its own -/

/-- What a step came to: `later` is exit 75, with the reason said. -/
inductive Step | done | later | failed
deriving DecidableEq, Repr

structure Run where
  tried : List String
  failed : List String
deriving DecidableEq, Repr

/-- `cmd_upgrade` and `dot_system_schedule_run`: each step in turn. -/
def steps : List (String × Step) → Run
  | [] => ⟨[], []⟩
  | (name, came) :: rest =>
    let r := steps rest
    ⟨name :: r.tried, if came = .failed then name :: r.failed else r.failed⟩

def Run.ok (r : Run) : Bool := r.failed.isEmpty

/-- **A step that fails neither hides nor stops the others:** each is tried,
in its order, and the run fails exactly when one did. -/
theorem every_step_is_tried (l : List (String × Step)) :
    (steps l).tried = l.map (·.1) ∧ ((steps l).ok = false ↔ ∃ s ∈ l, s.2 = .failed) := by
  induction l with
  | nil => simp [steps, Run.ok]
  | cons s rest ih =>
    obtain ⟨name, came⟩ := s
    refine ⟨by simp [steps, ih.1], ?_⟩
    have ih := ih.2
    simp only [Run.ok, List.isEmpty_eq_false_iff] at ih
    cases came <;> simp [steps, Run.ok, ih]

/-! ## `dot system update` -/

/-- `_upgrade_checkout_is_clean`: whether the checkout may be moved. `changed`
is git's answer whether something is not committed, none when it gives none;
`ahead` how many commits only this machine has. -/
def mayPull (changed : Option Bool) (ahead : Nat) : Step :=
  match changed with
  | none => .failed
  | some true => .later
  | some false => if ahead = 0 then .done else .later

/-- **Work that is only here is never rebased,** and git's silence is no
"nothing changed". -/
theorem own_work_is_left (changed : Option Bool) (ahead : Nat) (h : mayPull changed ahead = .done) :
    changed = some false ∧ ahead = 0 := by
  unfold mayPull at h
  split at h
  · cases h
  · cases h
  · split at h
    · exact ⟨rfl, by assumption⟩
    · cases h

/-- `_dot_upgrade_keeps`: whether no old version may go. `missing` is whether
a tool is not installed and `runs` whether dot itself runs from an old
version; none is that mise does not say. -/
def keeps (missing runs : Option Bool) : Bool :=
  match missing with
  | none | some true => true
  | some false => runs != some false

/-- `_dot_upgrade_prune`: how many of the `old` versions are removed. -/
def prune (missing runs : Option Bool) (old : Nat) : Step × Nat :=
  if keeps missing runs then (.later, 0) else (.done, old)

/-- **No old version goes that may be the only one:** none while a tool is
missing or dot runs from one, and none while mise does not say so. -/
theorem the_last_version_stays (missing runs : Option Bool) (old : Nat) (h : (prune missing runs old).2 ≠ 0) :
    missing = some false ∧ runs = some false := by
  rcases missing with _ | _ | _ <;> rcases runs with _ | _ | _ <;> simp_all [prune, keeps]

/-! ## `dot system clean` -/

structure Cache where
  name : String
  /-- its directory below the root is there -/
  there : Bool
  /-- the tool that prunes it is installed -/
  tool : Bool
  works : Bool
deriving DecidableEq, Repr

/-- `_clean_approved` -/
def approved (yes terminal answer : Bool) : Bool := yes || (terminal && answer)

/-- `dot_system_clean_caches`: the directories pruned, and its status. -/
def clean (root : String) (yes terminal answer : Bool) (caches : List Cache) : List String × Bool :=
  if approved yes terminal answer then
    let ran := caches.filter fun c => c.there && c.tool
    (ran.map fun c => root ++ "/" ++ c.name ++ "-cache", ran.all (·.works))
  else ([], true)

/-- **Nothing is pruned unasked:** it takes `--yes`, or a yes at a terminal. -/
theorem nothing_is_pruned_unasked (root : String) (yes terminal answer : Bool) (caches : List Cache)
    (h : (clean root yes terminal answer caches).1 ≠ []) : yes = true ∨ (terminal = true ∧ answer = true) := by
  unfold clean at h
  split at h
  · rename_i a
    simpa [approved] using a
  · exact absurd rfl h

/-- **Only dot's own caches are pruned,** each by its own directory below the
root; and a prune that fails is a failure of the command. -/
theorem only_the_caches_below_the_root (root : String) (yes terminal answer : Bool) (caches : List Cache) :
    (∀ d ∈ (clean root yes terminal answer caches).1, ∃ c ∈ caches, d = root ++ "/" ++ c.name ++ "-cache") ∧
      ((clean root yes terminal answer caches).2 = true → approved yes terminal answer = true →
        ∀ c ∈ caches, c.there = true → c.tool = true → c.works = true) := by
  unfold clean
  split
  · constructor
    · intro d hd
      obtain ⟨c, hc, rfl⟩ := List.mem_map.mp hd
      exact ⟨c, (List.mem_filter.mp hc).1, rfl⟩
    · intro ok _ c hc there tool
      exact List.all_eq_true.mp ok c (List.mem_filter.mpr ⟨hc, by simp [there, tool]⟩)
  · rename_i a
    exact ⟨by simp, fun _ b => absurd b a⟩

/-! ## `dot system schedule set` -/

inductive When | weekly | daily
deriving DecidableEq, Repr

/-- The job's file, what is recorded, and whether the scheduler has it. -/
structure Schedule where
  job : Option When
  recorded : Option When
  loaded : Bool
deriving DecidableEq, Repr

/-- `dot_system_schedule_set`: none is `off`; `takes` is whether the scheduler
does what it is asked. And whether it succeeds. -/
def schedule (s : Schedule) (want : Option When) (takes : Bool) : Schedule × Bool :=
  (⟨want, want, if takes then want.isSome else s.loaded && want.isNone⟩, takes)

/-- **What is recorded is what is there:** the job's file says the schedule
that `dot system status` shows, none after `off`, whatever was there before
and whatever the scheduler says; and a scheduler that refuses is a failure. -/
theorem the_record_is_the_job (s : Schedule) (want : Option When) (takes : Bool) :
    (schedule s want takes).1.job = want ∧ (schedule s want takes).1.recorded = want ∧
      ((schedule s want takes).2 = true → (schedule s want takes).1.loaded = want.isSome) := by
  refine ⟨rfl, rfl, fun h => ?_⟩
  have h : takes = true := h
  simp [schedule, h]

/-- **Only the last word counts,** so setting it twice is setting it once. -/
theorem the_last_schedule_wins (s : Schedule) (first want : Option When) (takes : Bool) :
    (schedule (schedule s first takes).1 want true).1 = (schedule s want true).1 := by
  simp [schedule]

/-! ## `dot system icloud apply` -/

/-- The folder in iCloud Drive. -/
inductive Source | missing | link | other | folder
deriving DecidableEq, Repr

/-- What is at the folder's place in your home. `closed` is one whose content
cannot be listed: it looks empty, and `rmdir` finds out. -/
inductive Home | missing | empty | full | closed | file | linked | linkElsewhere
deriving DecidableEq, Repr

inductive Told | linked | already | kept | waiting | failed
deriving DecidableEq, Repr

/-- `_link_if_safe`: `works` is whether the link can be made. -/
def link (source : Source) (home : Home) (works : Bool) : Home × Told :=
  match source with
  | .missing => (home, .waiting)
  | .link => (home, .kept)
  | .other => (home, .kept)
  | .folder =>
    match home with
    | .linked => (home, .already)
    | .linkElsewhere | .file | .full | .closed => (home, .kept)
    | .missing | .empty => if works then (.linked, .linked) else (home, .failed)

/-- **Nothing of yours is moved, replaced or removed:** what is in your home
changes only where there was nothing, or an empty folder. -/
theorem nothing_of_yours_goes (source : Source) (home : Home) (works : Bool)
    (h : (link source home works).1 ≠ home) : home = .missing ∨ home = .empty := by
  cases source <;> cases home <;> cases works <;> simp_all [link]

/-- **"Linked" is said only of a link that is there,** and one that could not
be made leaves the folder as it was. -/
theorem linked_is_linked (source : Source) (home : Home) (works : Bool) :
    ((link source home works).2 = .linked → (link source home works).1 = .linked) ∧
      ((link source home works).2 = .failed → (link source home works).1 = home) := by
  cases source <;> cases home <;> cases works <;> simp [link]

/-- **Twice is once.** -/
theorem linking_twice_is_once (source : Source) (home : Home) (works : Bool) :
    (link source (link source home works).1 works).1 = (link source home works).1 := by
  cases source <;> cases home <;> cases works <;> rfl

end Dotfiles.Machine
