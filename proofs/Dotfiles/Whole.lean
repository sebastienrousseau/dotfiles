/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
Files that dot writes whole or not at all: a backup, a snapshot and an
encrypted file. A cut-off backup that looks like a good one is found out on
the day it is needed.

The code is `dot_write_whole` in lib/dot/whole-file.sh, and
plugins/doctor/libexec/backup.sh for what a backup leaves out.
-/

namespace Dotfiles.Whole

/-- How the command that makes the content ends. -/
inductive Run
  /-- the machine stops it, and no clean-up runs -/
  | killed
  /-- it fails, whatever it had printed by then -/
  | failed
  /-- it succeeds and prints nothing -/
  | empty
  | wrote (content : Nat)
  deriving DecidableEq

inductive Says | written | notWritten | there
  deriving DecidableEq

/-- What is left: the file under its own name, whether a part is left beside
it under another, whether the command ran, and what is said. -/
structure Left where
  file : Option Nat
  part : Bool
  ran : Bool
  says : Says
  deriving DecidableEq

/-- `dot_write_whole`: `before` is the file as it was, `late` one that
somebody else gives that name while the command runs. -/
def write (replace : Bool) (before late : Option Nat) (run : Run) : Left :=
  if before.isSome && !replace then ⟨before, false, false, .there⟩ else
  let now := late.or before
  match run with
  | .killed => ⟨now, true, true, .notWritten⟩
  | .failed | .empty => ⟨now, false, true, .notWritten⟩
  | .wrote c => if now.isSome && !replace then ⟨now, false, true, .there⟩ else ⟨some c, false, true, .written⟩

/-- Under its own name there is only ever a finished file: the one that was
there, the other writer's, or all of what the command printed. -/
theorem never_half_a_file (replace : Bool) (before late : Option Nat) (run : Run) (c : Nat)
    (h : (write replace before late run).file = some c) : before = some c ∨ late = some c ∨ run = .wrote c := by
  unfold write at h
  cases before <;> cases late <;> cases replace <;> cases run <;> simp_all [Option.or]

/-- A file that is there stays, also one that came while the command ran,
unless its owner said to replace it. -/
theorem yours_is_not_written_over (late : Option Nat) (run : Run) (c : Nat) :
    (write false (some c) late run).file = some c ∧ (write false none (some c) run).file = some c := by
  unfold write
  cases run <;> simp [Option.or]

/-- Even with leave to replace it, the old file goes only when the new one
is whole. -/
theorem the_old_one_waits_for_the_new (before : Option Nat) (run : Run) (h : ∀ c, run ≠ .wrote c) (replace : Bool) :
    (write replace before none run).file = before := by
  unfold write
  cases before <;> cases replace <;> cases run <;> simp_all [Option.or]

/-- It says "written" when the file is what the command printed, and else not. -/
theorem written_is_true (replace : Bool) (before late : Option Nat) (run : Run)
    (h : (write replace before late run).says = .written) :
    ∃ c, run = .wrote c ∧ (write replace before late run).file = some c := by
  unfold write at h ⊢
  cases before <;> cases late <;> cases replace <;> cases run <;> simp_all [Option.or]

/-- A run that was cut short is no dead end: the next one writes the file. -/
theorem a_killed_run_is_run_again (c : Nat) :
    let first := write false none none .killed
    (write false first.file none (.wrote c)) = ⟨some c, false, true, .written⟩ := by
  simp [write, Option.or]

/-- A second run changes nothing, and does not make the content again. -/
theorem again_does_nothing (late : Option Nat) (run : Run) (c d : Nat) :
    let first := write false none none (.wrote c)
    (write false first.file late (.wrote d)).file = some c ∧ (write false first.file late run).ran = false := by
  simp [write, Option.or]

