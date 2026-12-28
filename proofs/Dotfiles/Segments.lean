/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# The parts of a shell command

`commandSegments` of `eval.go` (`defaults/dot_local/share/dot-policy`): the
AI policy looks at each part of a command line on its own, so that a denied
command cannot follow an allowed one unseen.
-/

namespace Dotfiles.Segments

/-- The separators of one character. -/
def separator (c : Char) : Bool := c = ';' || c = '|' || c = '&' || c = '\n' || c = '`'

/-- `segmentSplit.Split`; `acc` is the part so far, backwards. -/
def split (acc : List Char) : List Char → List (List Char)
  | [] => [acc.reverse]
  | '&' :: '&' :: cs => acc.reverse :: split [] cs
  | '|' :: '|' :: cs => acc.reverse :: split [] cs
  | '$' :: '(' :: cs => acc.reverse :: split [] cs
  | c :: cs => if separator c then acc.reverse :: split [] cs else split (c :: acc) cs

def blank (c : Char) : Bool := c = ' ' || c = '\t' || c = '\r' || c = '\n' || c = '\x0b' || c = '\x0c'

def dropEnd (p : Char → Bool) (l : List Char) : List Char := (l.reverse.dropWhile p).reverse
def trim (l : List Char) : List Char := dropEnd blank (l.dropWhile blank)

def letter (c : Char) : Bool := c.isAlpha || c = '_'

/-- `assignRe` taken off once: `NAME=value` and the blanks after it. -/
def dropAssign (l : List Char) : Option (List Char) :=
  let name := l.takeWhile fun c => letter c || c.isDigit
  match name, l.drop name.length with
  | c :: _, '=' :: rest =>
    if !letter c then none
    else
      let after := rest.dropWhile (!blank ·)
      if after = [] then none else some (after.dropWhile blank)
  | _, _ => none

def dropAssigns : Nat → List Char → List Char
  | 0, l => l
  | n + 1, l => match dropAssign l with
    | some l => dropAssigns n l
    | none => l

def tidy (l : List Char) : List Char :=
  let l := trim (dropEnd (· = ')') (trim l))
  dropAssigns l.length l

def partsOf (cmd : List Char) : List (List Char) := (split [] cmd).map tidy |>.filter (· ≠ [])

def parts (cmd : String) : List String := (partsOf cmd.toList).map String.ofList

/-- No separator in it, `$(` included. -/
def whole (l : List Char) : Bool := l.all fun c => !separator c && c ≠ '$'

theorem split_whole (l : List Char) (h : whole l = true) : ∀ acc, split acc l = [acc.reverse ++ l] := by
  induction l with
  | nil => intro acc; simp [split]
  | cons c cs ih =>
    intro acc
    simp only [whole, List.all_cons, Bool.and_eq_true, Bool.not_eq_true', decide_eq_true_eq] at h
    have hs := h.1.1
    have hd : c ≠ '$' := by simpa using h.1.2
    have ha : c ≠ '&' := by rintro rfl; exact absurd hs (by decide)
    have hb : c ≠ '|' := by rintro rfl; exact absurd hs (by decide)
    rw [split.eq_def]
    split <;> simp_all [whole]

/-- What comes after a `;` or a new line is split on its own. -/
theorem split_after (sep : Char) (hs : sep = ';' ∨ sep = '\n') (y : List Char) : ∀ n (x acc : List Char),
    x.length ≤ n → ∃ before, split acc (x ++ sep :: y) = before ++ split [] y := by
  have here : ∀ acc, ∃ before, split acc (sep :: y) = before ++ split [] y := by
    intro acc
    rcases hs with rfl | rfl <;> exact ⟨[acc.reverse], by simp [split, separator]⟩
  intro n
  induction n with
  | zero =>
    intro x acc hx
    rw [List.length_eq_zero_iff.mp (Nat.le_zero.mp hx)]; exact here acc
  | succ n ih =>
    intro x acc hx
    match x with
    | [] => exact here acc
    | [c] =>
      have h1 : separator sep = true := by rcases hs with rfl | rfl <;> decide
      have h2 : sep ≠ '&' ∧ sep ≠ '|' ∧ sep ≠ '(' := by rcases hs with rfl | rfl <;> decide
      obtain ⟨b, hb⟩ := here []
      obtain ⟨b', hb'⟩ := here (c :: acc)
      show ∃ before, split acc (c :: sep :: y) = before ++ split [] y
      rw [split.eq_def]
      split <;> simp_all
      split
      · exact ⟨acc.reverse :: b, rfl⟩
      · exact ⟨b', rfl⟩
    | c :: d :: x =>
      simp only [List.length_cons] at hx
      obtain ⟨b, hb⟩ := ih x [] (by omega)
      obtain ⟨b1, hb1⟩ := ih (d :: x) [] (by simp only [List.length_cons]; omega)
      obtain ⟨b2, hb2⟩ := ih (d :: x) (c :: acc) (by simp only [List.length_cons]; omega)
      show ∃ before, split acc (c :: d :: (x ++ sep :: y)) = before ++ split [] y
      simp only [List.cons_append] at hb1 hb2
      rw [split.eq_def]
      split <;> simp_all
      · exact ⟨acc.reverse :: b, rfl⟩
      · exact ⟨acc.reverse :: b, rfl⟩
      · exact ⟨acc.reverse :: b, rfl⟩
      · split
        · exact ⟨acc.reverse :: b1, rfl⟩
        · exact ⟨b2, rfl⟩

/-- **No command hides behind another**: whatever stands before a `;` or a
new line, the command after it is one of the parts the policy looks at. -/
theorem what_follows_is_seen (sep : Char) (hs : sep = ';' ∨ sep = '\n') (x y : List Char) (hw : whole y = true)
    (ht : tidy y = y) (hn : y ≠ []) : y ∈ partsOf (x ++ sep :: y) := by
  obtain ⟨b, hb⟩ := split_after sep hs y _ x [] (Nat.le_refl _)
  rw [partsOf, hb, split_whole y hw]
  refine List.mem_filter.mpr ⟨?_, by simpa using hn⟩
  simp only [List.reverse_nil, List.nil_append, List.map_append, List.map_cons, List.map_nil, ht]
  simp

end Dotfiles.Segments
