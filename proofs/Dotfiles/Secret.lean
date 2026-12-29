/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Storing a secret

`dot_secrets_set` of `plugins/secret/libexec/secret/secrets_provider.sh`, the
decision of `dot secret set`: is the name good, did the store take the value,
is the name listed. `age` writes beside the old value and moves the new one
over it. That `pass` keeps the old value when it fails is `pass`'s own doing
and taken for granted here. Of the macOS keychain it is taken that an item's
date changes when, and only when, its value does (`after`): what became of a
value there can only be told from that, since looking at the value asks the
user.
-/

namespace Dotfiles.Secret

def letter (c : Char) : Bool :=
  ('A' ≤ c && c ≤ 'Z') || ('a' ≤ c && c ≤ 'z') || ('0' ≤ c && c ≤ '9') || c = '_'

/-- `dot_secrets_valid_key`: a name becomes a file name in the store. -/
def goodName : List Char → Bool
  | [] => false
  | c :: rest => letter c && rest.all fun d => letter d || d = '.' || d = '-'

inductive Store
  | age | pass | keychain | unknown
  deriving DecidableEq, Repr

/-- What the keychain does with a new value: takes it; refuses it and says so;
leaves the old one without a word; or changes it and then reports a failure, as
when the access list, which comes second, cannot be set. -/
inductive Reaction
  | takes | refuses | silent | halfway
  deriving DecidableEq, Repr

def Reaction.changes : Reaction → Bool
  | .takes | .halfway => true
  | _ => false

/-- `security` succeeds and prints no message. -/
def Reaction.clean : Reaction → Bool
  | .takes | .silent => true
  | _ => false

/-- What goes well around the command. -/
structure World where
  /-- the age identity is there -/
  identity : Bool := true
  /-- `age` or `pass` is installed -/
  program : Bool := true
  keygen : Bool := true
  /-- the recipient can be read from the identity -/
  recipient : Bool := true
  /-- the program wrote the whole value -/
  wrote : Bool := true
  /-- the list of names can be written -/
  canList : Bool := true
  /-- the command is no longer than `security -i` can read -/
  fits : Bool := true
  keychain : Reaction := .takes
  deriving DecidableEq, Repr

structure Box where
  held : List Char → Option (List Char)
  listed : List (List Char)

def oneLine (value : List Char) : Bool := value.all fun c => c ≠ '\n' && c ≠ '\r'

/-- `dot_secrets_keychain_verdict`, from the item's dates before and after (none:
no such item): 0 stored, 1 the old value is there, 2 changed with a failure, 3
nothing is there. -/
def verdict (before after : Option Nat) (clean : Bool) : Nat :=
  match after with
  | none => 3
  | some d => if before = some d then 1 else if clean then 0 else 2

/-- The item's date afterwards. The code waits until the second of the last
change is over, so `now` is not `before`. -/
def after (before : Option Nat) (r : Reaction) (now : Nat) : Option Nat :=
  if r.changes then some now else before

/-- "Stored" is the verdict exactly when the keychain took the value and said
nothing against it, whatever was there before. -/
theorem the_verdict_is_right (before : Option Nat) (r : Reaction) (now : Nat) (h : before ≠ some now) :
    verdict before (after before r now) r.clean = 0 ↔ r = .takes := by
  cases r <;> cases before <;> simp_all [verdict, after, Reaction.changes, Reaction.clean]

/-- "The old value is still there" is said only when that is so. -/
theorem old_value_is_said_rightly (before : Option Nat) (r : Reaction) (now : Nat) (h : before ≠ some now)
    (hv : verdict before (after before r now) r.clean = 1) : r.changes = false ∧ before ≠ none := by
  cases r <;> cases before <;> simp_all [verdict, after, Reaction.changes, Reaction.clean]

/-- The keychain is asked at all. -/
def askable (w : World) (value : List Char) : Bool := oneLine value && w.fits

/-- The store has the value, whole, and nothing went wrong. -/
def taken (w : World) (value : List Char) : Store → Bool
  | .age => w.identity && w.program && w.keygen && w.recipient && w.wrote
  | .pass => oneLine value && w.program && w.wrote
  | .keychain => askable w value && w.keychain = .takes
  | .unknown => false

/-- The value is in the store, whatever was reported. -/
def changed (w : World) (value : List Char) (s : Store) : Bool :=
  taken w value s || (s = .keychain && askable w value && w.keychain.changes)

def put (b : Box) (name value : List Char) : Box :=
  { b with held := fun n => if n = name then some value else b.held n }

/-- The exit status, and what the box holds afterwards. -/
def set (s : Store) (w : World) (b : Box) (name value : List Char) : Nat × Box :=
  if goodName name && taken w value s then
    if name ∈ b.listed then (0, put b name value)
    else if w.canList then (0, { put b name value with listed := b.listed ++ [name] })
    else (1, put b name value)
  else if goodName name && changed w value s then (1, put b name value)
  else (1, b)

