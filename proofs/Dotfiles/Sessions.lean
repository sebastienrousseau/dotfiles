/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Which session a name selects, and what is kept of it

`lib/dot/agent-runtime.sh` and `plugins/session`: `dot session new`, `stop`
and `restore`, and the names of `dot ai start --bg` and `dot ai send`. What
the runtime (herdr-core or tmux) does with a name is a hypothesis; what dot
asks of it, and what it does with the answer, is here.
-/

namespace Dotfiles.Sessions

/-! ## Names -/

def nameChar (c : Char) : Bool :=
  ('A' ≤ c && c ≤ 'Z') || ('a' ≤ c && c ≤ 'z') || ('0' ≤ c && c ≤ '9') || c == '-' || c == '_'

/-- `dot_rt_name_ok` -/
def nameOk : List Char → Bool
  | [] => false
  | c :: rest => c != '-' && nameChar c && rest.all nameChar && decide (rest.length < 48)

/-- `_dot_rt_one`, asked before tmux is given a name to type into or stop. -/
def one (name : List Char) : Bool := !name.isEmpty && !name.contains ':'

/-- The session tmux takes a target for: the words up to the first colon,
without the `=` that asks for the exact name; the one you are in when none is
left. Behind the colon is the window. -/
inductive Target
  | current
  | session (name : List Char)
deriving DecidableEq, Repr

def tmux (target : List Char) : Target × List Char :=
  let name := target.takeWhile (· != ':')
  let name := match name with | '=' :: n => n | n => n
  (if name.isEmpty then .current else .session name, (target.dropWhile (· != ':')).drop 1)

theorem split_at (n : List Char) (h : ':' ∉ n) :
    (n ++ [':']).takeWhile (· != ':') = n ∧ (n ++ [':']).dropWhile (· != ':') = [':'] := by
  induction n with
  | nil => simp
  | cons c n ih =>
    have hc : c ≠ ':' := fun e => h (e ▸ List.mem_cons_self)
    have := ih fun m => h (List.mem_cons_of_mem _ m)
    simp [hc, this.1, this.2]

/-- **What is typed into or stopped is the session of that name,** the whole
of it and no other: never the one you are in, which is what tmux takes an
empty name for. -/
theorem one_name_is_one_session (name : List Char) (h : one name = true) :
    tmux ('=' :: name ++ [':']) = (.session name, []) := by
  simp only [one, Bool.and_eq_true, Bool.not_eq_true', List.isEmpty_eq_false_iff,
    List.contains_eq_mem, decide_eq_false_iff_not] at h
  have s := split_at ('=' :: name) (by simp [h.2])
  simp only [List.cons_append] at s ⊢
  simp only [tmux, s.1, s.2]
  simp [h.1]

/-- Without that question an empty name is the session you are in. -/
theorem an_empty_name_is_where_you_are : (tmux ['=', ':']).1 = .current := by decide

/-- **A name that can be given can be used:** it is one session, and no
option of the program that is given it. -/
theorem a_good_name_is_one (name : List Char) (h : nameOk name = true) :
    one name = true ∧ name.head? ≠ some '-' := by
  cases name with
  | nil => simp [nameOk] at h
  | cons c rest =>
    simp only [nameOk, Bool.and_eq_true, bne_iff_ne, ne_eq, List.all_eq_true] at h
    obtain ⟨⟨⟨dash, first⟩, others⟩, _⟩ := h
    have colon : nameChar ':' = false := by decide
    refine ⟨?_, by simpa using dash⟩
    simp only [one, List.isEmpty_cons, Bool.not_false, Bool.true_and, Bool.not_eq_true',
      List.contains_eq_mem, decide_eq_false_iff_not, List.mem_cons, not_or]
    constructor
    · intro e
      rw [← e, colon] at first
      cases first
    · intro m
      have := others _ m
      rw [colon] at this
      cases this

abbrev Name := String

/-! ## The next free name -/

/-- `dot_rt_free_name`: the first number from `n` whose name is not in use. -/
def free (name : Nat → Name) (live : List Name) : Nat → Nat → Nat
  | n, 0 => n
  | n, fuel + 1 => if live.contains (name n) then free name live (n + 1) fuel else n

theorem free_from (name : Nat → Name) (live : List Name) (n fuel : Nat) : n ≤ free name live n fuel := by
  induction fuel generalizing n with
  | zero => exact Nat.le_refl _
  | succ fuel ih =>
    rw [free]
    split
    · exact Nat.le_trans (Nat.le_succ n) (ih (n + 1))
    · exact Nat.le_refl _

