/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# How long a setup takes, and what it owes afterwards

`run_provision` and its helpers (`install/lib/provision.sh`) and
`lib/dot/provision-state.sh`. Time is a number of ticks since the installer
started; how long one tick is does not matter. Every duration is a variable,
so a theorem holds for any network. A script that never ends is one that
takes longer than any moment looked at.

Assumed, not proved: the clock goes forward, one turn of the waiting loop
takes between one tick and `poll`, and a script takes as long beside another
as alone (`together_is_never_slower` only).
-/

namespace Dotfiles.Setup

/-! ## Waiting until a deadline -/

/-- When the wait ended, and whether what it waited for had ended too. -/
structure Waited where
  at_ : Nat
  done : Bool
  deriving Repr, DecidableEq

/-- `_provision_follow`, and the wait in `_provision_turn`: look whether the
other is going (until `ends`; `none` is for ever), then at the deadline, then
sleep. `lap i` is how long turn `i` takes; `fuel` bounds the turns looked at. -/
def wait (deadline : Nat) (ends : Option Nat) (lap : Nat → Nat) : Nat → Nat → Option Waited
  | 0, _ => none
  | fuel + 1, now =>
    if ends.any (· ≤ now) then some ⟨now, true⟩
    else if 0 < deadline ∧ deadline ≤ now then some ⟨now, false⟩
    else wait deadline ends lap fuel (now + lap fuel)

/-- **The wait ends by the deadline**, whatever it waits for: at the latest
one turn after it, or at once when it is already past. -/
theorem wait_ends_by_the_deadline (deadline poll : Nat) (ends : Option Nat) (lap : Nat → Nat)
    (hd : 0 < deadline) (hl : ∀ i, 1 ≤ lap i ∧ lap i ≤ poll) :
    ∀ fuel now, 0 < fuel → deadline < fuel + now →
      ∃ w, wait deadline ends lap fuel now = some w ∧ now ≤ w.at_ ∧ w.at_ ≤ max now (deadline + poll) := by
  intro fuel
  induction fuel with
  | zero =>
    intro now h
    exact absurd h (by omega)
  | succ fuel ih =>
    intro now _ h
    unfold wait
    split
    · exact ⟨_, rfl, Nat.le_refl _, Nat.le_max_left ..⟩
    · split
      · exact ⟨_, rfl, Nat.le_refl _, Nat.le_max_left ..⟩
      · next hn =>
        have ⟨h1, h2⟩ := hl fuel
        obtain ⟨w, hw, ha, hb⟩ := ih (now + lap fuel) (by omega) (by omega)
        exact ⟨w, hw, by omega, by omega⟩

/-- Turns enough to see any wait end. -/
def turns (deadline : Nat) : Nat := deadline + 1

/-! ## A whole setup -/

/-- `_provision_turn`: follow each other setup in turn (when its claim is
given up, when its run ends), under one deadline; then the turn is ours. -/
def turn (deadline : Nat) (lap : Nat → Nat) : List (Option Nat) → Nat → Option Waited
  | [], now => some ⟨now, true⟩
  | ends :: others, now =>
    match wait deadline ends lap (turns deadline) now with
    | some w => if w.done then turn deadline lap others w.at_ else some w
    | none => none

/-- What a setup takes besides waiting: rendering the scripts, typing the
password, and the part after provisioning. -/
structure Costs where
  prepare : Nat
  password : Nat
  tail : Nat

