/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
The settings of this computer, which chezmoi reads before anything else: a
line lost there, or one table named twice, and no command of dot applies.
`dot config profile set` changes one setting in it, `dot secret init` the
three about encryption.

The code is `_profile_set` and `_set_host_profile` of
plugins/config/libexec/config.sh, and plugins/secret/libexec/age-init.sh. A line is
read as those two write it, `name = "value"`; what TOML allows beyond that is
not modelled.
-/

namespace Dotfiles.Host

inductive Line
  /-- `[name]`, and whether a comment follows on that line -/
  | table (name : String) (comment : Bool)
  | setting (name value : String)
  /-- a blank line or a comment -/
  | other (text : String)
  deriving DecidableEq, Repr

open Line

/-- The setting `k` of table `t`, when the lines begin in table `now`; the
top of the file is table `""`. -/
def get (t k : String) : String → List Line → Option String
  | _, [] => none
  | _, table n _ :: r => get t k n r
  | now, setting n v :: r => if now = t ∧ n = k then some v else get t k now r
  | now, other _ :: r => get t k now r

/-! ### The profile -/

/-- `_set_host_profile`: `now` is the table, `done` whether it is written. -/
def put (p : String) : String → Bool → List Line → List Line
  | _, true, [] => []
  | now, false, [] =>
    if now = "data" then [setting "profile" p] else [other "", table "data" false, setting "profile" p]
  | now, done, table n c :: r =>
    if now = "data" ∧ done = false then setting "profile" p :: table n c :: put p n true r
    else table n c :: put p n done r
  | now, done, setting n v :: r =>
    if now = "data" ∧ done = false ∧ n = "profile" then setting "profile" p :: put p now true r
    else setting n v :: put p now done r
  | now, done, other s :: r => other s :: put p now done r

/-- `_profile_set`: the file after it, or none when the name is refused. -/
def setProfile (offered : List String) (p : String) (file : List Line) : Option (List Line) :=
  if p ≠ "" ∧ (p ∈ offered ∨ get "data" "profile" "" file = some p) then some (put p "" false file) else none

theorem put_is_read (p now : String) (f : List Line) :
    get "data" "profile" now (put p now false f) = some p := by
  induction f generalizing now with
  | nil => unfold put; split <;> simp_all [get]
  | cons l r ih =>
    cases l with
    | table n c => unfold put; split <;> simp_all [get]
    | setting n v =>
      unfold put
      split
      · simp_all [get]
      · rename_i h
        have : ¬(now = "data" ∧ n = "profile") := by simpa using h
        simp [get, this, ih]
    | other s => simp [put, get, ih]

theorem put_keeps (p t k now : String) (done : Bool) (f : List Line) (h : ¬(t = "data" ∧ k = "profile")) :
    get t k now (put p now done f) = get t k now f := by
  have away : ∀ n : String, n = "data" → ¬(n = t ∧ "profile" = k) := by
    rintro n rfl ⟨a, b⟩; exact h ⟨a.symm, b.symm⟩
  induction f generalizing now done with
  | nil =>
    cases done
    · by_cases e : now = "data"
      · simp [put, get, e, away "data" rfl]
      · simp [put, get, e, away "data" rfl]
    · simp [put]
  | cons l r ih =>
    cases l with
    | table n c =>
      by_cases e : now = "data" ∧ done = false
      · simp [put, get, e, away "data" rfl, ih]
      · simp only [put, get, e, ite_false, ih]
    | setting n v =>
      by_cases e : now = "data" ∧ done = false ∧ n = "profile"
      · simp [put, get, e, away "data" rfl, ih]
      · simp only [put, get, e, ite_false, ih]
    | other s => simp [put, get, ih]

/-- The profile you set is the one that is read afterwards, whatever was in
the file. -/
theorem the_profile_you_set_is_read (offered : List String) (p : String) (f g : List Line)
    (h : setProfile offered p f = some g) : get "data" "profile" "" g = some p := by
  unfold setProfile at h; split at h
  · cases h; exact put_is_read p "" f
  · cases h

/-- Every other setting has the value it had. -/
theorem your_other_settings_stay (offered : List String) (p t k : String) (f g : List Line)
    (h : setProfile offered p f = some g) (o : ¬(t = "data" ∧ k = "profile")) :
    get t k "" g = get t k "" f := by
  unfold setProfile at h; split at h
  · cases h; exact put_keeps p t k "" false f o
  · cases h

