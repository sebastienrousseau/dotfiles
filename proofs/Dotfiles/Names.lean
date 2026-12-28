/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Names that become paths and arguments

A name a person, a file or another machine gives is checked against a
pattern before it is part of a path or a command. Each pattern is here, with
what follows from it.

`[a-z]` in bash takes the letters of the language that sort between `a` and
`z`, such as `é`, unless the locale is C. `Letters` is that set, whatever it
is, as long as it adds no ASCII character.
-/

namespace Dotfiles.Names

structure Letters where
  has : Char → Bool
  notAscii : ∀ c, has c = true → 128 ≤ c.toNat

def lower (l : Letters) (c : Char) : Bool := c.isLower || l.has c
def alnum (l : Letters) (c : Char) : Bool := c.isAlphanum || l.has c

/-- The patterns. -/
inductive Kind
  /-- a domain of the log and of the locks, `^[a-z][a-z0-9-]*$` -/
  | domain
  /-- a host of the fleet -/
  | host
  /-- where ssh connects to -/
  | target
  /-- a secret's key, which is a file or an entry of a store -/
  | secret
  /-- a secret's key, as a variable -/
  | variable
  /-- a theme -/
  | theme
  /-- a module of the registry -/
  | module
  /-- the id of a theme operation, which is a directory -/
  | operation
  /-- `validate_name` of the SDK -/
  | sdk
  deriving DecidableEq, Repr

def all : List Kind :=
  [.domain, .host, .target, .secret, .variable, .theme, .module, .operation, .sdk]

/-- The characters a name of this kind may start with, and go on with. -/
def first (l : Letters) : Kind → Char → Bool
  | .domain, c => lower l c
  | .host, c => alnum l c || c = '_' || c = '-'
  | .target, c => alnum l c || "._@:+/".toList.contains c
  | .secret, c => alnum l c || c = '_'
  | .variable, c => (c.isAlpha || l.has c) || c = '_'
  | .theme, c => alnum l c || c = '_' || c = '-'
  | .module, c => lower l c || c.isDigit
  | .operation, c => alnum l c || c = '_' || c = '-'
  | .sdk, c => alnum l c || c = '_' || c = '-'

def rest (l : Letters) : Kind → Char → Bool
  | .domain, c => lower l c || c.isDigit || c = '-'
  | .host, c => alnum l c || "._-".toList.contains c
  | .target, c => alnum l c || "._@:+/-".toList.contains c
  | .secret, c => alnum l c || "_.-".toList.contains c
  | .variable, c => alnum l c || c = '_'
  | .theme, c => alnum l c || c = '_' || c = '-'
  | .module, c => lower l c || c.isDigit || c = '-'
  | .operation, c => alnum l c || "._-".toList.contains c
  | .sdk, c => alnum l c || "._-".toList.contains c

/-- The longest a name may be. -/
def longest : Kind → Option Nat
  | .module => some 32
  | .operation => some 128
  | _ => none

def accepts (l : Letters) (k : Kind) : List Char → Bool
  | [] => false
  | c :: cs => first l k c && cs.all (rest l k) &&
      (longest k).all (cs.length + 1 ≤ ·)

/-- Where a path leads: `.` and nothing stay, `..` goes up. -/
def follow (dir : List (List Char)) : List (List Char) → List (List Char)
  | [] => dir
  | step :: steps =>
    if step = [] ∨ step = ['.'] then follow dir steps
    else if step = ['.', '.'] then follow dir.dropLast steps
    else follow (dir ++ [step]) steps

/-- The steps of a path. -/
def split : List Char → List (List Char)
  | [] => [[]]
  | c :: cs => if c = '/' then [] :: split cs else
    match split cs with
    | [] => [[c]]
    | s :: ss => (c :: s) :: ss

theorem split_plain (cs : List Char) (h : '/' ∉ cs) : split cs = [cs] := by
  induction cs with
  | nil => rfl
  | cons c cs ih =>
    have hc : c ≠ '/' := fun e => h (e ▸ List.mem_cons_self ..)
    rw [split, ih fun g => h (List.mem_cons_of_mem _ g)]; simp [hc]

theorem letters_no {l : Letters} {c : Char} (h : c.toNat < 128) : l.has c = false := by
  cases e : l.has c
  · rfl
  · have := l.notAscii c e; omega

/-- The kinds that become a file or a directory. -/
def isPath (k : Kind) : Bool := k ≠ .target

/-- **An accepted name is one step down, never up or away**: put after a
directory, it leads to an entry of that directory, in any language. -/
theorem name_stays_in_its_directory (l : Letters) (k : Kind) (path : isPath k = true)
    (n : List Char) (h : accepts l k n = true) (dir : List (List Char)) :
    follow dir (split n) = dir ++ [n] := by
  cases n with
  | nil => simp [accepts] at h
  | cons c cs =>
    simp only [accepts, Bool.and_eq_true, List.all_eq_true] at h
    obtain ⟨⟨hc, hs⟩, _⟩ := h
    have slash : l.has '/' = false := letters_no (by decide)
    have dot : l.has '.' = false := letters_no (by decide)
    have c1 : c ≠ '/' := by
      rintro rfl; cases k <;> simp_all [first, lower, alnum, isPath] <;> revert hc <;> decide
    have c2 : c ≠ '.' := by
      rintro rfl; cases k <;> simp_all [first, lower, alnum, isPath] <;> revert hc <;> decide
    have cs1 : '/' ∉ cs := by
      intro g; have := hs _ g
      cases k <;> simp_all [rest, lower, alnum, isPath] <;> revert this <;> decide
    rw [split_plain _ (by simp only [List.mem_cons, not_or]; exact ⟨fun e => c1 e.symm, cs1⟩)]
    simp [follow, c2]

