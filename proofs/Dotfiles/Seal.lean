/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Whole

/-!
The files `dot secret new` and `dot secret key new` encrypt. They are written
as Whole says; here is what may go wrong before that, and which key goes into
which file. The code is plugins/secret/libexec/seal.sh.
-/

namespace Dotfiles.Seal
open Dotfiles.Whole

/-- How encrypting goes: whether age-keygen gives the owner's public key, and
how age ends. Without that key there is nobody to encrypt for. -/
def sealed (recipient : Bool) (age : Run) : Run := if recipient then age else .failed

/-- `dot secret new`, or `key new`: the file after it, and whether it fails.
`ready` is a key and age to use it. -/
def make (ready recipient : Bool) (before : Option Nat) (age : Run) : Option Nat × Bool :=
  if ready then
    let w := write false before none (sealed recipient age)
    (w.file, fails false w.says)
  else (before, true)

/-- Success means that the encrypted file is there: a secret believed safe
that is nowhere is lost with the disk. -/
theorem success_is_encrypted (ready recipient : Bool) (before : Option Nat) (age : Run)
    (h : (make ready recipient before age).2 = false) : (make ready recipient before age).1.isSome = true := by
  unfold make sealed at h ⊢
  cases ready <;> cases recipient <;> cases before <;> cases age <;> simp_all [write, fails, Option.or]

/-- A file that is there is never replaced, whatever goes wrong. -/
theorem your_secrets_stay (ready recipient : Bool) (c : Nat) (age : Run) :
    (make ready recipient (some c) age).1 = some c := by
  unfold make sealed
  cases ready <;> cases recipient <;> cases age <;> simp [write]

/-- Encrypting that failed leaves no file, so the next run is not told that
it is done already. -/
theorem a_failure_is_no_dead_end (recipient : Bool) (age : Run) (c : Nat)
    (h : (make true recipient none age).2 = true) :
    make true true (make true recipient none age).1 (.wrote c) = (some c, false) := by
  unfold make sealed at h ⊢
  cases recipient <;> cases age <;> simp_all [write, fails, Option.or]

/-- What `dot secret edit` opens, or why it opens nothing. -/
inductive Edit
  | noKey
  | noFile
  | env
  | old
  deriving DecidableEq, Repr

/-- `cmd_secrets_edit`: whether the key, the file of `dot secret new` and one
with the older name are there. -/
def edit (key env old : Bool) : Edit :=
  if key then if env then .env else if old then .old else .noFile else .noKey

/-- What `dot secret new` made is what `dot secret edit` opens, also when
there is a file with the older name. -/
theorem edit_opens_what_new_made (ready recipient old : Bool) (before : Option Nat) (age : Run)
    (h : (make ready recipient before age).2 = false) :
    edit true (make ready recipient before age).1.isSome old = .env := by
  simp [edit, success_is_encrypted ready recipient before age h]

/-- Without a key, or without a file, nothing is opened, and it is said which
of the two is missing. -/
theorem edit_names_what_is_missing (key env old : Bool) :
    (edit key env old = .noKey ↔ key = false) ∧
    (edit key env old = .noFile ↔ key = true ∧ env = false ∧ old = false) := by
  cases key <;> cases env <;> cases old <;> decide

/-- The last part of a path, as `basename` has it. -/
def base (key : Path) : String := key.getLastD ""

/-- `seal_key_file`: the characters of the name of the encrypted copy. -/
def keyFile (key : Path) : List Char := "encrypted_".toList ++ (base key).toList ++ ".age".toList

/-- Keys with different names go to different files: the second is not taken
for the first, "already encrypted". -/
theorem each_key_has_its_file (a b : Path) (h : base a ≠ base b) : keyFile a ≠ keyFile b := by
  intro e
  apply h
  have := List.append_cancel_right e
  exact String.toList_inj.mp (List.append_cancel_left this)

/-- The keys of a run one after the other, each into its own file unless
that is there: which files hold which key. -/
def encryptAll (keys : List Path) (disk : List Char → Option Path) : List Char → Option Path :=
  keys.foldl (fun d k f => if f = keyFile k then (d f).or (some k) else d f) disk

/-- Both keys are saved, in either order. -/
theorem two_keys_are_two_files (a b : Path) (h : base a ≠ base b) :
    let disk := encryptAll [a, b] (fun _ => none)
    disk (keyFile a) = some a ∧ disk (keyFile b) = some b := by
  have ne := each_key_has_its_file a b h
  simp [encryptAll, ne, Ne.symm ne]

end Dotfiles.Seal
