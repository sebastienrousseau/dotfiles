/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Rollback

/-!
# Which paths an apply saves

`_dot_gen_from_status` and `_dot_gen_fill` of `lib/dot/generations.sh`: from
the lines of `chezmoi status` to the list a rollback goes by. That the status
names what the apply changes is chezmoi's word, and written as `Honest`.
-/

namespace Dotfiles.Capture
open Dotfiles.Rollback

/-- The second letter of a line: what the apply does. -/
inductive Letter | keep | create | delete | modify | script
  deriving DecidableEq, Repr

structure Line where
  letter : Letter
  path : Path
  deriving DecidableEq, Repr

def firstLetter (c : Char) : Bool := c = ' ' || c = 'A' || c = 'D' || c = 'M'

def secondLetter : Char → Option Letter
  | ' ' => some .keep
  | 'A' => some .create
  | 'D' => some .delete
  | 'M' => some .modify
  | 'R' => some .script
  | _ => none

/-- One line: two letters, a space and a path below the home folder. -/
def parse : List Char → Option Line
  | a :: b :: ' ' :: c :: rest =>
    if firstLetter a && c ≠ '/' then
      (secondLetter b).map fun l => ⟨l, (String.ofList (c :: rest)).splitOn "/"⟩
    else none
  | _ => none

/-- All lines, empty ones left out: one that is not understood is a refusal. -/
def parseAll (ls : List String) : Option (List Line) :=
  (ls.filter (· ≠ "")).mapM fun l => parse l.toList

def acts (l : Line) : Bool := l.letter ≠ .keep && l.letter ≠ .script

/-- Whether what lies below goes with it: `dirs` are the directories there are
after the apply. -/
def wholeTree (before : Home) (dirs : List Path) (l : Line) : Bool :=
  (get before l.path).isDir && (l.letter = .delete || (l.letter = .modify && l.path ∉ dirs))

/-- What is saved for one line. -/
def saveLine (before : Home) (dirs : List Path) (l : Line) : Home :=
  if wholeTree before dirs l then
    (before.filter fun e => l.path.isPrefixOf e.1).map fun e => (e.1, get before e.1)
  else [(l.path, get before l.path)]

def isLink : Node → Bool
  | .link _ => true
  | _ => false

/-- `_dot_gen_fill`: what a generation holds. `links`: symlinks saved so far. -/
def record (before : Home) (dirs : List Path) : List Path → List Line → Home
  | _, [] => []
  | links, l :: ls =>
    if !acts l then record before dirs links ls
    else if links.any fun q => below q l.path then record before dirs links ls
    else saveLine before dirs l ++
      record before dirs (if isLink (get before l.path) then l.path :: links else links) ls

/-- `_dot_gen_from_status | _dot_gen_fill`: from the text of the status, or a
refusal, and then the apply does not run. -/
def capture (before : Home) (dirs : List Path) (status : List String) : Option Home :=
  (parseAll status).map (record before dirs [])

/-- What lies below something is there only when that is a directory. -/
def Tree (h : Home) : Prop := ∀ p q, below p q = true → get h q ≠ .absent → (get h p).isDir = true

/-- What the theorems take from chezmoi: a path that the apply changes has a
line of its own, or lies below one that stops, or starts, being a directory. -/
structure Honest (before after : Home) (dirs : List Path) (ls : List Line) : Prop where
  named : ∀ p, get before p ≠ get after p → ∃ l ∈ ls, acts l = true ∧
    (l.path = p ∨ (below l.path p = true ∧ get before l.path ≠ .absent ∧
      ((get before l.path).isDir = true → wholeTree before dirs l = true)))
  gone : ∀ l ∈ ls, wholeTree before dirs l = true → (get after l.path).isDir = false

theorem below_trans {p q r : Path} (h1 : below p q = true) (h2 : below q r = true) : below p r = true := by
  simp only [below, Bool.and_eq_true, List.isPrefixOf_iff_prefix, decide_eq_true_eq] at *
  refine ⟨h1.1.trans h2.1, fun e => ?_⟩
  subst e
  exact h1.2 (h1.1.eq_of_length_le h2.1.length_le)