theorem free_skips (name : Nat → Name) (gone : Name) (live : List Name) (n fuel : Nat)
    (h : ∀ m, n ≤ m → name m ≠ gone) :
    free name live n fuel = free name (live.filter (· != gone)) n fuel := by
  induction fuel generalizing n with
  | zero => rfl
  | succ fuel ih =>
    have here := h n (Nat.le_refl n)
    have : (live.filter (· != gone)).contains (name n) = live.contains (name n) := by
      simp [List.contains_eq_mem, List.mem_filter, here]
    rw [free, free, this, ih (n + 1) fun m hm => h m (by omega)]

/-- **An agent never gets a name in use,** and the search ends: with `k`
sessions live it looks at `k + 1` names at most. -/
theorem free_name_is_free (name : Nat → Name) (distinct : ∀ a b, name a = name b → a = b)
    (live : List Name) (n fuel : Nat) (enough : live.length ≤ fuel) :
    name (free name live n fuel) ∉ live ∧ free name live n fuel ≤ n + live.length := by
  induction fuel generalizing n live with
  | zero =>
    have : live = [] := List.length_eq_zero_iff.mp (by omega)
    subst this
    simp [free]
  | succ fuel ih =>
    rw [free]
    split
    · rename_i used
      have mem : name n ∈ live := by simpa using used
      have shorter : (live.filter (· != name n)).length < live.length :=
        List.length_filter_lt_length_iff_exists.mpr ⟨_, mem, by simp⟩
      have far : ∀ m, n + 1 ≤ m → name m ≠ name n := fun m hm e => by
        have := distinct _ _ e
        omega
      rw [free_skips name (name n) live (n + 1) fuel far]
      have found := ih (live.filter (· != name n)) (n + 1) (by omega)
      have other := far _ (free_from name (live.filter (· != name n)) (n + 1) fuel)
      exact ⟨fun m => found.1 (List.mem_filter.mpr ⟨m, by simpa using other⟩), by omega⟩
    · rename_i unused
      exact ⟨by simpa using unused, by omega⟩

/-! ## A new one -/

/-- `session_new`: the folder of `--cwd` and the command; none is a usage
error. -/
def newArgs : List String → Option (Option String × List String)
  | "--cwd" :: rest =>
    match rest with
    | [] => none
    | dir :: "--" :: command => some (some dir, command)
    | dir :: command => some (some dir, command)
  | "--" :: command => some (none, command)
  | command => some (none, command)

/-- **Behind `--` the command is word for word what was given,** also when it
begins with an option of dot's. -/
theorem a_command_is_kept (dir : String) (command : List String) :
    newArgs ("--" :: command) = some (none, command) ∧
      newArgs ("--cwd" :: dir :: "--" :: command) = some (some dir, command) := by
  constructor <;> simp [newArgs]

/-- What a file holds: each word ended by a NUL. -/
def encode (words : List (List Char)) : List Char := words.flatMap (· ++ ['\x00'])

/-- `_saved_read`: the words that are ended. -/
def decode : List Char → List Char → List (List Char)
  | _, [] => []
  | word, c :: rest => if c = '\x00' then word.reverse :: decode [] rest else decode (c :: word) rest

theorem decode_word (w acc rest : List Char) (h : '\x00' ∉ w) :
    decode acc (w ++ '\x00' :: rest) = (acc.reverse ++ w) :: decode [] rest := by
  induction w generalizing acc with
  | nil => simp [decode]
  | cons c w ih =>
    have hc : c ≠ '\x00' := fun e => h (e ▸ List.mem_cons_self)
    simp [decode, hc, ih (c :: acc) fun m => h (List.mem_cons_of_mem _ m)]

/-- **What is started again is what was started:** each word, with the
blanks and new lines in it, and the empty ones. (No word of a command can
hold a NUL.) -/
theorem a_saved_command_comes_back (words : List (List Char)) (h : ∀ w ∈ words, '\x00' ∉ w) :
    decode [] (encode words) = words := by
  induction words with
  | nil => rfl
  | cons w words ih =>
    have := decode_word w [] (encode words) (h w List.mem_cons_self)
    simp only [encode, List.flatMap_cons, List.append_assoc, List.singleton_append] at this ⊢
    rw [this]
    simpa [encode] using ih fun w m => h w (List.mem_cons_of_mem _ m)

/-! ## Stopping one -/

inductive Said | stopped | hadEnded | unknown | failed
deriving DecidableEq, Repr

/-- `session_stop`: `ended` is whether the runtime ended it, `live` the names
it says are live, none when it does not say. -/
def stop (name : Name) (ended : Bool) (live : Option (List Name)) (saved : List Name) : Said × List Name :=
  let forgotten := saved.filter (· != name)
  if ended then (.stopped, forgotten)
  else match live with
    | none => (.unknown, saved)
    | some l => if !l.contains name && saved.contains name then (.hadEnded, forgotten) else (.failed, saved)