/-- When `install.sh --provision` is done: `_provision_turn`, then
`_provision_start` (which adds the password's time to the deadline), then
`_provision_follow` until its own run ends (`runEnds`, given when it
started), then the tail. -/
def ready (deadline : Nat) (lap : Nat → Nat) (others : List (Option Nat)) (runEnds : Nat → Option Nat)
    (c : Costs) (t0 : Nat) : Option Nat :=
  match turn deadline lap others t0 with
  | none => none
  | some w =>
    if w.done then
      let start := w.at_ + c.prepare + c.password
      (wait (deadline + c.password) (runEnds start) lap (turns (deadline + c.password)) start).map (·.at_ + c.tail)
    else some (w.at_ + c.tail)

theorem turn_ends_by_the_deadline (deadline poll : Nat) (lap : Nat → Nat) (hd : 0 < deadline)
    (hl : ∀ i, 1 ≤ lap i ∧ lap i ≤ poll) :
    ∀ others now, ∃ w, turn deadline lap others now = some w ∧ now ≤ w.at_ ∧
      w.at_ ≤ max now (deadline + poll) := by
  intro others
  induction others with
  | nil => intro now; exact ⟨_, rfl, Nat.le_refl _, Nat.le_max_left ..⟩
  | cons e others ih =>
    intro now
    obtain ⟨w, hw, h1, h2⟩ := wait_ends_by_the_deadline deadline poll e lap hd hl (turns deadline) now
      (by simp [turns]) (by simp only [turns]; omega)
    simp only [turn, hw]
    split
    · obtain ⟨v, hv, h3, h4⟩ := ih w.at_
      exact ⟨v, hv, by omega, by omega⟩
    · exact ⟨w, rfl, h1, h2⟩

/-- **A setup is ready within a fixed time, whatever the network does**:
however long each script takes, and however many other setups are going, it
is done by the deadline, one turn of the loop, and the three costs. -/
theorem ready_is_bounded (deadline poll : Nat) (lap : Nat → Nat) (others : List (Option Nat))
    (runEnds : Nat → Option Nat) (c : Costs) (t0 : Nat) (hd : 0 < deadline)
    (hl : ∀ i, 1 ≤ lap i ∧ lap i ≤ poll) :
    ∃ t, ready deadline lap others runEnds c t0 = some t ∧
      t ≤ max t0 (deadline + poll) + c.prepare + c.password + c.tail := by
  obtain ⟨w, hw, _, h2⟩ := turn_ends_by_the_deadline deadline poll lap hd hl others t0
  simp only [ready, hw]
  split
  · obtain ⟨v, hv, _, h4⟩ := wait_ends_by_the_deadline (deadline + c.password) poll
      (runEnds (w.at_ + c.prepare + c.password)) lap (by omega) hl (turns (deadline + c.password))
      (w.at_ + c.prepare + c.password) (by simp [turns]) (by simp only [turns]; omega)
    exact ⟨v.at_ + c.tail, by simp [hv], by omega⟩
  · exact ⟨_, rfl, by omega⟩

/-- **Ready within 300 seconds**, not counting the time a password takes to
type. The four bounds are measured by the newcomer drill, not proved: what
comes before provisioning ends by the deadline of 150 s, a turn of the loop
takes at most a second, and rendering the scripts and the tail together take
at most 149 s. -/
theorem ready_within_300_seconds (lap : Nat → Nat) (others : List (Option Nat)) (runEnds : Nat → Option Nat)
    (c : Costs) (t0 : Nat) (measured_start : t0 ≤ 150) (measured_turn : ∀ i, 1 ≤ lap i ∧ lap i ≤ 1)
    (measured_rest : c.prepare + c.tail ≤ 149) :
    ∃ t, ready 150 lap others runEnds c t0 = some t ∧ t ≤ 300 + c.password := by
  obtain ⟨t, ht, h⟩ := ready_is_bounded 150 1 lap others runEnds c t0 (by omega) measured_turn
  exact ⟨t, ht, by omega⟩

/-! ## The run itself -/

section Run
variable {α : Type}

/-- One script's turn: when it started and ended, and whether it was in
front, with the terminal, or beside another. -/
structure Event (α : Type) where
  name : α
  start : Nat
  stop : Nat
  front : Bool

/-- What `_provision_all` needs to know of the scripts. `held` is how long a
script beside another waits for the one in front. -/
structure World (α : Type) where
  beside : α → List α
  takes : α → Nat
  held : α → Nat

/-- What a run did: each script's turn, when the last one ended, and the
scripts started beside another, with when. -/
structure Done (α : Type) where
  events : List (Event α)
  last : Nat
  pids : List (α × Nat)

def Done.after (e : Event α) (d : Done α) : Done α := { d with events := e :: d.events }

@[simp] theorem after_events (e : Event α) (d : Done α) : (d.after e).events = e :: d.events := rfl
@[simp] theorem after_last (e : Event α) (d : Done α) : (d.after e).last = d.last := rfl
@[simp] theorem after_pids (e : Event α) (d : Done α) : (d.after e).pids = d.pids := rfl

variable [DecidableEq α]

/-- `_provision_start_beside`: the planned scripts not started yet, now. -/
def startBeside (plan : List α) (now : Nat) : List α → List (α × Nat) → List (α × Nat)
  | [], pids => pids
  | b :: bs, pids =>
    startBeside plan now bs (if b ∈ plan ∧ b ∉ pids.map (·.1) then pids ++ [(b, now)] else pids)

/-- When the script started beside others at `s` has ended, for a run that
comes to wait for it at `now`. Nothing is in front then, so it is no later
than its own time after that. -/
def ends (w : World α) (n : α) (s now : Nat) : Nat := min (s + w.held n + w.takes n) (now + w.takes n)

/-- `_provision_all`, from this script of the plan on. -/
def run (w : World α) (plan : List α) : List α → Nat → List (α × Nat) → Done α
  | [], now, pids => ⟨[], now, pids⟩
  | n :: rest, now, pids =>
    match pids.find? (·.1 = n) with
    | some p => (run w plan rest (max now (ends w n p.2 now)) pids).after ⟨n, p.2, ends w n p.2 now, false⟩
    | none =>
      (run w plan rest (now + w.takes n) (startBeside plan now (w.beside n) pids)).after
        ⟨n, now, now + w.takes n, true⟩

/-- A whole run, begun at `t0`. -/
def whole (w : World α) (plan : List α) (t0 : Nat) : Done α := run w plan plan t0 []

/-- One after the other. -/
def oneByOne (w : World α) (plan : List α) : Nat := (plan.map w.takes).sum

theorem run_time (w : World α) (plan : List α) : ∀ rest now pids,
    now ≤ (run w plan rest now pids).last ∧ (run w plan rest now pids).last ≤ now + oneByOne w rest := by
  intro rest
  induction rest with
  | nil => intro now pids; simp [run, oneByOne]
  | cons n rest ih =>
    intro now pids
    have e : oneByOne w (n :: rest) = w.takes n + oneByOne w rest := by simp [oneByOne]
    rw [e]
    unfold run
    split
    · next p _ =>
      have h := ih (max now (ends w n p.2 now)) pids
      have : ends w n p.2 now ≤ now + w.takes n := Nat.min_le_right ..
      simp only [after_last]
      omega
    · have h := ih (now + w.takes n) (startBeside plan now (w.beside n) pids)
      simp only [after_last]
      omega

/-- **Side by side is never slower than one after the other**, whatever each
script takes. -/
theorem together_is_never_slower (w : World α) (plan : List α) (t0 : Nat) :
    (whole w plan t0).last ≤ t0 + oneByOne w plan := (run_time w plan plan t0 []).2

theorem turns_in_order (w : World α) (plan : List α) : ∀ rest now pids,
    ((run w plan rest now pids).events.map (·.name)) = rest ∧
      ∀ e ∈ (run w plan rest now pids).events, e.stop ≤ (run w plan rest now pids).last := by
  intro rest
  induction rest with
  | nil => intro now pids; simp [run]
  | cons n rest ih =>
    intro now pids
    unfold run
    split
    · next p _ =>
      have h := ih (max now (ends w n p.2 now)) pids
      have t := (run_time w plan rest (max now (ends w n p.2 now)) pids).1
      simp only [after_events, after_last, List.map_cons, h.1, List.mem_cons, forall_eq_or_imp, true_and]
      exact ⟨by omega, h.2⟩
    · have h := ih (now + w.takes n) (startBeside plan now (w.beside n) pids)
      have t := (run_time w plan rest (now + w.takes n) (startBeside plan now (w.beside n) pids)).1
      simp only [after_events, after_last, List.map_cons, h.1, List.mem_cons, forall_eq_or_imp, true_and]
      exact ⟨t, h.2⟩

/-- **Nothing is left out**: every planned script gets its turn, in the
plan's order, and has ended when the run has. -/
theorem every_script_has_its_turn (w : World α) (plan : List α) (t0 : Nat) :
    ((whole w plan t0).events.map (·.name)) = plan ∧
      ∀ e ∈ (whole w plan t0).events, e.stop ≤ (whole w plan t0).last := turns_in_order w plan plan t0 []

theorem no_faster_than (w : World α) (plan : List α) : ∀ rest now pids,
    (∀ p ∈ pids, p.2 ≤ now) → ∀ n ∈ rest, w.takes n ≤ (run w plan rest now pids).last := by
  intro rest
  induction rest with
  | nil => intro now pids _ n h; cases h
  | cons m rest ih =>
    intro now pids hp n hn
    unfold run
    split
    · next p hf =>
      have hs : p.2 ≤ now := hp p (List.mem_of_find?_eq_some hf)
      have t := (run_time w plan rest (max now (ends w m p.2 now)) pids).1
      have he : w.takes m ≤ ends w m p.2 now := by unfold ends; omega
      simp only [after_last]
      rcases List.mem_cons.mp hn with rfl | hn
      · omega
      · exact ih _ _ (fun q hq => by have := hp q hq; omega) n hn
    · have t := (run_time w plan rest (now + w.takes m) (startBeside plan now (w.beside m) pids)).1
      simp only [after_last]
      rcases List.mem_cons.mp hn with rfl | hn
      · omega
      · refine ih _ _ (fun q hq => ?_) n hn
        have key : ∀ bs pids, (∀ p ∈ pids, p.2 ≤ now) → ∀ q ∈ startBeside plan now bs pids, q.2 ≤ now := by
          intro bs
          induction bs with
          | nil => intro pids h q hq; exact h q hq
          | cons b bs ihb =>
            intro pids h q hq
            refine ihb _ (fun p hp => ?_) q hq
            split at hp
            · rcases List.mem_append.mp hp with hp | hp
              · exact h p hp
              · simp only [List.mem_singleton] at hp; subst hp; exact Nat.le_refl _
            · exact h p hp
        have := key _ _ hp q hq
        omega

/-- No run is faster than the script that takes longest, so a run in which
all the others go beside that one cannot be improved on. -/
theorem no_faster_than_the_longest (w : World α) (plan : List α) (t0 : Nat) :
    ∀ n ∈ plan, w.takes n ≤ (whole w plan t0).last := no_faster_than w plan plan t0 [] (by simp)

/-- **What is in front starts only when everything before it in the plan has
ended**, so a script that needs an earlier one, and is not named to run
beside it, finds it installed. -/
theorem in_front_waits_for_all_before (w : World α) (plan : List α) (t0 : Nat) :
    (whole w plan t0).events.Pairwise fun a b => b.front = true → a.stop ≤ b.start := by
  have late : ∀ rest now pids, ∀ e ∈ (run w plan rest now pids).events, e.front = true → now ≤ e.start := by
    intro rest
    induction rest with
    | nil => intro now pids e he; simp [run] at he
    | cons n rest ih =>
      intro now pids e he hf
      unfold run at he
      split at he <;> rcases List.mem_cons.mp he with rfl | he
      · cases hf
      · have := ih _ _ e he hf; omega
      · exact Nat.le_refl _
      · have := ih _ _ e he hf; omega
  have all : ∀ rest now pids,
      (run w plan rest now pids).events.Pairwise fun a b => b.front = true → a.stop ≤ b.start := by
    intro rest
    induction rest with
    | nil => intro now pids; simp [run]
    | cons n rest ih =>
      intro now pids
      unfold run
      split
      · exact List.pairwise_cons.mpr ⟨fun e he hf => by have := late _ _ _ e he hf; simp only; omega, ih _ _⟩
      · exact List.pairwise_cons.mpr ⟨fun e he hf => late _ _ _ e he hf, ih _ _⟩
  exact all plan t0 []

/-! ### Each script is started once -/

/-- Every script the run started, those beside another first. -/
def starts (d : Done α) : List α := d.pids.map (·.1) ++ (d.events.filter (·.front)).map (·.name)

theorem startBeside_names (plan : List α) (now : Nat) : ∀ bs pids, (pids.map (·.1)).Nodup →
    ((startBeside plan now bs pids).map (·.1)).Nodup ∧
      (∀ x ∈ pids.map (·.1), x ∈ (startBeside plan now bs pids).map (·.1)) ∧
      ∀ x ∈ (startBeside plan now bs pids).map (·.1), x ∈ pids.map (·.1) ∨ (x ∈ plan ∧ x ∈ bs) := by
  intro bs
  induction bs with
  | nil => intro pids h; exact ⟨h, fun _ h => h, fun _ h => .inl h⟩
  | cons b bs ih =>
    intro pids h
    unfold startBeside
    split
    · next hb =>
      have hn : ((pids ++ [(b, now)]).map (·.1)).Nodup := by
        rw [List.map_append, List.nodup_append]
        refine ⟨h, by simp, fun x hx y hy => ?_⟩
        simp only [List.map_cons, List.map_nil, List.mem_singleton] at hy
        rintro rfl
        exact hb.2 (hy ▸ hx)
      obtain ⟨h1, h2, h3⟩ := ih _ hn
      refine ⟨h1, fun x hx => h2 x (by rw [List.map_append]; exact List.mem_append_left _ hx), fun x hx => ?_⟩
      rcases h3 x hx with h | ⟨h, h'⟩
      · rw [List.map_append] at h
        rcases List.mem_append.mp h with h | h
        · exact .inl h
        · simp only [List.map_cons, List.map_nil, List.mem_singleton] at h
          subst h
          exact .inr ⟨hb.1, List.mem_cons_self ..⟩
      · exact .inr ⟨h, List.mem_cons_of_mem _ h'⟩
    · obtain ⟨h1, h2, h3⟩ := ih _ h
      exact ⟨h1, h2, fun x hx => (h3 x hx).imp id fun h => ⟨h.1, List.mem_cons_of_mem _ h.2⟩⟩

theorem run_starts (w : World α) (plan : List α) : ∀ rest now pids, (pids.map (·.1)).Nodup → rest.Nodup →
    (∀ a ∈ rest, a ∈ plan ∧ a ∉ w.beside a) → rest.Pairwise (fun a b => a ∉ w.beside b) →
    let d := run w plan rest now pids
    (d.pids.map (·.1)).Nodup ∧ (∀ x ∈ pids.map (·.1), x ∈ d.pids.map (·.1)) ∧
      (∀ x ∈ d.pids.map (·.1), x ∈ pids.map (·.1) ∨ (x ∈ plan ∧ ∃ m ∈ rest, x ∈ w.beside m)) ∧
      (∀ e ∈ d.events, e.front = true → e.name ∉ d.pids.map (·.1)) ∧
      ∀ e ∈ d.events, e.front = false → e.name ∈ d.pids.map (·.1) := by
  intro rest
  induction rest with
  | nil => intro now pids h _ _ _; simp only [run]; exact ⟨h, fun _ h => h, fun _ h => .inl h, by simp, by simp⟩
  | cons n rest ih =>
    intro now pids h hnd hs hp
    have hnd' := (List.nodup_cons.mp hnd).2
    have hs' : ∀ a ∈ rest, a ∈ plan ∧ a ∉ w.beside a := fun a ha => hs a (List.mem_cons_of_mem _ ha)
    have hp' := List.pairwise_cons.mp hp
    unfold run
    split
    · next p hf =>
      obtain ⟨h1, h2, h3, h4, h5⟩ := ih (max now (ends w n p.2 now)) pids h hnd' hs' hp'.2
      have hn : n ∈ pids.map (·.1) := by
        have hname := List.find?_some hf
        simp only [decide_eq_true_eq] at hname
        exact hname ▸ List.mem_map_of_mem (List.mem_of_find?_eq_some hf)
      refine ⟨h1, h2, fun x hx => (h3 x hx).imp id fun ⟨a, m, hm, b⟩ => ⟨a, m, List.mem_cons_of_mem _ hm, b⟩, ?_, ?_⟩
      · intro e he hfr
        rcases List.mem_cons.mp he with rfl | he
        · cases hfr
        · exact h4 e he hfr
      · intro e he hfr
        rcases List.mem_cons.mp he with rfl | he
        · exact h2 _ hn
        · exact h5 e he hfr
    · next hf =>
      obtain ⟨g1, g2, g3⟩ := startBeside_names plan now (w.beside n) pids h
      obtain ⟨h1, h2, h3, h4, h5⟩ := ih (now + w.takes n) _ g1 hnd' hs' hp'.2
      have hn : n ∉ pids.map (·.1) := by
        intro hn
        obtain ⟨p, _, rfl⟩ := List.mem_map.mp hn
        have := List.find?_eq_none.mp hf p ‹p ∈ pids›
        simp at this
      refine ⟨h1, fun x hx => h2 x (g2 x hx), fun x hx => ?_, ?_, ?_⟩
      · rcases h3 x hx with h | ⟨a, m, hm, b⟩
        · exact (g3 x h).imp id fun h => ⟨h.1, n, List.mem_cons_self .., h.2⟩
        · exact .inr ⟨a, m, List.mem_cons_of_mem _ hm, b⟩
      · intro e he hfr
        rcases List.mem_cons.mp he with rfl | he
        · intro hx
          rcases h3 _ hx with h | ⟨_, m, hm, b⟩
          · rcases g3 _ h with h | h
            · exact hn h
            · exact (hs n (List.mem_cons_self ..)).2 h.2
          · exact hp'.1 m hm b
        · exact h4 e he hfr
      · intro e he hfr
        rcases List.mem_cons.mp he with rfl | he
        · cases hfr
        · exact h5 e he hfr

/-- **Each planned script is started exactly once**, as long as a script only
names ones after it to run beside it (`real_beside_names_later_ones`). -/
theorem each_script_is_started_once (w : World α) (plan : List α) (t0 : Nat) (hnd : plan.Nodup)
    (hs : ∀ a ∈ plan, a ∉ w.beside a) (hp : plan.Pairwise (fun a b => a ∉ w.beside b)) :
    (starts (whole w plan t0)).Nodup ∧ ∀ n, n ∈ starts (whole w plan t0) ↔ n ∈ plan := by
  obtain ⟨h1, _, h3, h4, h5⟩ := run_starts w plan plan t0 [] (by simp) hnd (fun a ha => ⟨ha, hs a ha⟩) hp
  have names := (every_script_has_its_turn w plan t0).1
  have sub : (((whole w plan t0).events.filter (·.front)).map (·.name)).Sublist plan := by
    have := (List.filter_sublist (p := fun e : Event α => e.front) (l := (whole w plan t0).events)).map (·.name)
    rwa [names] at this
  refine ⟨List.nodup_append.mpr ⟨h1, hnd.sublist sub, fun x hx y hy => ?_⟩, fun n => ⟨fun h => ?_, fun h => ?_⟩⟩
  · rintro rfl
    obtain ⟨e, he, rfl⟩ := List.mem_map.mp hy
    exact h4 e (List.mem_filter.mp he).1 (List.mem_filter.mp he).2 hx
  · rcases List.mem_append.mp h with h | h
    · rcases h3 n h with h | h
      · simp at h
      · exact h.1
    · exact sub.subset h
  · rw [← names] at h
    obtain ⟨e, he, rfl⟩ := List.mem_map.mp h
    cases hf : e.front with
    | true => exact List.mem_append_right _ (List.mem_map_of_mem (List.mem_filter.mpr ⟨he, hf⟩))
    | false => exact List.mem_append_left _ (h5 e he hf)

end Run

end Dotfiles.Setup
