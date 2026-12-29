/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# dot's hooks in an agent's own settings

`hi_json_edit` and `hi_codex` of `plugins/cli/libexec/hook-install.sh`: what
`dot cli hook install` and `dot cli hook remove` make of the settings of
Claude, Gemini and Codex, which are the user's files.
-/

namespace Dotfiles.Hooks

/-- One command that an agent runs. -/
structure Hook where
  command : String
  name : Option String := none
  deriving DecidableEq, Repr

/-- Some commands, with what they are for. -/
structure Entry where
  matcher : Option String := none
  hooks : List Hook
  deriving DecidableEq, Repr

/-- The `hooks` of a settings file: entries by the name of an event. -/
abbrev Events := List (String × List Entry)

/-- A command that dot wrote for this agent, whichever dot it calls. -/
def ours (agent : String) (h : Hook) : Bool :=
  (" cli hook run --agent " ++ agent).toList.isSuffixOf h.command.toList ||
  (" cli hook check --agent " ++ agent).toList.isSuffixOf h.command.toList

/-- An entry without ours; none, when that leaves it empty. -/
def strip (agent : String) (e : Entry) : Option Entry :=
  if e.hooks.any (ours agent) then
    let left := e.hooks.filter fun h => !ours agent h
    if left.isEmpty then none else some { e with hooks := left }
  else some e

def drop (agent : String) (es : List Entry) : List Entry := es.filterMap (strip agent)

/-- All but what is ours (`$kept`). -/
def kept (agent : String) : Events → Events
  | [] => []
  | (n, es) :: rest =>
    if es.isEmpty || !(drop agent es).isEmpty then (n, drop agent es) :: kept agent rest
    else kept agent rest

/-- One more entry for an event. -/
def add (e : String) (x : Entry) : Events → Events
  | [] => [(e, [x])]
  | (n, es) :: rest => if n = e then (n, es ++ [x]) :: rest else (n, es) :: add e x rest

/-- `hi_json_edit … install`: the receiver on each of `events`, the policy
check on each of `checks`. -/
def install (agent : String) (run check : Entry) (events checks : List String) (evs : Events) : Events :=
  checks.foldl (fun a c => add c check a) (events.foldl (fun a e => add e run a) (kept agent evs))

/-- `hi_json_edit … remove` -/
def remove (agent : String) (evs : Events) : Events := kept agent evs

/-- The entries of one event. -/
def entriesOf (evs : Events) (n : String) : List Entry := (evs.lookup n).getD []

/-- The commands of one event, in the order the agent runs them. -/
def commands (evs : Events) (n : String) : List Hook := (entriesOf evs n).flatMap (·.hooks)

theorem strip_hooks (agent : String) (e : Entry) :
    ((strip agent e).toList.flatMap (·.hooks)) = e.hooks.filter fun h => !ours agent h := by
  unfold strip
  split
  · dsimp only
    split
    · next h => simpa using (List.isEmpty_iff.mp h).symm
    · simp
  · next h =>
    have : ∀ x ∈ e.hooks, (!ours agent x) = true := by
      intro x hx
      have := List.any_eq_false.mp (by simpa using h) x hx
      simpa using this
    simpa using (List.filter_eq_self.mpr this).symm

theorem drop_hooks (agent : String) (es : List Entry) :
    (drop agent es).flatMap (·.hooks) = (es.flatMap (·.hooks)).filter fun h => !ours agent h := by
  induction es with
  | nil => rfl
  | cons e rest ih =>
    have := strip_hooks agent e
    unfold drop at ih ⊢
    rw [List.filterMap_cons]
    cases hs : strip agent e <;> simp_all [List.filter_append]

theorem kept_names (agent n : String) (evs : Events) (h : n ∉ evs.map (·.1)) : (kept agent evs).lookup n = none := by
  induction evs with
  | nil => rfl
  | cons p rest ih =>
    obtain ⟨m, es⟩ := p
    simp only [List.map_cons, List.mem_cons, not_or] at h
    have hb : (n == m) = false := by simpa using h.1
    unfold kept
    split <;> simp [List.lookup, hb, ih h.2]

