/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What the checks add up to

`check` and `print_summary` of `plugins/doctor/libexec/health.sh`, the counters
and the exit status of `doctor.sh`, and `add_points`, `print_summary` and
`grade_of` of `security-score.sh`.
-/

namespace Dotfiles.Checks

inductive Result
  | pass
  | warn
  | fail
  deriving DecidableEq, Repr

def passed (rs : List Result) : Nat := rs.countP (· = .pass)
def warned (rs : List Result) : Nat := rs.countP (· = .warn)
def failed (rs : List Result) : Nat := rs.countP (· = .fail)

/-- The health score: `PASSED_CHECKS * 100 / TOTAL_CHECKS`. -/
def score (rs : List Result) : Nat := passed rs * 100 / rs.length

/-- The exit status of `dot doctor` and `dot doctor status`. -/
def exit (rs : List Result) : Nat := if failed rs = 0 then 0 else 1

/-- **Exit 1 exactly when a check failed**; a warning is no failure. -/
theorem exit_says_a_check_failed (rs : List Result) : exit rs = 1 ↔ .fail ∈ rs := by
  unfold exit failed
  by_cases h : Result.fail ∈ rs
  · have : rs.countP (· = .fail) ≠ 0 := by
      rw [Ne, List.countP_eq_zero]; intro g; simpa using g _ h
    simp [this, h]
  · have : rs.countP (· = .fail) = 0 := by
      rw [List.countP_eq_zero]; intro r hr e; simp at e; subst e; exact h hr
    simp [this, h]

/-- **Every check is counted, once.** -/
theorem all_are_counted (rs : List Result) :
    passed rs + warned rs + failed rs = rs.length := by
  induction rs with
  | nil => rfl
  | cons r rs ih =>
    unfold passed warned failed at *
    cases r <;> simp <;> omega

/-- **The score is between 0 and 100.** -/
theorem score_is_a_percentage (rs : List Result) : score rs ≤ 100 := by
  have h : passed rs ≤ rs.length := List.countP_le_length
  unfold score
  exact Nat.div_le_of_le_mul (by omega)

/-- **100 exactly when every check passed.** -/
theorem full_score_means_all_passed (rs : List Result) (h : rs ≠ []) :
    score rs = 100 ↔ ∀ r ∈ rs, r = .pass := by
  have len : 0 < rs.length := List.length_pos_iff.mpr h
  have le : passed rs ≤ rs.length := List.countP_le_length
  have key : score rs = 100 ↔ passed rs = rs.length := by
    unfold score
    constructor
    · intro e
      have := Nat.div_mul_le_self (passed rs * 100) rs.length
      rw [e] at this; omega
    · intro e; rw [e, Nat.mul_comm]; exact Nat.mul_div_cancel _ len
  rw [key]; unfold passed
  rw [List.countP_eq_length]; simp

/-- **Repairing a check never lowers the score.** -/
theorem a_repair_never_lowers_the_score (before after : List Result) (r : Result) :
    score (before ++ r :: after) ≤ score (before ++ .pass :: after) := by
  unfold score
  have l : (before ++ r :: after).length = (before ++ Result.pass :: after).length := by simp
  rw [l]
  apply Nat.div_le_div_right
  apply Nat.mul_le_mul_right
  unfold passed
  simp only [List.countP_append, List.countP_cons]
  cases r <;> simp

/-! ## The security score -/

/-- A check: the points it gave, of the most it can. -/
abbrev Points := Nat × Nat

def total (ps : List Points) : Nat := (ps.map (·.1)).sum
def most (ps : List Points) : Nat := (ps.map (·.2)).sum
def security (ps : List Points) : Nat := total ps * 100 / most ps

theorem total_le_most (ps : List Points) (h : ∀ p ∈ ps, p.1 ≤ p.2) : total ps ≤ most ps := by
  induction ps with
  | nil => exact Nat.le_refl _
  | cons p ps ih =>
    have := h p (List.mem_cons_self ..)
    have := ih fun q hq => h q (List.mem_cons_of_mem _ hq)
    simp only [total, most, List.map_cons, List.sum_cons] at *; omega

/-- **The security score is between 0 and 100**, when no check gives more
points than it has. -/
theorem security_is_a_percentage (ps : List Points) (h : ∀ p ∈ ps, p.1 ≤ p.2) :
    security ps ≤ 100 := by
  have := total_le_most ps h
  unfold security
  exact Nat.div_le_of_le_mul (by omega)

/-- **More points for a check never lower it.** -/
theorem more_points_never_lower_it (before after : List Points) (p q m : Nat) (h : p ≤ q) :
    security (before ++ (p, m) :: after) ≤ security (before ++ (q, m) :: after) := by
  unfold security
  have e : most (before ++ (p, m) :: after) = most (before ++ (q, m) :: after) := by simp [most]
  rw [e]
  apply Nat.div_le_div_right
  apply Nat.mul_le_mul_right
  simp only [total, List.map_append, List.map_cons, List.sum_append, List.sum_cons]; omega

def grades : List (Nat × String) :=
  [(95, "A+"), (90, "A"), (85, "A-"), (80, "B+"), (75, "B"), (70, "B-"),
   (65, "C+"), (60, "C"), (55, "C-"), (50, "D")]

/-- `grade_of`: how far down the list, and what it says there. -/
def place (score : Nat) : Nat := grades.findIdx (·.1 ≤ score)
def grade (score : Nat) : String := ((grades[place score]?).map (·.2)).getD "F"

/-- **A higher score never has a lower grade.** -/
theorem grade_is_monotone (a b : Nat) (h : a ≤ b) : place b ≤ place a := by
  have mono : ∀ l : List (Nat × String),
      l.findIdx (·.1 ≤ b) ≤ l.findIdx (·.1 ≤ a) := by
    intro l
    induction l with
    | nil => exact Nat.le_refl _
    | cons x xs ih =>
      simp only [List.findIdx_cons]
      by_cases hb : x.1 ≤ b
      · simp [hb]
      · have ha : ¬x.1 ≤ a := fun g => hb (Nat.le_trans g h)
        simp [hb, ha, ih]
  exact mono grades

end Dotfiles.Checks