/-- "Stored" is only said when the very value given is there and its name is
listed. Until 0.2.581 a store that failed was reported as stored. -/
theorem stored_means_it_is_there (s : Store) (w : World) (b : Box) (name value : List Char)
    (h : (set s w b name value).1 = 0) :
    (set s w b name value).2.held name = some value ∧ name ∈ (set s w b name value).2.listed := by
  unfold set at h ⊢
  split
  · split
    · simp_all [put]
    · split <;> simp_all [put]
  · split <;> simp_all

/-- Whatever fails, and wherever it stops, the name holds its old value or the
whole new one: never nothing, never a part. Until 0.2.581 `age` wrote over the
old value, and a full disk left half of the new one. -/
theorem a_value_is_never_lost (s : Store) (w : World) (b : Box) (name value : List Char) :
    (set s w b name value).2.held name = b.held name ∨
    (set s w b name value).2.held name = some value := by
  unfold set
  split
  · split
    · simp [put]
    · split <;> simp [put]
  · split <;> simp [put]

/-- When the store did not take the value, nothing at all has changed. The
keychain that changes a value and then fails is the one exception, and it is a
failure too. -/
theorem a_failed_store_changes_nothing (s : Store) (w : World) (b : Box) (name value : List Char)
    (h : changed w value s = false) : set s w b name value = (1, b) := by
  have ht : taken w value s = false := by
    simp only [changed, Bool.or_eq_false_iff] at h; exact h.1
  simp [set, h, ht]

/-- A keychain that leaves the old value is never reported as "Stored", with or
without a message of its own. Until 0.2.581 it was when there was an old one. -/
theorem an_unchanged_keychain_is_a_failure (w : World) (b : Box) (name value : List Char)
    (h : w.keychain.changes = false) : set .keychain w b name value = (1, b) := by
  have ht : w.keychain ≠ .takes := by intro e; simp [e, Reaction.changes] at h
  simp [set, taken, changed, h, ht]

/-- What `security -i` cannot read whole is never sent: it would store a part. -/
theorem what_does_not_fit_is_not_sent (w : World) (b : Box) (name value : List Char)
    (h : w.fits = false) : set .keychain w b name value = (1, b) := by
  simp [set, taken, changed, askable, h]

/-- No other secret is touched. -/
theorem other_secrets_stay (s : Store) (w : World) (b : Box) (name value other : List Char)
    (h : other ≠ name) : (set s w b name value).2.held other = b.held other := by
  unfold set
  split
  · split
    · simp [put, h]
    · split <;> simp [put, h]
  · split <;> simp [put, h]

/-- No name is dropped from the list. -/
theorem listed_names_stay (s : Store) (w : World) (b : Box) (name value other : List Char)
    (h : other ∈ b.listed) : other ∈ (set s w b name value).2.listed := by
  unfold set
  split
  · split
    · simpa [put]
    · split <;> simp [put, h]
  · split <;> simpa [put]

/-- A name is listed once, however often its value is set. -/
theorem listed_once (s : Store) (w : World) (b : Box) (name value : List Char)
    (h : b.listed.Nodup) : (set s w b name value).2.listed.Nodup := by
  unfold set
  split
  · split
    · simpa [put]
    · rename_i hn
      split
      · simp only
        rw [List.nodup_append]
        exact ⟨h, by simp, by intro a ha c hc; simp at hc; subst hc; intro e; subst e; exact hn ha⟩
      · simpa [put]
  · split <;> simpa [put]

/-- A secret's file stays in the store's own folder: a name that is accepted
has no slash and does not start with a dot or a dash. -/
theorem a_name_stays_in_its_folder (name : List Char) (h : goodName name = true) :
    '/' ∉ name ∧ name.head? ≠ some '.' ∧ name.head? ≠ some '-' ∧ name ≠ [] := by
  cases name with
  | nil => simp [goodName] at h
  | cons c rest =>
    simp only [goodName, Bool.and_eq_true, List.all_eq_true] at h
    obtain ⟨hc, hr⟩ := h
    refine ⟨?_, ?_, ?_, by simp⟩
    · intro hm
      rcases List.mem_cons.mp hm with e | hm
      · subst e; revert hc; decide
      · have := hr _ hm; revert this; decide
    · intro e; simp at e; subst e; revert hc; decide
    · intro e; simp at e; subst e; revert hc; decide

/-- `pass` gives back one line: a value of several is refused, not cut short. -/
theorem pass_takes_one_line (w : World) (b : Box) (name value : List Char) (h : '\n' ∈ value) :
    set .pass w b name value = (1, b) := by
  apply a_failed_store_changes_nothing
  have : oneLine value = false := by
    simp only [oneLine, List.all_eq_false]
    exact ⟨'\n', h, by decide⟩
  simp [taken, changed, this]

end Dotfiles.Secret
