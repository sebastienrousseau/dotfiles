/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Pausing the agents that run

`dot agent suspend` and `dot agent resume` (`plugins/agent/libexec/incident.sh`):
which processes are paused, and which go on again. A process is a number,
and the system gives the number of one that has ended to another, so each is
known by its number and by when it was born.
-/

namespace Dotfiles.Incident

structure Proc where
  pid : Nat
  parent : Nat
  ended : Bool
  stopped : Bool
  agent : Bool
deriving Repr, DecidableEq

/-- What the system lists at one time. -/
abbrev Table := List Proc

def look (t : Table) (pid : Nat) : Option Proc := t.find? (·.pid == pid)

/-- How many listed processes `left` still holds for: what a walk uses up. -/
def unseen (t : Table) (by_ : Proc → Nat) (seen : List Nat) : Nat :=
  (t.filter fun p => decide (by_ p ∉ seen)).length

theorem unseen_less {t : Table} {by_ : Proc → Nat} {seen : List Nat} {p : Proc}
    (hp : p ∈ t) (hs : by_ p ∉ seen) : unseen t by_ (by_ p :: seen) < unseen t by_ seen := by
  unfold unseen
  induction t with
  | nil => cases hp
  | cons q t ih =>
    have le : (t.filter fun r => decide (by_ r ∉ by_ p :: seen)).length
        ≤ (t.filter fun r => decide (by_ r ∉ seen)).length := by
      clear ih hp
      induction t with
      | nil => simp
      | cons r t ih =>
        simp only [List.filter_cons, List.mem_cons, not_or]
        by_cases a : by_ r = by_ p <;> by_cases b : by_ r ∈ seen <;>
          simp_all [List.mem_cons] <;> omega
    rcases List.mem_cons.mp hp with rfl | hq
    · simp only [List.filter_cons, List.mem_cons, true_or, not_true, decide_false, hs,
        not_false_eq_true, decide_true, ite_true, List.length_cons]
      exact Nat.lt_succ_of_le (by simpa using le)
    · have := ih hq
      simp only [List.filter_cons, List.mem_cons, not_or]
      by_cases a : by_ q = by_ p <;> by_cases b : by_ q ∈ seen <;>
        simp_all [List.mem_cons] <;> omega

/-- `pid`, its parent, the parent of that one and so on, as far as they are
listed, added to `seen`. -/
def climb (t : Table) (seen : List Nat) (pid : Nat) : List Nat :=
  if _hs : pid ∈ seen then seen
  else match _h : look t pid with
    | none => seen
    | some p => climb t (pid :: seen) p.parent
termination_by unseen t Proc.pid seen
decreasing_by
  have hp := List.mem_of_find?_eq_some _h
  have he : p.pid = pid := by simpa using List.find?_some _h
  subst he; exact unseen_less hp _hs

/-- The processes that run this very command: itself and all above it. -/
def above (t : Table) (self : Nat) : List Nat := climb t [] self

def isAgent (t : Table) (pid : Nat) : Bool := (look t pid).any (·.agent)

/-- `_inc_roots`: the agents that may be paused. One that runs this command
may not, and one that another agent started is paused with that one. -/
def isRoot (t : Table) (self : Nat) (p : Proc) : Bool :=
  p.agent && !(above t self).contains p.pid &&
    (climb t [] p.parent).all fun q => !isAgent t q || (above t self).contains q

def roots (t : Table) (self : Nat) : List Nat := (t.filter (isRoot t self)).map Proc.pid

def children (t : Table) (pid : Nat) : List Nat := (t.filter (·.parent == pid)).map Proc.pid

/-- The queue of `_inc_tree`: what is taken from it is noted, and its
children wait at the end. Also counts how often it looked. -/
def spread (t : Table) (seen : List Nat) : Nat → List Nat → List Nat
  | 0, _ => seen
  | _, [] => seen
  | n + 1, pid :: rest =>
    if pid ∈ seen then spread t seen n rest
    else spread t (seen ++ [pid]) n (rest ++ children t pid)

