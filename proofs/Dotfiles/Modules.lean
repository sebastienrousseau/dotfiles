/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Modules: files of yours among files of theirs

`plugins/cli/libexec/registry/registry-change.sh`: what `dot cli install`,
`dot cli update` and `dot cli remove` do with each file, and
`registry-url.sh`: what `dot cli registry set` does with its settings file.
-/

namespace Dotfiles.Modules

/-- What is at the place of a file of a module. -/
inductive Home
  | absent
  | file (text : String)
  /-- A link: no module has one, so it is yours. -/
  | link
  | folder
  /-- Nothing, and a file or a link of yours is where a folder above goes. -/
  | blocked
  deriving DecidableEq, Repr

/-- What the record of another module says about this file. -/
inductive Answer | has | hasNot | unclear
  deriving DecidableEq, Repr

/-- `_registry_shared`: another module has it, or may have it. -/
def shared (others : List Answer) : Bool := others.any (· ≠ .hasNot)

/-! ## dot cli remove -/

inductive Verdict | gone | changed | shared | remove
  deriving DecidableEq, Repr

/-- `_registry_remove_plan` for one file; `text`: what the module installed. -/
def plan (text : String) (home : Home) (others : List Answer) : Verdict :=
  match home with
  | .absent | .blocked => .gone
  | .link | .folder => .changed
  | .file c => if c ≠ text then .changed else if Modules.shared others then .shared else .remove

def afterRemove (text : String) (home : Home) (others : List Answer) : Home :=
  if plan text home others = .remove then .absent else home

/-- **A removal takes only what the module installed, as it installed it, and
no other module has**: a changed file, a link and a folder of yours stay, and
so does a file when one record cannot be read. -/
theorem remove_takes_only_its_own (text : String) (home : Home) (others : List Answer)
    (h : afterRemove text home others ≠ home) : home = .file text ∧ ∀ o ∈ others, o = .hasNot := by
  unfold afterRemove at h
  split at h
  · next hp =>
    unfold plan at hp
    split at hp <;> try cases hp
    next c =>
      split at hp
      · cases hp
      · next hc =>
        split at hp
        · cases hp
        · next hs =>
          exact ⟨by simpa using hc, by simpa [Modules.shared] using hs⟩
  · exact absurd rfl h

/-! ## dot cli update -/

/-- A file of the installed version, the new one, or both. -/
structure Target where
  old : Option String
  new : Option String
  home : Home
  others : List Answer
  /-- Below `~/.config`, which is yours to edit. -/
  config : Bool
  deriving Repr

/-- It is not what the installed version put there. -/
def edited (t : Target) : Bool := t.old.any fun c => t.home ≠ .file c

/-- `_CHANGE_KEEP` -/
def kept (t : Target) : Bool := edited t && t.config

def present : Home → Bool
  | .absent | .blocked => false
  | _ => true

/-- `_registry_update_intact`, `_registry_update_clash` and
`_registry_in_the_way`. -/
def refuses (t : Target) : Bool :=
  (edited t && !t.config) ||
  (t.old.isNone && present t.home && t.new.any fun c => t.home ≠ .file c) ||
  (t.new.isSome && (t.home = .blocked || (t.home = .folder && !kept t)))

/-- `_registry_update_write` and `_registry_update_drop`. -/
def afterUpdate (t : Target) : Home :=
  if kept t then t.home
  else match t.new, t.old with
    | some c, _ => .file c
    | none, some _ => if shared t.others then t.home else .absent
    | none, none => t.home

def update (ts : List Target) : Option (List Home) :=
  if ts.any refuses then none else some (ts.map afterUpdate)

theorem goes_on (ts : List Target) (hs : List Home) (h : update ts = some hs) (t : Target) (ht : t ∈ ts) :
    refuses t = false := by
  unfold update at h
  split at h
  · cases h
  · next hn => simpa using List.any_eq_false.mp (by simpa using hn) t ht

/-- **An update that goes on changes nothing of yours**: what is there and is
not what the module installed is there afterwards, as it was. -/
theorem update_changes_nothing_of_yours (ts : List Target) (hs : List Home) (h : update ts = some hs)
    (t : Target) (ht : t ∈ ts) (hp : present t.home = true) (hy : ∀ c, t.old = some c → t.home ≠ .file c) :
    afterUpdate t = t.home := by
  have hr := goes_on ts hs h t ht
  obtain ⟨old, new, home, others, config⟩ := t
  cases old with
  | some c =>
    have he : home ≠ .file c := hy c rfl
    cases config <;> simp_all [refuses, edited, kept, afterUpdate]
  | none =>
    cases new with
    | none => simp [afterUpdate, kept, edited]
    | some c => simp_all [refuses, edited, kept, afterUpdate]

/-- **A file that another module has, or may have, is not deleted** because
the new version no longer has it. -/
theorem update_deletes_no_shared_file (t : Target) (hs : shared t.others = true) (hp : present t.home = true) :
    present (afterUpdate t) = true := by
  unfold afterUpdate
  split
  · exact hp
  · split
    · rfl
    · simpa [hs] using hp
    · exact hp

/-- **All or nothing**: when one file stands against it, no file changes. -/
theorem one_refusal_stops_all (ts : List Target) (t : Target) (ht : t ∈ ts) (hr : refuses t = true) :
    update ts = none := by
  unfold update
  rw [ite_eq_left]
  exact List.any_eq_true.mpr ⟨t, ht, hr⟩

/-! ## An update that stops half-way -/

abbrev Homes := String → Home

/-- `_registry_update_save` -/
def save (targets : List String) (h : Homes) : List (String × Home) := targets.map fun t => (t, h t)

/-- `_registry_update_undo` -/
def undo (saved : List (String × Home)) (now : Homes) : Homes := fun p => (saved.lookup p).getD (now p)