/-- A name is taken only when the setup offers it or it is in use already. -/
theorem no_unknown_profile (offered : List String) (p : String) (f g : List Line)
    (h : setProfile offered p f = some g) : p ∈ offered ∨ get "data" "profile" "" f = some p := by
  unfold setProfile at h; split at h
  · rename_i e; exact e.2
  · cases h

/-! ### Encryption -/

/-- The lines without the table `[age]` and without a line that sets
`encryption`; `gone` is whether they begin in that table. -/
def drop : Bool → List Line → List Line
  | _, [] => []
  | _, table n c :: r => if n = "age" then drop true r else table n c :: drop false r
  | gone, setting n v :: r => if gone ∨ n = "encryption" then drop gone r else setting n v :: drop gone r
  | gone, other s :: r => if gone then drop gone r else other s :: drop gone r

/-- `encryption` belongs to no table, so it goes above the first. -/
def insert : List Line → List Line
  | [] => [setting "encryption" "age", other ""]
  | table n c :: r => setting "encryption" "age" :: other "" :: table n c :: r
  | l :: r => l :: insert r

def ageTable (key recipient : String) : List Line :=
  [other "", table "age" false, setting "identity" key, setting "recipient" recipient]

/-- What age-init.sh makes of the settings. -/
def useAge (key recipient : String) (f : List Line) : List Line :=
  insert (drop false f) ++ ageTable key recipient

theorem get_append (t k now : String) (f : List Line) (key recipient : String) :
    get t k now (f ++ ageTable key recipient) = (get t k now f).or (get t k "" (ageTable key recipient)) := by
  induction f generalizing now with
  | nil => simp [ageTable, get]
  | cons l r ih =>
    cases l with
    | table n c => simp [get, ih]
    | setting n v => simp only [List.cons_append, get]; split <;> simp [ih]
    | other s => simp [get, ih]