/-- **ssh never reads a target as an option.** -/
theorem target_is_no_option (l : Letters) (cs : List Char) :
    accepts l .target ('-' :: cs) = false := by
  have : l.has '-' = false := letters_no (by decide)
  have : first l .target '-' = false := by
    simp only [first, alnum, this]; decide
  simp [accepts, this]

/-- What a shell reads as more than text. -/
def special : List Char := " \t\n'\"\\$`;&|<>()[]{}*?!#~%^=,".toList

/-- **No accepted name holds a character that is special to a shell**, of
any kind and in any language. -/
theorem name_is_plain_text (l : Letters) (k : Kind) (n : List Char)
    (h : accepts l k n = true) (c : Char) (hc : c ∈ n) : c ∉ special := by
  intro s
  have ascii : ∀ d ∈ special, d.toNat < 128 := by decide
  have no : l.has c = false := letters_no (ascii c s)
  have bad : ∀ d ∈ special, d.isAlphanum = false ∧ d.isLower = false ∧ d.isAlpha = false ∧
      d.isDigit = false ∧ d ∉ "._@:+/-".toList := by decide
  obtain ⟨b1, b2, b3, b4, b5⟩ := bad c s
  have away : ∀ d, d ∈ "._@:+/-".toList → c ≠ d := fun d hd e => b5 (e ▸ hd)
  have m : first l k c = true ∨ rest l k c = true := by
    cases n with
    | nil => cases hc
    | cons x xs =>
      simp only [accepts, Bool.and_eq_true, List.all_eq_true] at h
      rcases List.mem_cons.mp hc with rfl | g
      · exact Or.inl h.1.1
      · exact Or.inr (h.1.2 c g)
  have a1 := away '.' (by decide); have a2 := away '_' (by decide)
  have a3 := away '@' (by decide); have a4 := away ':' (by decide)
  have a5 := away '+' (by decide); have a6 := away '/' (by decide)
  have a7 := away '-' (by decide)
  cases k <;> simp_all [first, rest, lower, alnum]

/-! ## The script of a plugin's hook -/

/-- `^libexec/[a-z0-9][a-z0-9/_-]*\.sh$`, after `libexec/`. -/
def hookScript (l : Letters) (n : List Char) : Bool :=
  let body := n.take (n.length - 3)
  n.drop (n.length - 3) = ".sh".toList && match body with
    | [] => false
    | c :: cs => (lower l c || c.isDigit) &&
        cs.all fun c => lower l c || c.isDigit || "/_-".toList.contains c

/-- Without a dot before `.sh` there is no `..` to go up by. -/
theorem follow_down (dir : List (List Char)) (steps : List (List Char))
    (h : ['.', '.'] ∉ steps) : ∃ more, follow dir steps = dir ++ more := by
  induction steps generalizing dir with
  | nil => exact ⟨[], by simp [follow]⟩
  | cons s ss ih =>
    have hs : s ≠ ['.', '.'] := fun e => h (e ▸ List.mem_cons_self ..)
    have hss : ['.', '.'] ∉ ss := fun g => h (List.mem_cons_of_mem _ g)
    simp only [follow, hs, ite_false]
    split
    · exact ih dir hss
    · obtain ⟨more, e⟩ := ih (dir ++ [s]) hss
      exact ⟨s :: more, by rw [e]; simp⟩

theorem split_dots (a : List Char) (h : '.' ∉ a) (b : List Char) (hb : b.count '.' ≤ 1) :
    ['.', '.'] ∉ split (a ++ b) := by
  have count : ∀ cs : List Char, ∀ s ∈ split cs, s.count '.' ≤ cs.count '.' := by
    intro cs
    induction cs with
    | nil => intro s hs; simp [split] at hs; subst hs; simp
    | cons c cs ih =>
      intro s hs
      rw [split] at hs
      split at hs
      · rcases List.mem_cons.mp hs with rfl | g
        · simp
        · have := ih s g; rw [List.count_cons]; omega
      · split at hs
        · rename_i e; simp at hs; subst hs; simp [List.count_cons]
        · rename_i t ts e
          rcases List.mem_cons.mp hs with rfl | g
          · have := ih t (by rw [e]; exact List.mem_cons_self ..)
            simp only [List.count_cons]; omega
          · have := ih s (by rw [e]; exact List.mem_cons_of_mem _ g)
            rw [List.count_cons]; omega
  intro g
  have := count _ _ g
  rw [List.count_append, List.count_eq_zero_of_not_mem h] at this
  simp at this; omega

/-- **A hook's script is always inside its plugin's `libexec`.** -/
theorem hook_stays_in_its_plugin (l : Letters) (n : List Char) (h : hookScript l n = true)
    (dir : List (List Char)) : ∃ more, follow dir (split n) = dir ++ more := by
  simp only [hookScript, Bool.and_eq_true, decide_eq_true_eq] at h
  obtain ⟨tail, body⟩ := h
  have e : n = n.take (n.length - 3) ++ ".sh".toList := by
    rw [← tail]; exact (List.take_append_drop _ _).symm
  apply follow_down
  rw [e]
  apply split_dots _ _ _ (by decide)
  intro g
  have dot : l.has '.' = false := letters_no (by decide)
  cases b : n.take (n.length - 3) with
  | nil => rw [b] at g; cases g
  | cons c cs =>
    rw [b] at g body
    simp only [Bool.and_eq_true, List.all_eq_true] at body
    rcases List.mem_cons.mp g with rfl | g
    · have := body.1; simp only [lower, dot] at this; revert this; decide
    · have := body.2 _ g; simp only [lower, dot] at this; revert this; decide

end Dotfiles.Names