theorem save_lookup (targets : List String) (h : Homes) (p : String) :
    (save targets h).lookup p = if p ∈ targets then some (h p) else none := by
  induction targets with
  | nil => rfl
  | cons t rest ih =>
    unfold save at ih ⊢
    by_cases hp : p = t
    · subst hp; simp
    · have hb : (p == t) = false := by simpa using hp
      simp [List.lookup, hb, ih, hp]

/-- **An undone update leaves every file as it was**, wherever it stopped: it
may have changed any of its files, each to anything, or none. -/
theorem undo_restores (targets : List String) (before now : Homes)
    (only : ∀ p, p ∉ targets → now p = before p) : undo (save targets before) now = before := by
  funext p
  unfold undo
  rw [save_lookup]
  by_cases hp : p ∈ targets
  · simp [hp]
  · simp [hp, only p hp]

/-! ## dot cli install -/

/-- For one file: what is there afterwards and what was put aside; none when
the install stops. -/
def install (text : String) (home : Home) : Option (Home × Option Home) :=
  match home with
  | .blocked | .folder => none
  | .absent => some (.file text, none)
  | h => some (.file text, if h = .file text then none else some h)

/-- **An install costs you no file**: what was there is there as it was, or a
copy of it has been put aside. -/
theorem install_costs_no_file (text : String) (home after : Home) (aside : Option Home)
    (h : install text home = some (after, aside)) (hp : present home = true) :
    after = home ∨ aside = some home := by
  cases home with
  | absent => cases hp
  | blocked => cases hp
  | folder => cases h
  | link => cases h; exact .inr (by simp)
  | file c =>
    cases h
    by_cases hc : c = text
    · exact .inl (by rw [hc])
    · exact .inr (by simp [hc])

/-! ## dot cli registry set -/

/-- A line of `registry.toml`. -/
inductive Line
  /-- `url = …`, with what follows the `=`. -/
  | url (value : String)
  | other (text : String)
  deriving DecidableEq, Repr

def blank (c : Char) : Bool := c = ' ' || c = '\t'

/-- `_registry_url_in`, for the value of a line. -/
def value (raw : List Char) : List Char :=
  match raw with
  | '"' :: rest => rest.takeWhile (· ≠ '"')
  | '\'' :: rest => rest.takeWhile (· ≠ '\'')
  | _ => raw.takeWhile fun c => !blank c

def read (ls : List Line) : Option String :=
  ls.findSome? fun | .url v => some (String.ofList (value v.toList)) | .other _ => none

/-- `_registry_url_ok` -/
def accepts (u : String) : Bool :=
  ("https://".toList.isPrefixOf u.toList || "file://".toList.isPrefixOf u.toList) &&
  u.toList.all fun c => !(c.isWhitespace || c.toNat < 32 || c.toNat = 127 || c = '"' || c = '\\')

def quoted (u : String) : String := String.ofList ('"' :: u.toList ++ ['"'])

def replaceFirst (l : Line) : List Line → Option (List Line)
  | [] => none
  | .url _ :: rest => some (l :: rest)
  | .other t :: rest => (replaceFirst l rest).map (.other t :: ·)

/-- `_registry_url_put` -/
def put (u : String) (ls : List Line) : List Line :=
  (replaceFirst (.url (quoted u)) ls).getD (.url (quoted u) :: ls)

theorem quoted_reads_back (u : String) (h : accepts u = true) :
    String.ofList (value (quoted u).toList) = u := by
  have hq : ∀ c ∈ u.toList, c ≠ '"' := by
    intro c hc e
    unfold accepts at h
    have := List.all_eq_true.mp (Bool.and_eq_true_iff.mp h).2 c hc
    simp [e] at this
  have ht : (u.toList ++ ['"']).takeWhile (· ≠ '"') = u.toList := by
    rw [List.takeWhile_append_of_pos (by intro c hc; simpa using hq c hc)]
    simp
  simp only [quoted, value, String.toList_ofList, List.cons_append]
  rw [ht, String.ofList_toList]

theorem read_replaced (u : String) (h : accepts u = true) (ls out : List Line)
    (hr : replaceFirst (.url (quoted u)) ls = some out) : read out = some u := by
  induction ls generalizing out with
  | nil => cases hr
  | cons l rest ih =>
    cases l with
    | url v => cases hr; simp [read, quoted_reads_back u h]
    | other t =>
      simp only [replaceFirst, Option.map_eq_some_iff] at hr
      obtain ⟨o, ho, rfl⟩ := hr
      simpa [read] using ih o ho

/-- **The address that was set is the one that is read back.** -/
theorem set_is_read_back (u : String) (ls : List Line) (h : accepts u = true) : read (put u ls) = some u := by
  unfold put
  cases hr : replaceFirst (.url (quoted u)) ls with
  | none => simp [read, quoted_reads_back u h]
  | some out => exact read_replaced u h ls out hr

def isOther : Line → Bool | .other _ => true | .url _ => false

/-- **Every other line of your file stays**, in its order. -/
theorem other_lines_stay (u : String) (ls : List Line) : (put u ls).filter isOther = ls.filter isOther := by
  unfold put
  cases hr : replaceFirst (.url (quoted u)) ls with
  | none => simp [isOther]
  | some out =>
    show out.filter isOther = _
    induction ls generalizing out with
    | nil => cases hr
    | cons l rest ih =>
      cases l with
      | url v => cases hr; simp [isOther]
      | other t =>
        simp only [replaceFirst, Option.map_eq_some_iff] at hr
        obtain ⟨o, ho, rfl⟩ := hr
        show Line.other t :: o.filter isOther = Line.other t :: rest.filter isOther
        rw [ih o ho]

end Dotfiles.Modules