/-- `_inc_tree`: `root` and all below it, parents first, that still live. -/
def everyone (t : Table) (root : Nat) : List Nat := spread t [] (t.length + 1) [root]
def tree (t : Table) (root : Nat) : List Proc :=
  ((everyone t root).filterMap (look t)).filter (!·.ended)

/-- `low` is `high`, or was started by it, or by one it started, and so on. -/
inductive Below (t : Table) : Nat → Nat → Prop
  | itself (pid : Nat) : Below t pid pid
  | child (p : Proc) (high : Nat) : p ∈ t → Below t p.parent high → Below t p.pid high

/-! ## Which agents -/

theorem climb_keeps (t : Table) (seen : List Nat) (pid x : Nat) (h : x ∈ seen) :
    x ∈ climb t seen pid := by
  fun_induction climb t seen pid with
  | case1 => exact h
  | case2 => exact h
  | case3 _ _ _ _ _ ih => exact ih (List.mem_cons_of_mem _ h)

/-- Who started one that is in the list is in it too. -/
theorem climb_is_closed (t : Table) (seen : List Nat) (pid : Nat)
    (h : ∀ x ∈ seen, ∀ p, look t x = some p → p.parent ∈ seen ∨ look t p.parent = none ∨ p.parent = pid) :
    ∀ x ∈ climb t seen pid, ∀ p, look t x = some p →
      p.parent ∈ climb t seen pid ∨ look t p.parent = none := by
  fun_induction climb t seen pid with
  | case1 seen pid hs =>
    intro x hx p hp
    rcases h x hx p hp with a | a | a
    · exact .inl a
    · exact .inr a
    · exact .inl (a ▸ hs)
  | case2 seen pid hs none =>
    intro x hx p hp
    rcases h x hx p hp with a | a | a
    · exact .inl a
    · exact .inr a
    · exact .inr (a ▸ none)
  | case3 seen pid hs q hq ih =>
    apply ih
    intro x hx p hp
    rcases List.mem_cons.mp hx with rfl | hx
    · rw [hq] at hp; cases hp; exact .inr (.inr rfl)
    · rcases h x hx p hp with a | a | a
      · exact .inl (List.mem_cons_of_mem _ a)
      · exact .inr (.inl a)
      · exact .inl (a ▸ List.mem_cons_self)

theorem climb_starts (t : Table) (pid : Nat) (p : Proc) (h : look t pid = some p) :
    pid ∈ climb t [] pid := by
  rw [climb, dite_eq_right (by simp)]
  split
  · simp_all
  · exact climb_keeps t _ _ _ List.mem_cons_self

/-- Two running processes never have the same number. -/
def Distinct (t : Table) : Prop := ∀ p ∈ t, look t p.pid = some p

theorem Below.trans {t : Table} {a b c : Nat} (h : Below t a b) (g : Below t b c) : Below t a c := by
  induction h with
  | itself => exact g
  | child p _ hp _ ih => exact .child p _ hp (ih g)

theorem Below.listed {t : Table} {low high : Nat} (d : Distinct t) (b : Below t low high)
    (h : ∃ p, look t high = some p) : ∃ p, look t low = some p := by
  cases b with
  | itself => exact h
  | child p _ hp _ => exact ⟨p, d p hp⟩

theorem reaches {t : Table} (d : Distinct t) {from_ low high : Nat}
    (hl : low ∈ climb t [] from_) (hh : ∃ p, look t high = some p) (b : Below t low high) :
    high ∈ climb t [] from_ := by
  induction b with
  | itself => exact hl
  | child p high hp b ih =>
    rcases climb_is_closed t [] from_ (by simp) p.pid hl p (d p hp) with a | a
    · exact ih a hh
    · obtain ⟨q, hq⟩ := b.listed d hh
      simp [a] at hq

