/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
What `dot doctor fix` may say it has repaired. Consent has when it may start;
here is what follows. The code is plugins/doctor/libexec/heal.sh and the heal-*.sh
beside it: missing tools, drift of the dotfiles, broken links, missing files
and missing folders, one after the other.
-/

namespace Dotfiles.Heal

/-- What a repair finds. -/
inductive Found
  | fine
  | broken
  /-- it cannot be found out, as when `chezmoi status` fails -/
  | unknown
  /-- only you can mend it: a change in the source alone -/
  | yours
  /-- nothing is wrong, but the work was asked for all the same -/
  | wanted
  deriving DecidableEq

structure Repair where
  found : Found
  /-- whether what is wrong is right after the attempt, looked at again -/
  works : Bool := true
  /-- your yes to the one question that is put for a link -/
  agreed : Bool := true
  deriving DecidableEq

inductive Did
  | nothing
  /-- a preview: "Would: ..." -/
  | said
  | fixed
  /-- wanted, and done -/
  | done
  | failed
  | declined
  /-- told that it is yours to do -/
  | left
  deriving DecidableEq

def repair (dry : Bool) (r : Repair) : Did :=
  match r.found with
  | .fine => .nothing
  | .unknown => .failed
  | .yours => .left
  | .broken => if dry then .said else if !r.agreed then .declined else if r.works then .fixed else .failed
  | .wanted => if dry then .said else if r.works then .done else .failed

def isIssue (r : Repair) : Bool := r.found = .broken || r.found = .unknown || r.found = .yours

inductive Words
  | healthy
  | preview
  | done
  | noFix
  /-- the failure alone is told -/
  | silent
  deriving DecidableEq

structure Report where
  issues : Nat
  fixes : Nat
  failed : Nat
  words : Words
  deriving DecidableEq

/-- `_heal_outcome` and `_heal_summary` -/
def report (dry : Bool) (l : List Repair) : Report :=
  let issues := l.countP isIssue
  let fixes := l.countP fun r => repair dry r = .fixed
  let failed := l.countP fun r => repair dry r = .failed
  ⟨issues, fixes, failed,
    if issues = 0 then (if failed = 0 then .healthy else .silent)
    else if dry then .preview else if fixes = 0 then .noFix else .done⟩

def status (r : Report) : Nat := if r.failed = 0 then 0 else 1

/-- What is found the next time. -/
def after (dry : Bool) (r : Repair) : Repair :=
  if repair dry r = .fixed then { r with found := .fine } else r

/-- When it succeeds, each thing that was wrong is mended, was declined by
you, or is one of which you were told that it is yours. -/
theorem success_hides_nothing (l : List Repair) (h : status (report false l) = 0) (r : Repair) (m : r ∈ l)
    (i : isIssue r = true) : repair false r = .fixed ∨ repair false r = .declined ∨ repair false r = .left := by
  have none : l.countP (fun r => repair false r = .failed) = 0 := by
    unfold status report at h
    simp only at h
    split at h
    · assumption
    · simp at h
  have nf : repair false r ≠ .failed := by
    have := List.countP_eq_zero.mp none r m
    simpa using this
  rcases r with ⟨f, w, a⟩
  cases f <;> cases w <;> cases a <;> simp_all [repair, isIssue]

/-- "Healthy" is said when all is fine and nothing failed, and only then. -/
theorem healthy_is_true (dry : Bool) (l : List Repair) (h : (report dry l).words = .healthy) :
    ∀ r ∈ l, r.found = .fine ∨ (r.found = .wanted ∧ repair dry r ≠ .failed) := by
  unfold report at h
  simp only at h
  split at h
  · next i =>
    split at h
    · next f =>
      intro r m
      have hi := List.countP_eq_zero.mp i r m
      have hf := List.countP_eq_zero.mp f r m
      rcases r with ⟨g, w, a⟩
      cases g <;> simp_all [isIssue]
    · simp at h
  · split at h
    · simp at h
    · split at h <;> simp at h

/-- A fix is counted for a thing that was wrong and is right. -/
theorem a_fix_is_a_fix (dry : Bool) (r : Repair) (h : repair dry r = .fixed) :
    r.found = .broken ∧ r.works = true ∧ dry = false := by
  rcases r with ⟨f, w, a⟩
  cases f <;> cases w <;> cases a <;> cases dry <;> simp_all [repair]

/-- No more is said to be fixed than was found wrong. -/
theorem no_more_fixes_than_issues (dry : Bool) (l : List Repair) : (report dry l).fixes ≤ (report dry l).issues := by
  unfold report
  apply List.countP_mono_left
  intro r _ h
  have := (a_fix_is_a_fix dry r (by simpa using h)).1
  simp [isIssue, this]

/-- A preview changes nothing, and says what a run would try: no more, as
an apply for changes that it cannot touch, and no less. -/
theorem a_preview_is_what_a_run_tries (r : Repair) (yes : r.agreed = true) :
    after true r = r ∧
      (repair true r = .said ↔ repair false r ≠ .nothing ∧ repair false r ≠ .left ∧ r.found ≠ .unknown) := by
  rcases r with ⟨f, w, a⟩
  cases f <;> cases w <;> simp_all [repair, after]

/-- A second run finds what was mended in order: where all could be mended,
it says "healthy". -/
theorem the_next_run_is_healthy (l : List Repair) (h : ∀ r ∈ l, repair false r = .fixed ∨ r.found = .fine) :
    (report false (l.map (after false))).words = .healthy ∧ status (report false (l.map (after false))) = 0 := by
  have fine : ∀ r ∈ l.map (after false), r.found = .fine := by
    intro r m
    obtain ⟨s, ms, rfl⟩ := List.mem_map.mp m
    rcases h s ms with f | f
    · simp [after, f]
    · unfold after; split <;> simp [f]
  have i : (l.map (after false)).countP isIssue = 0 :=
    List.countP_eq_zero.mpr fun r m => by simp [isIssue, fine r m]
  have f : (l.map (after false)).countP (fun r => repair false r = .failed) = 0 :=
    List.countP_eq_zero.mpr fun r m => by simp [repair, fine r m]
  simp only [report, status, i, f, ite_true, and_self]

end Dotfiles.Heal
