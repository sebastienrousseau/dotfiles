/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Setup
import Dotfiles.Table

/-!
# What is left, what failed, and whose turn it is

`provision_left`, `provision_failed` (`lib/dot/provision-state.sh`),
`_provision_prepare`, `_provision_beside` and `_provision_turn`
(`install/lib/provision.sh`).

Assumed of the claim: `ln -s` creates it or fails, in one step, and a setup
that starts its run and writes it down is not killed between the two.
-/

namespace Dotfiles.Setup

/-! ## The state files -/

def digits (cs : List Char) : List Char := cs.dropWhile fun c => '0' ≤ c && c ≤ '9'

def dropPrefix (p cs : List Char) : Option (List Char) := if p.isPrefixOf cs then some (cs.drop p.length) else none

/-- `^run_(onchange|once)_([0-9]+-|install_)` taken off. -/
def shortHead (cs : List Char) : List Char :=
  let rest := (dropPrefix "run_onchange_".toList cs).orElse fun _ => dropPrefix "run_once_".toList cs
  match rest with
  | none => cs
  | some r =>
    match dropPrefix "install_".toList r with
    | some r => r
    | none => match digits r with
      | '-' :: t => if (digits r).length < r.length then t else cs
      | _ => cs

def dropSuffix (p cs : List Char) : Option (List Char) := (dropPrefix p.reverse cs.reverse).map List.reverse

/-- `\.sh(\.tmpl)?$` taken off. -/
def shortTail (cs : List Char) : List Char :=
  ((dropSuffix ".sh.tmpl".toList cs).orElse fun _ => dropSuffix ".sh".toList cs).getD cs

/-- A script's name as `dot doctor` shows it. -/
def short (name : String) : String := String.ofList (shortTail (shortHead name.toList))

/-- A line of `status`: a script and its exit status, or `skipped`. -/
abbrev Status := List (String × String)

def bad (code : String) : Bool := code ≠ "0" && code ≠ "skipped"

/-- `provision_left`: planned, and not in `status`. -/
def left (plan : List String) (status : Status) : List String := plan.filter fun n => !(status.any (·.1 = n))

/-- `provision_failed` -/
def failed (status : Status) : Status := status.filter (bad ·.2)

def showLeft (plan : List String) (status : Status) : String := ", ".intercalate ((left plan status).map short)
def showFailed (status : Status) : String :=
  ", ".intercalate ((failed status).map fun s => short s.1 ++ " (exit " ++ s.2 ++ ")")

/-- What `status` holds at the moment `t` of a run: `_provision_one` adds a
line as each script ends. -/
def statusAt (t : Nat) (events : List (Event String)) (code : String → String) : Status :=
  (events.filter (·.stop ≤ t)).map fun e => (e.name, code e.name)

/-- **At every moment a planned script is finished or left, never both and
never neither.** -/
theorem finished_or_left (plan : List String) (status : Status) (n : String) (h : n ∈ plan) :
    (n ∈ status.map (·.1) ∧ n ∉ left plan status) ∨ (n ∉ status.map (·.1) ∧ n ∈ left plan status) := by
  simp only [left, List.mem_filter, h, true_and, Bool.not_eq_true', List.any_eq_false, decide_eq_true_eq,
    List.mem_map]
  by_cases hn : ∃ a ∈ status, a.1 = n
  · exact .inl ⟨hn, fun hc => by obtain ⟨a, ha, e⟩ := hn; exact hc a ha e⟩
  · exact .inr ⟨hn, fun a ha e => hn ⟨a, ha, e⟩⟩

/-- **Everything planned is finished in the end**: once the run has ended,
nothing is left. -/
theorem nothing_is_left (w : World String) (plan : List String) (code : String → String) (t0 t : Nat)
    (ht : (whole w plan t0).last ≤ t) : left plan (statusAt t (whole w plan t0).events code) = [] := by
  obtain ⟨names, stops⟩ := every_script_has_its_turn w plan t0
  simp only [left, List.filter_eq_nil_iff, Bool.not_eq_true', Bool.not_eq_false, List.any_eq_true,
    decide_eq_true_eq]
  intro n hn
  rw [← names] at hn
  obtain ⟨e, he, rfl⟩ := List.mem_map.mp hn
  refine ⟨(e.name, code e.name), List.mem_map.mpr ⟨e, List.mem_filter.mpr ⟨he, ?_⟩, rfl⟩, rfl⟩
  simp only [decide_eq_true_eq]
  exact Nat.le_trans (stops e he) ht