theorem insert_keeps (t k now : String) (f : List Line) (h : k ≠ "encryption") :
    get t k now (insert f) = get t k now f := by
  have h' : "encryption" ≠ k := Ne.symm h
  induction f generalizing now with
  | nil => simp [insert, get, h']
  | cons l r ih => cases l <;> simp [insert, get, h', ih]

theorem drop_keeps (t k now shown : String) (gone : Bool) (f : List Line) (ht : t ≠ "age") (hk : k ≠ "encryption")
    (h : if gone then now = "age" else shown = now) :
    get t k shown (drop gone f) = get t k now f := by
  induction f generalizing now shown gone with
  | nil => simp [drop, get]
  | cons l r ih =>
    cases l with
    | table n c =>
      by_cases e : n = "age"
      · subst e; simp only [drop, get, ite_true]; exact ih _ _ true (by simp)
      · simp only [drop, get, e, ite_false]; exact ih _ _ false (by simp)
    | setting n v =>
      cases gone
      · have h : shown = now := by simpa using h
        subst h
        by_cases e : n = "encryption"
        · subst e
          have : ¬(shown = t ∧ "encryption" = k) := fun x => hk x.2.symm
          simp only [drop, get, this, ite_false, or_true, ite_true]; exact ih _ _ false (by simp)
        · simp only [drop, get, e, or_false, Bool.false_eq_true, ite_false]
          rw [ih shown shown false (by simp)]
      · have h : now = "age" := by simpa using h
        subst h
        have : ¬("age" = t ∧ n = k) := fun x => ht x.1.symm
        simp only [drop, get, this, ite_false, true_or, ite_true]; exact ih _ _ true (by simp)
    | other s =>
      cases gone
      · have h : shown = now := by simpa using h
        subst h
        simp only [drop, get, Bool.false_eq_true, ite_false]; exact ih _ _ false (by simp)
      · simp only [drop, get, ite_true]; exact ih _ _ true h

theorem drop_has_no_encryption (gone : Bool) (f : List Line) (v : String) :
    setting "encryption" v ∉ drop gone f := by
  induction f generalizing gone with
  | nil => simp [drop]
  | cons l r ih =>
    cases l with
    | table n c => simp only [drop]; split <;> simp [ih]
    | setting n w =>
      simp only [drop]; split
      · exact ih _
      · rename_i e
        have : "encryption" ≠ n := fun x => e (.inr x.symm)
        simp [ih, this]
    | other s => simp only [drop]; split <;> simp [ih]

theorem drop_has_no_age (gone : Bool) (f : List Line) (c : Bool) : table "age" c ∉ drop gone f := by
  induction f generalizing gone with
  | nil => simp [drop]
  | cons l r ih =>
    cases l with
    | table n d =>
      by_cases e : n = "age"
      · simp [drop, e, ih]
      · simp [drop, e, ih, Ne.symm e]
    | setting n v => simp only [drop]; split <;> simp [ih]
    | other s => simp only [drop]; split <;> simp [ih]

theorem insert_is_read (f : List Line) (h : ∀ v, setting "encryption" v ∉ f) :
    get "" "encryption" "" (insert f) = some "age" := by
  induction f with
  | nil => simp [insert, get]
  | cons l r ih =>
    have hr : ∀ v, setting "encryption" v ∉ r := fun v m => h v (List.mem_cons_of_mem _ m)
    cases l with
    | table n c => simp [insert, get]
    | setting n v =>
      have : n ≠ "encryption" := fun e => h v (by simp [e])
      simp [insert, get, this, ih hr]
    | other s => simp [insert, get, ih hr]

theorem no_table_no_setting (k now : String) (f : List Line) (hn : now ≠ "age") (h : ∀ c, table "age" c ∉ f) :
    get "age" k now f = none := by
  induction f generalizing now with
  | nil => simp [get]
  | cons l r ih =>
    have hr : ∀ c, table "age" c ∉ r := fun c m => h c (List.mem_cons_of_mem _ m)
    cases l with
    | table n c =>
      have : n ≠ "age" := fun e => h c (by simp [e])
      simp [get, ih n this hr]
    | setting n v => simp [get, hn, ih now hn hr]
    | other s => simp [get, ih now hn hr]

/-- chezmoi is told to encrypt with age, with this key, for its owner. -/
theorem age_is_what_is_read (key recipient : String) (f : List Line) :
    get "" "encryption" "" (useAge key recipient f) = some "age" ∧
    get "age" "identity" "" (useAge key recipient f) = some key ∧
    get "age" "recipient" "" (useAge key recipient f) = some recipient := by
  have none (k : String) (h : k ≠ "encryption") : get "age" k "" (insert (drop false f)) = none := by
    rw [insert_keeps _ _ _ _ h]
    exact no_table_no_setting k "" _ (by decide) (drop_has_no_age false f)
  unfold useAge
  refine ⟨?_, ?_, ?_⟩
  · rw [get_append, insert_is_read _ (drop_has_no_encryption false f)]; rfl
  · rw [get_append, none _ (by decide)]; simp [ageTable, get]
  · rw [get_append, none _ (by decide)]; simp [ageTable, get]

/-- Every setting that is not about encryption has the value it had. -/
theorem encryption_changes_nothing_else (key recipient t k : String) (f : List Line)
    (ht : t ≠ "age") (hk : k ≠ "encryption") :
    get t k "" (useAge key recipient f) = get t k "" f := by
  have ht' : "age" ≠ t := Ne.symm ht
  unfold useAge
  rw [get_append, insert_keeps _ _ _ _ hk, drop_keeps t k "" "" false f ht hk (by simp)]
  simp [ageTable, get, ht']

/-- `dot secret init`: the key that is there, the one that age-keygen makes
(none when it fails), and whether it can say whom that key is for. What is
left: the key, the settings, and whether the command fails. -/
def init (path : String) (before made : Option String) (recipient : Option String) (f : List Line) :
    Option String × List Line × Bool :=
  match before.or made, recipient with
  | some k, some r => (some k, useAge path r f, false)
  | k, _ => (k, f, true)

/-- A key that is there is never replaced: what it sealed would be lost. -/
theorem your_key_stays (path k : String) (made recipient : Option String) (f : List Line) :
    (init path (some k) made recipient f).1 = some k := by
  cases recipient <;> simp [init]

/-- Success means that there is a key and that chezmoi is told of it. -/
theorem success_has_a_key (path : String) (before made recipient : Option String) (f : List Line)
    (h : (init path before made recipient f).2.2 = false) :
    (init path before made recipient f).1.isSome = true ∧
    get "age" "identity" "" (init path before made recipient f).2.1 = some path := by
  unfold init at h ⊢
  cases e : before.or made <;> cases recipient <;> simp_all [age_is_what_is_read]

/-- When it fails, the settings are as they were. -/
theorem a_failure_leaves_the_settings (path : String) (before made recipient : Option String) (f : List Line)
    (h : (init path before made recipient f).2.2 = true) :
    (init path before made recipient f).2.1 = f := by
  unfold init at h ⊢
  cases before <;> cases made <;> cases recipient <;> simp_all [Option.or]

end Dotfiles.Host