theorem climb_is_above (t : Table) (seen : List Nat) (pid low : Nat)
    (hp : Below t low pid) (h : ∀ x ∈ seen, Below t low x) : ∀ x ∈ climb t seen pid, Below t low x := by
  fun_induction climb t seen pid with
  | case1 => exact h
  | case2 => exact h
  | case3 seen pid hs p hq ih =>
    have he : p.pid = pid := by simpa using List.find?_some hq
    apply ih
    · exact hp.trans (he ▸ .child p _ (List.mem_of_find?_eq_some hq) (.itself _))
    · intro x hx
      rcases List.mem_cons.mp hx with rfl | hx
      · exact hp
      · exact h x hx

theorem root_facts {t : Table} {self r : Nat} (h : r ∈ roots t self) :
    ∃ p ∈ t, p.pid = r ∧ p.agent = true ∧ r ∉ above t self ∧
      ∀ q ∈ climb t [] p.parent, isAgent t q = true → q ∈ above t self := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp h
  obtain ⟨hm, hr⟩ := List.mem_filter.mp hp
  simp only [isRoot, Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true, Bool.or_eq_true,
    List.contains_eq_mem, decide_eq_true_eq, decide_eq_false_iff_not] at hr
  refine ⟨p, hm, rfl, hr.1.1, hr.1.2, fun q hq ha => ?_⟩
  rcases hr.2 q hq with a | a
  · simp [ha] at a
  · exact a

/-- **Only an agent is ever chosen.** -/
theorem only_agents_are_chosen {t : Table} {self r : Nat} (h : r ∈ roots t self) :
    ∃ p ∈ t, p.pid = r ∧ p.agent = true := by
  obtain ⟨p, hp, he, ha, _⟩ := root_facts h
  exact ⟨p, hp, he, ha⟩

/-- **The command never pauses itself**, nor what it runs in: it would not
come back to say what it did. -/
theorem this_command_goes_on {t : Table} (d : Distinct t) {self r : Nat} {me : Proc}
    (hs : look t self = some me) (h : r ∈ roots t self) : ¬ Below t self r := by
  obtain ⟨p, hp, rfl, _, no, _⟩ := root_facts h
  exact fun b => no (reaches d (climb_starts t self me hs) ⟨p, d p hp⟩ b)

/-- **Each agent is paused once:** one that another agent started goes with
that one, and is not chosen beside it. -/
theorem no_agent_is_chosen_twice {t : Table} (d : Distinct t) {self a b : Nat}
    (ha : a ∈ roots t self) (hb : b ∈ roots t self) (h : Below t a b) : a = b := by
  obtain ⟨p, hp, rfl, _, _, up⟩ := root_facts ha
  obtain ⟨q, hq, rfl, qa, no, _⟩ := root_facts hb
  generalize hx : p.pid = x at h
  cases h with
  | itself => rfl
  | child r _ hr b =>
    have : r = p := by have := d r hr; rw [← hx, d p hp] at this; exact (Option.some.inj this).symm
    subst this
    have hq' := d q hq
    obtain ⟨m, hm⟩ := b.listed d ⟨q, hq'⟩
    exact absurd (up q.pid (reaches d (climb_starts t _ m hm) ⟨q, hq'⟩ b) (by simp [isAgent, hq', qa])) no