/-- **A failure is never lost.** Whenever the installer stops waiting, a
script that fails is named as left or as failed, if it looks for what is left
at a moment `t` no later than the moment `u` it looks for what failed; and
the script is among the failed from the moment it ends. -/
theorem no_failure_is_lost (w : World String) (plan : List String) (code : String → String) (t0 t u : Nat)
    (n : String) (hn : n ∈ plan) (hc : bad (code n) = true) (htu : t ≤ u) :
    let status := fun t => statusAt t (whole w plan t0).events code
    (n ∈ left plan (status t) ∨ (n, code n) ∈ failed (status u)) ∧
      ∀ e ∈ (whole w plan t0).events, e.name = n → e.stop ≤ u → (n, code n) ∈ failed (status u) := by
  have named : ∀ e ∈ (whole w plan t0).events, e.name = n → e.stop ≤ u →
      (n, code n) ∈ failed (statusAt u (whole w plan t0).events code) := by
    rintro e he rfl hs
    exact List.mem_filter.mpr ⟨List.mem_map.mpr ⟨e, List.mem_filter.mpr ⟨he, by simpa using hs⟩, rfl⟩, hc⟩
  refine ⟨?_, named⟩
  rcases finished_or_left plan (statusAt t (whole w plan t0).events code) n hn with h | h
  · obtain ⟨p, hp, hpn⟩ := List.mem_map.mp h.1
    obtain ⟨e, he, rfl⟩ := List.mem_map.mp hp
    have he := List.mem_filter.mp he
    exact .inr (named e he.1 hpn (Nat.le_trans (by simpa using he.2) htu))
  · exact .inl h.2

/-- `run_provision`'s status when it did not hand over: the run's own. -/
def result (status : Status) : Nat := if failed status = [] then 0 else 1

/-- A setup that saw its run to the end fails exactly when a script did. -/
theorem result_is_a_failure (w : World String) (plan : List String) (code : String → String) (t0 : Nat) :
    result (statusAt (whole w plan t0).last (whole w plan t0).events code) = 1 ↔ ∃ n ∈ plan, bad (code n) = true := by
  obtain ⟨names, stops⟩ := every_script_has_its_turn w plan t0
  constructor
  · intro h
    unfold result at h
    split at h
    · cases h
    · next hne =>
      obtain ⟨p, hp⟩ := List.exists_mem_of_ne_nil _ hne
      obtain ⟨hp, hb⟩ := List.mem_filter.mp hp
      obtain ⟨e, he, rfl⟩ := List.mem_map.mp hp
      exact ⟨e.name, names ▸ List.mem_map_of_mem (List.mem_filter.mp he).1, hb⟩
  · rintro ⟨n, hn, hb⟩
    have := (no_failure_is_lost w plan code t0 _ (whole w plan t0).last n hn hb (Nat.le_refl _)).2
    rw [← names] at hn
    obtain ⟨e, he, rfl⟩ := List.mem_map.mp hn
    have := this e he rfl (stops e he)
    unfold result
    rw [ite_eq_right (List.ne_nil_of_mem this)]

/-! ## Which scripts a run has to do -/

/-- `_provision_prepare`, for one script: `hash` is of what it holds now
(`none` when it cannot be rendered), `recorded` of its last success. -/
def planned (all : Bool) (hash recorded : Option Nat) : Bool := all || hash.isNone || hash ≠ recorded

/-- What `hashes` holds after its turn: `_provision_one` writes a success. -/
def recordedAfter (hash recorded : Option Nat) (ok : Bool) : Option Nat := if ok && hash.isSome then hash else recorded

