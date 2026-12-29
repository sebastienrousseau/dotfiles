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
and taken for granted here; the macOS keychain is not in this model.
-/

namespace Dotfiles.Secret

def letter (c : Char) : Bool :=
  ('A' ≤ c && c ≤ 'Z') || ('a' ≤ c && c ≤ 'z') || ('0' ≤ c && c ≤ '9') || c = '_'

/-- `dot_secrets_valid_key`: a name becomes a file name in the store. -/
def goodName : List Char → Bool
  | [] => false
  | c :: rest => letter c && rest.all fun d => letter d || d = '.' || d = '-'

inductive Store
  | age | pass | unknown
  deriving DecidableEq, Repr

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
  deriving DecidableEq, Repr

structure Box where
  held : List Char → Option (List Char)
  listed : List (List Char)

def oneLine (value : List Char) : Bool := value.all fun c => c ≠ '\n' && c ≠ '\r'

/-- The store has the value, whole. -/
def taken (w : World) (value : List Char) : Store → Bool
  | .age => w.identity && w.program && w.keygen && w.recipient && w.wrote
  | .pass => oneLine value && w.program && w.wrote
  | .unknown => false

def put (b : Box) (name value : List Char) : Box :=
  { b with held := fun n => if n = name then some value else b.held n }

/-- The exit status, and what the box holds afterwards. -/
def set (s : Store) (w : World) (b : Box) (name value : List Char) : Nat × Box :=
  if goodName name && taken w value s then
    if name ∈ b.listed then (0, put b name value)
    else if w.canList then (0, { put b name value with listed := b.listed ++ [name] })
    else (1, put b name value)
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
  · simp_all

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
  · simp

/-- When the store did not take the value, nothing at all has changed. -/
theorem a_failed_store_changes_nothing (s : Store) (w : World) (b : Box) (name value : List Char)
    (h : taken w value s = false) : set s w b name value = (1, b) := by
  simp [set, h]

/-- No other secret is touched. -/
theorem other_secrets_stay (s : Store) (w : World) (b : Box) (name value other : List Char)
    (h : other ≠ name) : (set s w b name value).2.held other = b.held other := by
  unfold set
  split
  · split
    · simp [put, h]
    · split <;> simp [put, h]
  · rfl

/-- No name is dropped from the list. -/
theorem listed_names_stay (s : Store) (w : World) (b : Box) (name value other : List Char)
    (h : other ∈ b.listed) : other ∈ (set s w b name value).2.listed := by
  unfold set
  split
  · split
    · simpa [put]
    · split <;> simp [put, h]
  · exact h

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
  · exact h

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
  simp [taken, this]

end Dotfiles.Secret