/-- **`--all` misses no agent:** each one that runs is chosen or was started
below one that is, unless this command runs in it. (`rank`: nobody is their
own ancestor.) -/
theorem all_misses_no_agent {t : Table} (rank : Nat → Nat)
    (hrank : ∀ p ∈ t, rank p.parent < rank p.pid) {self : Nat} (p : Proc) (hp : p ∈ t)
    (ha : p.agent = true) (no : p.pid ∉ above t self) : ∃ r ∈ roots t self, Below t p.pid r := by
  generalize hn : rank p.pid = n
  induction n using Nat.strongRecOn generalizing p with
  | _ n ih =>
    by_cases hr : isRoot t self p = true
    · exact ⟨p.pid, List.mem_map.mpr ⟨p, List.mem_filter.mpr ⟨hp, hr⟩, rfl⟩, .itself _⟩
    · have : ∃ q ∈ climb t [] p.parent, isAgent t q = true ∧ q ∉ above t self := by
        apply Classical.byContradiction
        intro none
        apply hr
        simp only [isRoot, ha, Bool.true_and, Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true,
          Bool.or_eq_true, List.contains_eq_mem, decide_eq_true_eq, decide_eq_false_iff_not]
        refine ⟨no, fun q hq => ?_⟩
        by_cases a : isAgent t q = true
        · exact .inr (Classical.byContradiction fun g => none ⟨q, hq, a, g⟩)
        · exact .inl (by simpa using a)
      obtain ⟨q, hq, qa, qno⟩ := this
      have up := climb_is_above t [] p.parent p.parent (.itself _) (by simp) q hq
      have lower : ∀ {a b}, Below t a b → rank b ≤ rank a := by
        intro a b h
        induction h with
        | itself => exact Nat.le_refl _
        | child r _ hr _ ih => have := hrank r hr; omega
      cases hl : look t q with
      | none => simp [isAgent, hl] at qa
      | some m =>
        have hm := List.mem_of_find?_eq_some hl
        have he : m.pid = q := by simpa using List.find?_some hl
        subst he
        have := hrank p hp
        have := lower up
        obtain ⟨r, hr, b⟩ := ih (rank m.pid) (by omega) m hm (by simpa [isAgent, hl] using qa) qno rfl
        exact ⟨r, hr, .child p _ hp (up.trans b)⟩

/-! ## What is below one -/

/-- A list in which each comes after the one that started it, and once. -/
inductive Led (t : Table) (root : Nat) : List Nat → Prop
  | nil : Led t root []
  | next (l : List Nat) (x : Nat) : Led t root l → x ∉ l →
      (x = root ∨ ∃ p ∈ t, p.pid = x ∧ p.parent ∈ l) → Led t root (l ++ [x])

theorem spread_leads (t : Table) (root : Nat) (n : Nat) (seen queue : List Nat) (h : Led t root seen)
    (hq : ∀ x ∈ queue, x = root ∨ ∃ p ∈ t, p.pid = x ∧ p.parent ∈ seen) :
    Led t root (spread t seen n queue) := by
  fun_induction spread t seen n queue with
  | case1 => exact h
  | case2 => exact h
  | case3 seen n pid rest hs ih => exact ih h fun x hx => hq x (List.mem_cons_of_mem _ hx)
  | case4 seen n pid rest hs ih =>
    apply ih (.next _ _ h hs (hq _ List.mem_cons_self))
    intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · rcases hq x (List.mem_cons_of_mem _ hx) with a | ⟨p, a, b, c⟩
      · exact .inl a
      · exact .inr ⟨p, a, b, List.mem_append_left _ c⟩
    · obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hx
      obtain ⟨hm, hc⟩ := List.mem_filter.mp hp
      exact .inr ⟨p, hm, rfl, List.mem_append_right _ (by simpa using hc)⟩

/-- **Parents come first, and nobody twice:** one that is stopped starts
no more, so what it started is looked for after it. -/
theorem parents_come_first (t : Table) (root : Nat) : Led t root (everyone t root) :=
  spread_leads t root _ [] [root] .nil (by simp)

theorem Led.under {t : Table} {root : Nat} {l : List Nat} (h : Led t root l) :
    ∀ x ∈ l, Below t x root := by
  induction h with
  | nil => simp
  | next l x _ _ hx ih =>
    intro y hy
    rcases List.mem_append.mp hy with hy | hy
    · exact ih y hy
    · obtain rfl : y = x := by simpa using hy
      rcases hx with rfl | ⟨p, hp, rfl, hl⟩
      · exact .itself _
      · exact .child p _ hp (ih _ hl)

