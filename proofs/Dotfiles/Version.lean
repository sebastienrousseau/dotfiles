/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Which of two versions is the newer

`version_ge` of `plugins/shell/libexec/alias-governance.sh`, which decides
that a deprecated alias has to go: three numbers, compared from the left.
-/

namespace Dotfiles.Version

structure Version where
  major : Nat
  minor : Nat
  patch : Nat
  deriving DecidableEq, Repr

/-- `version_ge a b`: `a` is `b` or newer. -/
def ge (a b : Version) : Bool :=
  if a.major > b.major then true else if a.major < b.major then false
  else if a.minor > b.minor then true else if a.minor < b.minor then false
  else if a.patch > b.patch then true else if a.patch < b.patch then false
  else true

theorem ge_iff (a b : Version) : ge a b = true ↔
    a.major > b.major ∨ a.major = b.major ∧
      (a.minor > b.minor ∨ a.minor = b.minor ∧ a.patch ≥ b.patch) := by
  unfold ge
  repeat' split
  all_goals simp
  all_goals omega

/-- **Versions are in one order**: any two compare, two that are each as new
as the other are the same, and newer than newer is newer. -/
theorem versions_are_ordered :
    (∀ a b, ge a b = true ∨ ge b a = true) ∧
    (∀ a b, ge a b = true → ge b a = true → a = b) ∧
    (∀ a b c, ge a b = true → ge b c = true → ge a c = true) := by
  refine ⟨fun a b => ?_, fun a b h g => ?_, fun a b c h g => ?_⟩
  · simp only [ge_iff]; omega
  · rw [ge_iff] at h g
    obtain ⟨_, _, _⟩ := a; obtain ⟨_, _, _⟩ := b
    simp only [Version.mk.injEq] at *; omega
  · rw [ge_iff] at *; omega

end Dotfiles.Version