/-- **Only the session you name is forgotten, and only when it ended:** the
runtime ended it now, or said that it is not live. No answer forgets none. -/
theorem forgotten_only_when_ended (name other : Name) (ended : Bool) (live : Option (List Name)) (saved : List Name)
    (was : other ∈ saved) (gone : other ∉ (stop name ended live saved).2) :
    other = name ∧ (ended = true ∨ ∃ l, live = some l ∧ name ∉ l) := by
  have same : other ∉ saved.filter (· != name) → other = name := fun h => by
    simpa [was] using h
  unfold stop at gone
  cases ended with
  | true => exact ⟨same gone, .inl rfl⟩
  | false =>
    cases live with
    | none => exact absurd was gone
    | some l =>
      simp only [Bool.false_eq_true, ite_false] at gone
      split at gone
      · rename_i c
        simp only [Bool.and_eq_true, Bool.not_eq_true', List.contains_eq_mem, decide_eq_false_iff_not] at c
        exact ⟨same gone, .inr ⟨l, rfl, c.1⟩⟩
      · exact absurd was gone

/-- **It says that it ended only when it did.** -/
theorem no_false_end (name : Name) (live : Option (List Name)) (saved : List Name)
    (h : (stop name false live saved).1 = .stopped ∨ (stop name false live saved).1 = .hadEnded) :
    ∃ l, live = some l ∧ name ∉ l := by
  cases live with
  | none => simp [stop] at h
  | some l =>
    refine ⟨l, rfl, ?_⟩
    simp only [stop, Bool.false_eq_true, ite_false] at h
    split at h
    · rename_i c
      simp only [Bool.and_eq_true, Bool.not_eq_true', List.contains_eq_mem, decide_eq_false_iff_not] at c
      exact c.1
    · simp at h

/-! ## Starting them again -/

/-- `_saved_lost`: what is saved and not live. -/
def lost (live saved : List Name) : List Name := saved.filter fun n => !live.contains n

/-- `saved_restore`: which are to start; none when the one that was named is
not among them. -/
def plan (only : Option Name) (live saved : List Name) : Option (List Name) :=
  match only with
  | none => some (lost live saved)
  | some n => if (lost live saved).contains n then some [n] else none

/-- Which are started: `agreed` is the answer to the question, asked without
`--yes`. -/
def starts (dry yes agreed : Bool) (plan : List Name) : List Name :=
  if !dry && (yes || agreed) then plan else []

/-- **A live session is never started a second time,** nor one that was not
saved, nor another than the one you named. -/
theorem only_lost_ones_start (only : Option Name) (live saved names : List Name) (dry yes agreed : Bool)
    (h : plan only live saved = some names) :
    ∀ n ∈ starts dry yes agreed names, n ∈ saved ∧ n ∉ live ∧ (only = none ∨ only = some n) := by
  intro n hn
  have hn : n ∈ names := by
    unfold starts at hn
    split at hn
    · exact hn
    · cases hn
  have isLost : ∀ m, m ∈ lost live saved → m ∈ saved ∧ m ∉ live := fun m hm => by
    simpa [lost, List.mem_filter] using hm
  cases only with
  | none =>
    cases h
    exact ⟨(isLost n hn).1, (isLost n hn).2, .inl rfl⟩
  | some m =>
    simp only [plan] at h
    split at h
    · rename_i c
      cases h
      cases List.mem_singleton.mp hn
      have := isLost n (by simpa using c)
      exact ⟨this.1, this.2, .inr rfl⟩
    · cases h

/-- **Nothing starts unasked,** and nothing in a dry run. -/
theorem nothing_starts_unasked (names : List Name) (dry : Bool) :
    starts dry false false names = [] ∧ ∀ yes agreed, starts true yes agreed names = [] := by
  simp [starts]

/-- **None is left behind:** without a name, every session that is saved and
not live is started; and once they are live, a second restore starts none. -/
theorem all_come_back_once (live saved : List Name) (agreed : Bool) :
    ∃ names, plan none live saved = some names ∧
      (∀ n ∈ saved, n ∉ live → n ∈ starts false true agreed names) ∧
      plan none (live ++ names) saved = some [] := by
  refine ⟨lost live saved, rfl, ?_, ?_⟩
  · intro n s l
    simp [starts, lost, List.mem_filter, s, l]
  · simp only [plan, Option.some.injEq]
    apply List.filter_eq_nil_iff.mpr
    intro n s
    by_cases l : n ∈ live <;> simp [lost, List.mem_filter, s, l]

end Dotfiles.Sessions