/-- The status of `dot doctor backup` and of `dot doctor snapshot new
--baseline`: the baseline that is there is the one that was asked for, and a
backup that is there is an older one. -/
def fails (backup : Bool) (s : Says) : Bool := s = .notWritten || (backup && s = .there)

/-- A command that ends well leaves a finished file. -/
theorem success_has_a_file (backup : Bool) (before : Option Nat) (run : Run)
    (h : fails backup (write false before none run).says = false) :
    (write false before none run).file.isSome = true := by
  unfold write at h ⊢
  cases before <;> cases run <;> simp_all [Option.or, fails]

/-! ### What a backup holds -/

abbrev Path := List String

/-- `p` is `folder` or lies below it. -/
def under (folder p : Path) : Bool := folder.isPrefixOf p

def inside (folder p : Path) : Bool := under folder p && folder != p

/-- `_backup_left_out`: of a backup of `src` kept in `dir`. -/
def leftOut (home src dir : Path) : List Path :=
  [home ++ [".cache"], home ++ [".local", "share", "Trash"]] ++ if inside src dir then [dir] else []

/-- A backup is refused when it would be kept in the very folder it saves. -/
def allowed (src dir : Path) : Bool := src != dir

def holds (home src dir p : Path) : Bool :=
  allowed src dir && under src p && !(leftOut home src dir).any (under · p)

theorem under_trans {a b c : Path} (h : under a b = true) (g : under b c = true) : under a c = true := by
  simp only [under, List.isPrefixOf_iff_prefix] at *
  exact h.trans g

/-- No backup holds the backups before it, nor itself, wherever they are
kept: or each would be as large as all the others together. -/
theorem no_backup_in_a_backup (home src dir p : Path) (h : under dir p = true) (d : under src dir = true) :
    holds home src dir p = false := by
  unfold holds allowed leftOut inside
  by_cases e : src = dir
  · simp [e]
  · simp [e, d, h]

/-- All else is in it: what is missing is a cache, in the bin, or a backup. -/
theorem the_rest_is_saved (home src dir p : Path) (a : src ≠ dir) (s : under src p = true)
    (cache : under (home ++ [".cache"]) p = false) (bin : under (home ++ [".local", "share", "Trash"]) p = false)
    (d : under dir p = false) : holds home src dir p = true := by
  unfold holds allowed leftOut
  cases h : inside src dir <;> simp [a, s, cache, bin, d]

/-- Backups kept in a folder above the one they save leave out nothing for
it: leaving that folder out would leave out everything. -/
theorem a_folder_above_hides_nothing (home src dir p : Path) (a : inside dir src = true) (s : under src p = true)
    (cache : under (home ++ [".cache"]) p = false) (bin : under (home ++ [".local", "share", "Trash"]) p = false) :
    holds home src dir p = true := by
  have ne : src ≠ dir := by
    intro e; simp [inside, e] at a
  have no : inside src dir = false := by
    cases h : inside src dir with
    | false => rfl
    | true =>
      simp only [inside, under, Bool.and_eq_true, List.isPrefixOf_iff_prefix, bne_iff_ne] at a h
      exact absurd (h.1.eq_of_length (Nat.le_antisymm h.1.length_le a.1.length_le)) h.2
  unfold holds allowed leftOut
  simp [ne, no, s, cache, bin]

/-- `_backup_archive`: which of tar's statuses are a whole archive. GNU tar
says 1 when a file changed while it was read; bsdtar says 1 for any fault. -/
def whole (gnu : Bool) (status : Nat) : Bool := status == 0 || (gnu && status == 1)

/-- A home in use can be saved, and an archive that lacks a file is none. -/
theorem in_use_is_no_fault : whole true 1 = true ∧ (∀ gnu n, 1 < n → whole gnu n = false) ∧ whole false 1 = false := by
  refine ⟨rfl, ?_, rfl⟩
  intro gnu n h
  have : n ≠ 0 ∧ n ≠ 1 := by omega
  simp [whole, this]

end Dotfiles.Whole