/-- Each line that acts is saved, or lies below a symlink that is. -/
theorem record_covers (before : Home) (dirs : List Path) : ∀ ls links saved,
    record before dirs links ls = saved → ∀ l ∈ ls, acts l = true →
      (∃ q ∈ links, below q l.path = true) ∨
      (∃ e ∈ saved, isLink e.2 = true ∧ below e.1 l.path = true) ∨
      (∀ e ∈ saveLine before dirs l, e ∈ saved) := by
  intro ls
  induction ls with
  | nil => intro _ _ _ l hl; cases hl
  | cons x ls ih =>
    intro links saved h l hl ha
    unfold record at h
    split at h
    · next hx =>
      rcases List.mem_cons.mp hl with rfl | hl
      · simp [ha] at hx
      · exact ih links saved h l hl ha
    · split at h
      · next hq =>
          rcases List.mem_cons.mp hl with rfl | hl
          · exact .inl (by simpa using hq)
          · exact ih links saved h l hl ha
      · · subst h
          rcases List.mem_cons.mp hl with rfl | hl
          · exact .inr (.inr fun e he => List.mem_append_left _ he)
          · rcases ih (if isLink (get before x.path) then x.path :: links else links) _ rfl l hl ha with ⟨q, hq, hb⟩ | ⟨e, he, h1, h2⟩ | h
            · split at hq
              · next hlink =>
                rcases List.mem_cons.mp hq with rfl | hq
                · refine .inr (.inl ⟨(x.path, get before x.path), List.mem_append_left _ ?_, hlink, hb⟩)
                  have : wholeTree before dirs x = false := by
                    unfold wholeTree; cases hg : get before x.path <;> simp_all [isLink, Node.isDir]
                  simp [saveLine, this]
                · exact .inl ⟨q, hq, hb⟩
              · exact .inl ⟨q, hq, hb⟩
            · exact .inr (.inl ⟨e, List.mem_append_right _ he, h1, h2⟩)
            · exact .inr (.inr fun e he => List.mem_append_right _ (h e he))

/-- What is saved is what was there. -/
theorem saved_as_it_was (before : Home) (dirs : List Path) : ∀ ls links saved,
    record before dirs links ls = saved → ∀ e ∈ saved, e.2 = get before e.1 := by
  intro ls
  induction ls with
  | nil => intro links saved h e he; simp only [record] at h; subst h; cases he
  | cons x ls ih =>
    intro links saved h e he
    unfold record at h
    split at h
    · exact ih _ _ h e he
    · split at h
      · exact ih _ _ h e he
      · · subst h
          rcases List.mem_append.mp he with he | he
          · unfold saveLine at he
            split at he
            · obtain ⟨y, _, rfl⟩ := List.mem_map.mp he; rfl
            · simp only [List.mem_singleton] at he; subst he; rfl
          · exact ih _ _ rfl e he

/-- **Saving takes at most one step for each line and each path there is**:
twice as many changes are twice the work, however the home is nested. -/
theorem record_steps (before : Home) (dirs : List Path) : ∀ ls links,
    (record before dirs links ls).length ≤ ls.length * (before.length + 1) := by
  intro ls
  induction ls with
  | nil => intro links; simp [record]
  | cons x ls ih =>
    intro links
    have step : (saveLine before dirs x).length ≤ before.length + 1 := by
      unfold saveLine
      split
      · simp only [List.length_map]; exact Nat.le_succ_of_le (List.length_filter_le _ _)
      · simp
    have grow : ls.length * (before.length + 1) ≤ (x :: ls).length * (before.length + 1) :=
      Nat.mul_le_mul_right _ (by simp)
    unfold record
    split
    · exact Nat.le_trans (ih links) grow
    · split
      · exact Nat.le_trans (ih links) grow
      · rw [List.length_append]
        refine Nat.le_trans (Nat.add_le_add step (ih _)) ?_
        simp only [List.length_cons, Nat.succ_mul]; omega

/-- `get` finds what the list holds. -/
theorem get_mem {h : Home} {p : Path} (hp : get h p ≠ .absent) : ∃ e ∈ h, e.1 = p := by
  unfold Dotfiles.Rollback.get at hp
  cases hf : h.find? (·.1 = p) with
  | none => simp [hf] at hp
  | some e => exact ⟨e, List.mem_of_find?_eq_some hf, by simpa using List.find?_some hf⟩