/-- **Only what the agent started is paused with it.** -/
theorem only_its_own_are_paused (t : Table) (root x : Nat) (h : x ∈ everyone t root) :
    Below t x root := (parents_come_first t root).under x h

theorem unseen_children (t : Table) (seen : List Nat) (pid : Nat) (h : pid ∉ seen) :
    (children t pid).length + unseen t Proc.parent (seen ++ [pid]) = unseen t Proc.parent seen := by
  unfold children unseen
  induction t with
  | nil => rfl
  | cons p t ih =>
    simp only [List.filter_cons, List.length_map]
    by_cases a : p.parent = pid
    · subst a; simp [h] at ih ⊢; omega
    · by_cases b : p.parent ∈ seen <;> simp [a, b] at ih ⊢ <;> omega

/-- With `length + 1` looks the queue is always empty at the end. -/
theorem spread_is_closed (t : Table) (n : Nat) (seen queue : List Nat)
    (room : queue.length + unseen t Proc.parent seen ≤ n)
    (h : ∀ p ∈ t, p.parent ∈ seen → p.pid ∈ seen ∨ p.pid ∈ queue) :
    (∀ x ∈ queue, x ∈ spread t seen n queue) ∧ (∀ x ∈ seen, x ∈ spread t seen n queue) ∧
      ∀ p ∈ t, p.parent ∈ spread t seen n queue → p.pid ∈ spread t seen n queue := by
  fun_induction spread t seen n queue with
  | case1 seen queue =>
    have : queue = [] := List.eq_nil_of_length_eq_zero (by omega)
    subst this
    exact ⟨by simp, fun _ h => h, fun p hp hx => by simpa using h p hp hx⟩
  | case2 seen n => exact ⟨by simp, fun _ h => h, fun p hp hx => by simpa using h p hp hx⟩
  | case3 seen n pid rest hs ih =>
    simp only [List.length_cons] at room
    obtain ⟨a, b, c⟩ := ih (by omega) fun p hp hx => by
      rcases h p hp hx with g | g
      · exact .inl g
      · rcases List.mem_cons.mp g with g | g
        · exact .inl (g ▸ hs)
        · exact .inr g
    refine ⟨fun x hx => ?_, b, c⟩
    rcases List.mem_cons.mp hx with rfl | hx
    · exact b _ hs
    · exact a _ hx
  | case4 seen n pid rest hs ih =>
    have := unseen_children t seen pid hs
    simp only [List.length_cons] at room
    obtain ⟨a, b, c⟩ := ih (by simp only [List.length_append]; omega) fun p hp hx => by
      rcases List.mem_append.mp hx with g | g
      · rcases h p hp g with g | g
        · exact .inl (List.mem_append_left _ g)
        · rcases List.mem_cons.mp g with g | g
          · exact .inl (List.mem_append_right _ (by simp [g]))
          · exact .inr (List.mem_append_left _ g)
      · refine .inr (List.mem_append_right _ (List.mem_map.mpr ⟨p, List.mem_filter.mpr ⟨hp, ?_⟩, rfl⟩))
        simpa using g
    refine ⟨fun x hx => ?_, fun x hx => b x (List.mem_append_left _ hx), c⟩
    rcases List.mem_cons.mp hx with rfl | hx
    · exact b _ (List.mem_append_right _ (by simp))
    · exact a _ (List.mem_append_left _ hx)

/-- **Everything the agent started is paused with it**, however deep, and
the search ends after at most one look more than there are processes. -/
theorem everything_below_is_paused (t : Table) (root x : Nat) (h : Below t x root) :
    x ∈ everyone t root := by
  have room : [root].length + unseen t Proc.parent [] ≤ t.length + 1 := by
    have := List.length_filter_le (fun p => decide (Proc.parent p ∉ ([] : List Nat))) t
    simp only [unseen, List.length_singleton]; omega
  have all := spread_is_closed t (t.length + 1) [] [root] room (by simp)
  have a := all.1
  have c := all.2.2
  unfold everyone
  clear room all
  induction h with
  | itself => exact a _ (by simp)
  | child p _ hp _ ih => exact c p hp (ih a c)