/-- **A script runs once for each content**: after a success the next setup
leaves it alone until it changes, and after a failure runs it again. -/
theorem once_for_each_content (h h' : Nat) (recorded : Option Nat) :
    planned false (some h') (recordedAfter (some h) recorded true) = decide (h' ≠ h) ∧
      (planned false (some h) recorded = true →
        planned false (some h) (recordedAfter (some h) recorded false) = true) := by
  constructor
  · simp [planned, recordedAfter]
  · intro hp; simpa [recordedAfter] using hp

/-! ## Which scripts go beside which -/

inductive System | darwin | linux | other
  deriving DecidableEq, Repr

def begins (name number : String) : Bool := ("run_onchange_" ++ number).toList.isPrefixOf name.toList

/-- `_provision_beside`; `ready` is `_provision_linux_ready`. -/
def beside (os : System) (ready : Bool) (name : String) : List String :=
  match os with
  | .darwin => if begins name "10-darwin-" then ["15", "25", "26", "27", "50"] else []
  | .linux =>
    if begins name "10-linux-" then if ready then ["15", "25", "26", "27", "50"] else []
    else if begins name "15-" then ["25", "26", "27", "50"] else []
  | .other => []

/-- The scripts those numbers stand for. -/
def besideNames (os : System) (ready : Bool) (name : String) : List String :=
  (beside os ready name).flatMap fun number => Table.provisioning.filter fun n => begins n (number ++ "-")

/-- In the real order, no script names itself or an earlier one. -/
theorem real_beside_names_later_ones (os : System) (ready : Bool) :
    (∀ a ∈ Table.provisioning, a ∉ besideNames os ready a) ∧
      Table.provisioning.Pairwise (fun a b => a ∉ besideNames os ready b) ∧ Table.provisioning.Nodup := by
  cases os <;> cases ready <;> decide +kernel

/-- **No script is started twice in a run**, whichever of the real scripts
are planned, on every system. -/
theorem real_scripts_start_once (os : System) (ready : Bool) (takes held : String → Nat) (plan : List String)
    (h : plan.Sublist Table.provisioning) (t0 : Nat) :
    let d := whole ⟨besideNames os ready, takes, held⟩ plan t0
    (starts d).Nodup ∧ ∀ n, n ∈ starts d ↔ n ∈ plan := by
  obtain ⟨h1, h2, h3⟩ := real_beside_names_later_ones os ready
  exact each_script_is_started_once _ plan t0 (h3.sublist h) (fun a ha => h1 a (h.subset ha)) (h2.sublist h)

/-! ## Two setups at once -/

/-- Where one setup is: not started or gone, holding the claim, holding it
and having seen that no run is going, or following a run. -/
inductive Place | away | claimed | clear | following
  deriving DecidableEq, Repr

structure Machine where
  place : Nat → Place
  /-- How many runs are going. -/
  runs : Nat

def Machine.put (m : Machine) (i : Nat) (p : Place) : Machine := { m with place := fun j => if j = i then p else m.place j }

def holds (p : Place) : Prop := p = .claimed ∨ p = .clear

/-- One step of any setup, or of a run. The claim is free when no setup that
is alive holds it: `dot_lock_link` takes over a dead one's. -/
inductive Step : Machine → Machine → Prop
  | claim (m : Machine) (i : Nat) : (∀ j, ¬ holds (m.place j)) → Step m (m.put i .claimed)
  | seeNone (m : Machine) (i : Nat) : m.place i = .claimed → m.runs = 0 → Step m (m.put i .clear)
  | seeOne (m : Machine) (i : Nat) : m.place i = .claimed → m.runs ≠ 0 → Step m (m.put i .following)
  | start (m : Machine) (i : Nat) : m.place i = .clear → Step m { m.put i .following with runs := m.runs + 1 }
  | leave (m : Machine) (i : Nat) : Step m (m.put i .away)
  | runEnds (m : Machine) : Step m { m with runs := m.runs - 1 }

inductive Reachable : Machine → Prop
  | first : Reachable ⟨fun _ => .away, 0⟩
  | next {m m' : Machine} : Reachable m → Step m m' → Reachable m'

/-- **No two runs go at once**, however many setups are started, killed or
left at any moment: so no script runs twice at the same time. -/
theorem one_run_at_a_time (m : Machine) (h : Reachable m) : m.runs ≤ 1 := by
  have inv : m.runs ≤ 1 ∧ (∀ i j, holds (m.place i) → holds (m.place j) → i = j) ∧
      ∀ i, m.place i = .clear → m.runs = 0 := by
    induction h with
    | first => exact ⟨by simp, fun i j h _ => (by rcases h with h | h <;> cases h), fun i _ => rfl⟩
    | next _ st ih =>
      obtain ⟨h1, h2, h3⟩ := ih
      cases st with
      | claim i hf =>
        refine ⟨h1, fun a b ha hb => ?_, fun a ha => ?_⟩
        · simp only [Machine.put] at ha hb
          split at ha <;> split at hb
          · omega
          · exact absurd hb (hf b)
          · exact absurd ha (hf a)
          · exact absurd ha (hf a)
        · simp only [Machine.put] at ha
          split at ha
          · cases ha
          · exact h3 a ha
      | seeNone i hp h0 =>
        refine ⟨h1, fun a b ha hb => ?_, fun a _ => h0⟩
        simp only [Machine.put] at ha hb
        split at ha <;> split at hb
        · omega
        · next e _ => exact e ▸ h2 i b (.inl hp) hb
        · next _ e => exact e ▸ h2 a i ha (.inl hp)
        · exact h2 a b ha hb
      | seeOne i hp h0 =>
        refine ⟨h1, fun a b ha hb => ?_, fun a ha => ?_⟩
        · simp only [Machine.put] at ha hb
          split at ha
          · rcases ha with ha | ha <;> cases ha
          · split at hb
            · rcases hb with hb | hb <;> cases hb
            · exact h2 a b ha hb
        · simp only [Machine.put] at ha
          split at ha
          · cases ha
          · exact h3 a ha
      | start i hp =>
        have h0 := h3 i hp
        refine ⟨by simp only [h0]; omega, fun a b ha hb => ?_, fun a ha => ?_⟩
        · simp only [Machine.put] at ha hb
          split at ha
          · rcases ha with ha | ha <;> cases ha
          · split at hb
            · rcases hb with hb | hb <;> cases hb
            · exact h2 a b ha hb
        · simp only [Machine.put] at ha
          split at ha
          · cases ha
          · next hne => exact absurd (h2 a i (.inr ha) (.inr hp)) hne
      | leave i =>
        refine ⟨h1, fun a b ha hb => ?_, fun a ha => ?_⟩
        · simp only [Machine.put] at ha hb
          split at ha
          · rcases ha with ha | ha <;> cases ha
          · split at hb
            · rcases hb with hb | hb <;> cases hb
            · exact h2 a b ha hb
        · simp only [Machine.put] at ha
          split at ha
          · cases ha
          · exact h3 a ha
      | runEnds => exact ⟨by simp only; omega, h2, fun i hi => by have := h3 i hi; simp only; omega⟩
  exact inv.1

end Dotfiles.Setup