/-- **The saved list misses nothing that the apply changes.** Each changed
path is in it as it was, or lies below a file or symlink that is: when that
goes back, nothing is left below it. -/
theorem every_change_is_saved (before after : Home) (dirs : List Path) (ls : List Line) (saved : Home)
    (hr : record before dirs [] ls = saved) (ho : Honest before after dirs ls)
    (ha : Tree after) (p : Path) (hp : get before p ≠ get after p) :
    (p, get before p) ∈ saved ∨
      ∃ e ∈ saved, below e.1 p = true ∧ e.2 ≠ .absent ∧ e.2.isDir = false := by
  obtain ⟨l, hl, hact, hcase⟩ := ho.named p hp
  have link_case : ∀ e ∈ saved, isLink e.2 = true → below e.1 p = true →
      ∃ e ∈ saved, below e.1 p = true ∧ e.2 ≠ .absent ∧ e.2.isDir = false := fun e he h1 h2 =>
    ⟨e, he, h2, by intro x; simp [x, isLink] at h1, by cases hn : e.2 <;> simp_all [isLink, Node.isDir]⟩
  rcases record_covers before dirs ls [] saved hr l hl hact with ⟨q, hq, _⟩ | ⟨e, he, h1, h2⟩ | hs
  · cases hq
  · refine .inr (link_case e he h1 ?_)
    rcases hcase with rfl | ⟨hlow, _⟩
    · exact h2
    · exact below_trans h2 hlow
  · by_cases ht : wholeTree before dirs l = true
    · have goneDir := ho.gone l hl ht
      -- The whole tree is saved, so what was there is in the list.
      have inTree : l.path.isPrefixOf p = true → get before p ≠ .absent → (p, get before p) ∈ saved := by
        intro hpre hne
        obtain ⟨e, he, rfl⟩ := get_mem hne
        exact hs _ (by simp only [saveLine, ht, ite_true]; exact List.mem_map.mpr ⟨e, by simp [he, hpre], rfl⟩)
      rcases hcase with rfl | ⟨hlow, _, _⟩
      · refine .inl (inTree (by simp) ?_)
        intro h; simp [wholeTree, h, Node.isDir] at ht
      · have hpre : l.path.isPrefixOf p = true := by
          simp only [below, Bool.and_eq_true] at hlow; exact hlow.1
        refine .inl (inTree hpre fun h => ?_)
        have : get after p ≠ .absent := fun h' => hp (h.trans h'.symm)
        have := ha _ _ hlow this
        simp [goneDir] at this
    · have hmem : (l.path, get before l.path) ∈ saved := hs _ (by simp [saveLine, ht])
      rcases hcase with rfl | ⟨hlow, hne, hdir⟩
      · exact .inl hmem
      · refine .inr ⟨_, hmem, hlow, hne, ?_⟩
        cases hd : (get before l.path).isDir with
        | false => rfl
        | true => exact absurd (hdir hd) ht

/-- **A rollback that reports success undoes the whole apply**: every path the
apply changed is as it was before, but for a directory the apply made that
holds something else by now. `later` is the home when the rollback runs,
whatever happened to it since. -/
theorem a_rollback_undoes_the_apply (before after later : Home) (dirs : List Path) (ls : List Line) (saved : Home)
    (hr : record before dirs [] ls = saved) (ho : Honest before after dirs ls) (hb : Tree before)
    (ha : Tree after) (hl : Tree (rollback saved later).1) (hs : (rollback saved later).2 = true)
    (p : Path) (hp : get before p ≠ get after p) :
    get (rollback saved later).1 p = get before p ∨
      (get before p = .absent ∧ (get (rollback saved later).1 p).isDir = true) := by
  have back := success_means_restored saved later hs
  rcases every_change_is_saved before after dirs ls saved hr ho ha p hp with h | ⟨e, he, hlow, hne, hnd⟩
  · exact back _ h
  · have restored : get (rollback saved later).1 e.1 = e.2 := by
      rcases back e he with h | ⟨h, _⟩
      · exact h
      · exact absurd h hne
    have now : get (rollback saved later).1 p = .absent := by
      refine Classical.byContradiction fun h => ?_
      have := hl _ _ hlow h
      rw [restored, hnd] at this; cases this
    have was : get before p = .absent := by
      refine Classical.byContradiction fun h => ?_
      have := hb _ _ hlow h
      rw [← saved_as_it_was before dirs ls [] saved hr e he, hnd] at this; cases this
    exact .inl (now.trans was.symm)

/-- **A status that is not understood stops the apply.** Nothing is saved, and
nothing is applied, when a line has other letters, no path, or one that is not
below the home folder. -/
theorem an_odd_line_is_a_refusal (before : Home) (dirs : List Path) (status : List String) (l : String)
    (hl : l ∈ status) (hn : l ≠ "") (ho : parse l.toList = none) : capture before dirs status = none := by
  have : parseAll status = none := by
    unfold parseAll
    have hm : l ∈ status.filter (· ≠ "") := by simp [hl, hn]
    generalize status.filter (· ≠ "") = xs at hm
    induction xs with
    | nil => cases hm
    | cons x xs ih =>
      rcases List.mem_cons.mp hm with rfl | hm
      · simp [List.mapM_cons, ho]
      · cases hx : parse x.toList <;> simp [List.mapM_cons, hx, ih hm]
  simp [capture, this]

end Dotfiles.Capture