/-! ## The signals -/

/-- When each process was born, at one time: "" for one that is gone. -/
abbrev Births := Nat → String

/-- `_inc_signal`: a signal goes only to the process that was born then. -/
def reaches_ (now : Births) (pid : Nat) (born : String) : Bool :=
  decide (1 < pid) && born != "" && now pid == born

/-- A line of the record: a process, and whether it is for dot to stop it.
One that somebody had stopped before is noted, and left to them. -/
structure Row where
  pid : Nat
  born : String
  paused : Bool
deriving Repr, DecidableEq

/-- One turn of `_inc_new`. -/
def note (now : Births) (known : List Row) (p : Proc) : List Row :=
  if known.any (·.pid == p.pid) || now p.pid == "" then known
  else known ++ [⟨p.pid, now p.pid, !p.stopped⟩]

def notes (now : Births) (known : List Row) (found : List Proc) : List Row :=
  found.foldl (note now) known

/-- `_inc_pause`: look, note what is new, stop it, and look again until a look
finds nothing new. Gives the record, who was sent a stop, and whether it came
to an end within the looks it has. -/
def pause (root : Nat) : List (Table × Births) → List Row → List Row × List Nat × Bool
  | [], known => (known, [], false)
  | (t, now) :: more, known =>
    let after := notes now known (tree t root)
    let fresh := (after.drop known.length).filter (·.paused)
    if fresh.isEmpty then (after, [], true)
    else
      let rest := pause root more after
      (rest.1, (fresh.filter fun r => reaches_ now r.pid r.born).map (·.pid) ++ rest.2.1, rest.2.2)

/-- `_inc_wake`: the last that was stopped goes on first. -/
def wake (now : Births) (record : List Row) : List Nat :=
  ((record.reverse.filter (·.paused)).filter fun r => reaches_ now r.pid r.born).map (·.pid)

theorem note_facts (now : Births) (known : List Row) (p : Proc) (r : Row) (h : r ∈ note now known p) :
    r ∈ known ∨ (r = ⟨p.pid, now p.pid, !p.stopped⟩ ∧ now p.pid ≠ "") := by
  unfold note at h
  split at h
  · exact .inl h
  · rename_i no
    rcases List.mem_append.mp h with h | h
    · exact .inl h
    · refine .inr ⟨by simpa using h, fun e => no (by simp [e])⟩

theorem notes_facts (now : Births) (found : List Proc) (known : List Row) (r : Row)
    (h : r ∈ notes now known found) :
    r ∈ known ∨ ∃ p ∈ found, r = ⟨p.pid, now p.pid, !p.stopped⟩ ∧ now p.pid ≠ "" := by
  induction found generalizing known with
  | nil => exact .inl h
  | cons p found ih =>
    rcases ih _ h with h | ⟨q, hq, e⟩
    · rcases note_facts now known p r h with h | h
      · exact .inl h
      · exact .inr ⟨p, List.mem_cons_self, h⟩
    · exact .inr ⟨q, List.mem_cons_of_mem _ hq, e⟩

