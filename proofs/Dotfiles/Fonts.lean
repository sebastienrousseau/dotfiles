/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
`dot theme font install`: plugins/theme/libexec/fonts/install-nerd-fonts.sh. A name becomes
a folder's and a word of a command; a font arrives by download, check and
unpacking on Linux, and by Homebrew on a Mac.
-/

namespace Dotfiles.Fonts

def letter (c : Char) : Bool := ('a' ≤ c && c ≤ 'z') || ('A' ≤ c && c ≤ 'Z') || ('0' ≤ c && c ≤ '9')

/-- `fonts_valid` -/
def valid : List Char → Bool
  | [] => false
  | c :: l => letter c && l.all fun d => letter d || d = '-'

/-- What is in a font's folder. -/
inductive Folder | none | old | new
  deriving DecidableEq

/-- What the machine makes of a font: whether it arrives and is the one that
was asked for, and whether all of it can be unpacked. For Homebrew both are
its one answer. -/
structure Font where
  name : List Char
  before : Folder
  arrives : Bool
  unpacks : Bool
  deriving DecidableEq

def works (f : Font) : Bool := f.arrives && f.unpacks

def after (f : Font) : Folder := if works f then .new else f.before

/-- Each font asked for with what its folder then holds, and the status. -/
def install (l : List Font) : List (Font × Folder) × Nat :=
  if l.all fun f => valid f.name then (l.map fun f => (f, after f), if l.all works then 0 else 1)
  else (l.map fun f => (f, f.before), 64)

/-- What unzip is given: only what arrived and was checked. -/
def unpacked (l : List Font) : List Font := if l.all fun f => valid f.name then l.filter (·.arrives) else []

/-- Success is every font you named: a failure of one is not hidden by the
others, on a Mac neither. -/
theorem success_is_every_one (l : List Font) (h : (install l).2 = 0) : ∀ r ∈ (install l).1, r.2 = .new := by
  unfold install at h ⊢
  split at h
  · next v =>
    simp only [v, ite_true] at h ⊢
    split at h
    · next w =>
      intro r m
      obtain ⟨f, mf, rfl⟩ := List.mem_map.mp m
      simp [after, List.all_eq_true.mp w f mf]
    · simp at h
  · simp at h

/-- One that fails stops no other. -/
theorem one_failure_stops_no_other (l : List Font) (v : (l.all fun f => valid f.name) = true) (f : Font) (m : f ∈ l)
    (w : works f = true) : (f, Folder.new) ∈ (install l).1 := by
  simp only [install, v, ite_true]
  exact List.mem_map.mpr ⟨f, m, by simp [after, w]⟩

/-- One that fails leaves the font you had, not half of the new one. -/
theorem a_failure_leaves_the_old_font (l : List Font) (f : Font) (o : Folder) (m : (f, o) ∈ (install l).1)
    (w : works f = false) : o = f.before := by
  unfold install at m
  split at m <;> simp only [List.mem_map, Prod.mk.injEq] at m <;> obtain ⟨g, _, rfl, rfl⟩ := m
  · simp [after, w]
  · rfl

/-- A word that is no font name stops all before anything is done. -/
theorem a_bad_name_installs_nothing (l : List Font) (f : Font) (m : f ∈ l) (b : valid f.name = false) :
    (install l).2 = 64 ∧ unpacked l = [] ∧ ∀ r ∈ (install l).1, r.2 = r.1.before := by
  have h : (l.all fun f => valid f.name) = false := by
    rw [List.all_eq_false]
    exact ⟨f, m, by simp [b]⟩
  simp [install, unpacked, h]

/-- What did not pass its check is never unpacked. -/
theorem nothing_unchecked_is_unpacked (l : List Font) : ∀ f ∈ unpacked l, f.arrives = true := by
  unfold unpacked
  split <;> simp

/-- A font name stays in the folder of fonts, and is no option. -/
theorem a_name_is_a_name (n : List Char) (h : valid n = true) : '/' ∉ n ∧ '.' ∉ n ∧ n.head? ≠ some '-' := by
  cases n with
  | nil => simp
  | cons c l =>
    simp only [valid, Bool.and_eq_true, List.all_eq_true] at h
    obtain ⟨hc, hl⟩ := h
    refine ⟨?_, ?_, ?_⟩
    · intro m
      rcases List.mem_cons.mp m with e | m
      · subst e; revert hc; decide
      · have := hl _ m; revert this; decide
    · intro m
      rcases List.mem_cons.mp m with e | m
      · subst e; revert hc; decide
      · have := hl _ m; revert this; decide
    · intro e
      simp only [List.head?_cons, Option.some.injEq] at e
      subst e; revert hc; decide

end Dotfiles.Fonts