theorem kept_entries (agent n : String) (evs : Events) (hn : (evs.map (·.1)).Nodup) :
    entriesOf (kept agent evs) n = drop agent (entriesOf evs n) := by
  induction evs with
  | nil => rfl
  | cons p rest ih =>
    obtain ⟨m, es⟩ := p
    simp only [List.map_cons, List.nodup_cons] at hn
    have ih := ih hn.2
    unfold entriesOf at ih ⊢
    unfold kept
    by_cases hm : n = m
    · subst hm
      split
      · simp [List.lookup]
      · next h =>
        have he : drop agent es = [] := by
          simp only [Bool.or_eq_true, not_or, Bool.not_eq_true', Bool.not_eq_false] at h
          exact List.isEmpty_iff.mp (by simpa using h.2)
        simp [List.lookup, kept_names agent n rest hn.1, he]
    · have hb : (n == m) = false := by simpa using hm
      split <;> simpa [List.lookup, hb] using ih

theorem add_entries (e n : String) (x : Entry) (evs : Events) :
    entriesOf (add e x evs) n = entriesOf evs n ++ if n = e then [x] else [] := by
  induction evs with
  | nil =>
    by_cases h : n = e
    · simp [entriesOf, add, List.lookup, h]
    · have hb : (n == e) = false := by simpa using h
      simp [entriesOf, add, List.lookup, h, hb]
  | cons p rest ih =>
    obtain ⟨m, es⟩ := p
    unfold entriesOf at ih ⊢
    unfold add
    by_cases hm : n = m
    · subst hm
      by_cases he : n = e <;> simp [List.lookup, he]
    · have hb : (n == m) = false := by simpa using hm
      by_cases he : m = e
      · have hne : n ≠ e := fun h => hm (h.trans he.symm)
        simp [he, List.lookup, hne, show (n == e) = false by simpa using hne]
      · simpa [he, List.lookup, hb] using ih

theorem adds_commands (n : String) (x : Entry) (es : List String) (evs : Events) :
    commands (es.foldl (fun a e => add e x a) evs) n =
      commands evs n ++ (es.filter (· = n)).flatMap fun _ => x.hooks := by
  induction es generalizing evs with
  | nil => simp
  | cons e rest ih =>
    rw [List.foldl_cons, ih]
    unfold commands
    rw [add_entries]
    by_cases h : n = e
    · subst h; simp
    · have h' : ¬ e = n := fun q => h q.symm
      simp [h, h']

/-- **What an install leaves for each event**: your commands in your order,
then dot's receiver and check, once for each time they are asked for. An older
entry of dot's, one that calls a dot that moved, is gone. -/
theorem install_gives (agent : String) (run check : Entry) (events checks : List String) (evs : Events)
    (hn : (evs.map (·.1)).Nodup) (n : String) :
    commands (install agent run check events checks evs) n =
      ((commands evs n).filter fun h => !ours agent h) ++ ((events.filter (· = n)).flatMap fun _ => run.hooks) ++
        (checks.filter (· = n)).flatMap fun _ => check.hooks := by
  unfold install
  rw [adds_commands, adds_commands]
  unfold commands
  rw [kept_entries agent n evs hn, drop_hooks]

/-- **A removal takes out dot's commands and nothing else**: for each event,
yours stay, in their order. -/
theorem remove_takes_only_ours (agent : String) (evs : Events) (hn : (evs.map (·.1)).Nodup) (n : String) :
    commands (remove agent evs) n = (commands evs n).filter fun h => !ours agent h := by
  unfold remove commands
  rw [kept_entries agent n evs hn, drop_hooks]

/-- **A file without dot's hooks is not touched by a removal**: its empty
entries stay as well. -/
theorem nothing_to_remove (agent : String) (evs : Events)
    (h : ∀ p ∈ evs, ∀ e ∈ p.2, ∀ x ∈ e.hooks, ours agent x = false) : remove agent evs = evs := by
  unfold remove
  induction evs with
  | nil => rfl
  | cons p rest ih =>
    obtain ⟨n, es⟩ := p
    have hd : drop agent es = es := by
      unfold drop
      have : ∀ e ∈ es, strip agent e = some e := by
        intro e he
        unfold strip
        rw [ite_eq_right]
        simp only [Bool.not_eq_true, List.any_eq_false]
        intro x hx
        simp [h _ (List.mem_cons_self ..) e he x hx]
      clear h ih
      induction es with
      | nil => rfl
      | cons e es ihe =>
        rw [List.filterMap_cons, this e (List.mem_cons_self ..)]
        simp [ihe fun a ha => this a (List.mem_cons_of_mem _ ha)]
    unfold kept
    rw [hd, ih fun p hp => h p (List.mem_cons_of_mem _ hp), ite_eq_left]
    cases es <;> simp

/-! ## Codex: one line of a TOML file -/

/-- A line of `config.toml`, as far as this goes. -/
inductive Line
  /-- `[a.table]`: what follows is in it. -/
  | table (text : String)
  /-- `notify = …`, that dot wrote. -/
  | ours (text : String)
  /-- `notify = …`, that someone else wrote. -/
  | theirs (text : String)
  | other (text : String)
  deriving DecidableEq, Repr

/-- The `notify` before the first table. -/
def current : List Line → Option Line
  | [] => none
  | .table _ :: _ => none
  | .ours t :: _ => some (.ours t)
  | .theirs t :: _ => some (.theirs t)
  | .other _ :: rest => current rest

/-- `hi_codex`: the new lines; none when the file is left as it was. -/
def codex (mine : Line) (installing : Bool) (ls : List Line) : Option (List Line) :=
  match current ls with
  | some (.theirs _) => none
  | some l => some (if installing then mine :: ls.erase l else ls.erase l)
  | none => some (if installing then mine :: ls else ls)

theorem current_first (ls : List Line) (l : Line) (h : current ls = some l) :
    ∃ a b, ls = a ++ l :: b ∧ ls.erase l = a ++ b ∧ ∀ x ∈ a, ∃ t, x = .other t := by
  induction ls with
  | nil => cases h
  | cons x rest ih =>
    cases x with
    | table t => cases h
    | ours t => cases h; exact ⟨[], rest, rfl, by simp, by simp⟩
    | theirs t => cases h; exact ⟨[], rest, rfl, by simp, by simp⟩
    | other t =>
      obtain ⟨a, b, h1, h2, h3⟩ := ih h
      have hne : l ≠ .other t := by
        rintro rfl
        clear ih h1 h2 h3
        have : ∀ ls : List Line, current ls ≠ some (.other t) := by
          intro ls
          induction ls with
          | nil => simp [current]
          | cons y ys ihy => cases y <;> simp [current, ihy]
        exact this rest h
      refine ⟨.other t :: a, b, by simp [h1], ?_, ?_⟩
      · rw [List.erase_cons_tail (by simpa using fun q => hne q.symm), h2]; rfl
      · intro x hx
        rcases List.mem_cons.mp hx with rfl | hx
        · exact ⟨t, rfl⟩
        · exact h3 x hx

/-- **Of your Codex settings one line changes at most, and it is dot's**: the
result is the file without one line that dot wrote above the first table, or
the whole file, with dot's new line on top when it is an install. The same
line in a table of yours stays. -/
theorem codex_changes_only_ours (mine : Line) (installing : Bool) (ls out : List Line)
    (h : codex mine installing ls = some out) :
    ∃ rest, out = (if installing then [mine] else []) ++ rest ∧
      (rest = ls ∨ ∃ a t b, ls = a ++ .ours t :: b ∧ rest = a ++ b ∧ ∀ x ∈ a, ∃ s, x = .other s) := by
  unfold codex at h
  split at h
  · cases h
  · next l hl hc =>
    obtain ⟨a, b, h1, h2, h3⟩ := current_first ls l hc
    have ho : ∃ t, l = .ours t := by
      clear h h1 h2 h3
      induction ls with
      | nil => cases hc
      | cons x rest ih =>
        cases x with
        | table t => cases hc
        | ours t => cases hc; exact ⟨t, rfl⟩
        | theirs t => cases hc; exact absurd rfl (hl t)
        | other t => exact ih hc
    obtain ⟨t, rfl⟩ := ho
    refine ⟨a ++ b, ?_, .inr ⟨a, t, b, h1, rfl, h3⟩⟩
    cases h
    cases installing <;> simp [h2]
  · cases h
    exact ⟨ls, by cases installing <;> simp, .inl rfl⟩

/-- **A notify of your own is never replaced.** -/
theorem your_notify_stays (mine : Line) (installing : Bool) (ls : List Line) (t : String)
    (h : current ls = some (.theirs t)) : codex mine installing ls = none := by
  simp [codex, h]

end Dotfiles.Hooks