/-- Every line of the record was seen by one of the looks. -/
theorem pause_facts (root : Nat) (looks : List (Table × Births)) (known : List Row) (r : Row)
    (h : r ∈ (pause root looks known).1) :
    r ∈ known ∨ ∃ look ∈ looks, ∃ p ∈ tree look.1 root,
      r = ⟨p.pid, look.2 p.pid, !p.stopped⟩ ∧ look.2 p.pid ≠ "" := by
  induction looks generalizing known with
  | nil => exact .inl h
  | cons look looks ih =>
    have step : r ∈ notes look.2 known (tree look.1 root) → r ∈ known ∨ ∃ l ∈ look :: looks,
        ∃ p ∈ tree l.1 root, r = ⟨p.pid, l.2 p.pid, !p.stopped⟩ ∧ l.2 p.pid ≠ "" := fun h => by
      rcases notes_facts look.2 _ known r h with h | h
      · exact .inl h
      · exact .inr ⟨look, List.mem_cons_self, h⟩
    simp only [pause] at h
    split at h
    · exact step h
    · rcases ih _ h with h | ⟨l, hl, e⟩
      · exact step h
      · exact .inr ⟨l, List.mem_cons_of_mem _ hl, e⟩

/-- **What goes on again is what dot had stopped, and nothing else:** the
process was seen below the agent, it was running then, and it is still the one
that was born at that time. One whose number was given to another gets no
signal, and one that somebody else had stopped stays so. -/
theorem only_what_was_paused_goes_on (root : Nat) (looks : List (Table × Births)) (later : Births)
    (pid : Nat) (h : pid ∈ wake later (pause root looks []).1) :
    ∃ look ∈ looks, ∃ p ∈ tree look.1 root, p.pid = pid ∧ p.stopped = false ∧
      later pid = look.2 pid ∧ look.2 pid ≠ "" ∧ 1 < pid := by
  obtain ⟨r, hr, rfl⟩ := List.mem_map.mp h
  obtain ⟨hr, hs⟩ := List.mem_filter.mp hr
  obtain ⟨hr, hp⟩ := List.mem_filter.mp hr
  rcases pause_facts root looks [] r (List.mem_reverse.mp hr) with h | ⟨look, hl, p, hm, rfl, he⟩
  · cases h
  · simp only [reaches_, Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at hs
    exact ⟨look, hl, p, hm, rfl, by simpa using hp, hs.2, he, hs.1.1⟩

theorem notes_keep (now : Births) (found : List Proc) (known : List Row) :
    ∀ r ∈ known, r ∈ notes now known found := by
  induction found generalizing known with
  | nil => exact fun _ h => h
  | cons p found ih =>
    intro r h
    apply ih
    unfold note
    split
    · exact h
    · exact List.mem_append_left _ h

theorem notes_cover (now : Births) (found : List Proc) (known : List Row) :
    ∀ p ∈ found, now p.pid ≠ "" → ∃ r ∈ notes now known found, r.pid = p.pid := by
  induction found generalizing known with
  | nil => simp
  | cons q found ih =>
    intro p hp alive
    rcases List.mem_cons.mp hp with rfl | hp
    · by_cases k : known.any (·.pid == p.pid) = true
      · obtain ⟨r, hr, e⟩ := List.any_eq_true.mp k
        refine ⟨r, notes_keep now found _ r ?_, by simpa using e⟩
        simp [note, k, hr]
      · refine ⟨⟨p.pid, now p.pid, !p.stopped⟩, notes_keep now found _ _ ?_, rfl⟩
        simp [note, k, alive]
    · exact ih _ p hp alive

/-- **When it says "paused", nothing was left out:** a last look found no
process of the agent, or of one it started, that is not in the record. -/
theorem paused_means_all_of_them (root : Nat) (looks : List (Table × Births)) (known : List Row)
    (h : (pause root looks known).2.2 = true) :
    ∃ look ∈ looks, ∀ p ∈ tree look.1 root, look.2 p.pid ≠ "" →
      ∃ r ∈ (pause root looks known).1, r.pid = p.pid := by
  induction looks generalizing known with
  | nil => cases h
  | cons look looks ih =>
    simp only [pause] at h ⊢
    split
    · exact ⟨look, List.mem_cons_self, notes_cover look.2 _ known⟩
    · rename_i no
      rw [ite_eq_right no] at h
      obtain ⟨l, hl, e⟩ := ih _ h
      exact ⟨l, List.mem_cons_of_mem _ hl, e⟩

end Dotfiles.Incident
