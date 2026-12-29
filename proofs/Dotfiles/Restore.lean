/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What `dot doctor restore --git REF` replaces

`keep_local_changes` of `plugins/doctor/libexec/restore.sh`, before
`git checkout REF -- .` writes the files of REF over the source tree. What git
then does is `replaced`: the test does it with real git and compares.
-/

namespace Dotfiles.Restore

abbrev Path := List String

/-- What git knows of a file: as committed; the same, but marked as not to be
looked at; changed; deleted; not kept by git, ignored or not; or changed and
marked. -/
inductive Kind | committed | marked | changed | deleted | untracked | hidden
  deriving DecidableEq, Repr

structure File where
  kind : Kind
  path : Path
  deriving DecidableEq, Repr

structure Repo where
  files : List File
  /-- The files of REF. -/
  theirs : List Path
  /-- git can say what is there. -/
  answers : Bool
  /-- `git stash` can save the changes. -/
  saves : Bool

/-- `q` lies below `p`. -/
def below (p q : Path) : Bool := p.isPrefixOf q && p ≠ q

/-- What `git checkout REF -- .` does to a path, without a word: a file of REF
takes the place of it, of the folder it is in, or of the file above. -/
def replaced (theirs : List Path) (p : Path) : Bool := theirs.any fun t => t = p || below t p || below p t

/-- A path and the folders it is in. -/
def ups : Path → List Path
  | [] => []
  | x :: xs => [x] :: (ups xs).map (x :: ·)

def folders (p : Path) : List Path := (ups p).filter (· ≠ p)

/-- `first_clash`: each path is looked up among the folders of REF, and it and
the folders it is in among its files. -/
def clash (theirs : List Path) (p : Path) : Bool :=
  (theirs.flatMap folders).contains p || (ups p).any theirs.contains

/-- Only on this disk, and no stash takes them. -/
def onlyHere (r : Repo) : List Path :=
  ((r.files.filter (·.kind = .untracked)) ++ r.files.filter (·.kind = .hidden)).map (·.path)

inductive Verdict
  | noAnswer
  | inTheWay (p : Path)
  | unsaved
  /-- The changes that are in the stash. -/
  | go (stash : List Path)
  deriving DecidableEq, Repr

/-- `keep_local_changes` -/
def keep (r : Repo) : Verdict :=
  if !r.answers then .noAnswer
  else match (onlyHere r).find? (clash r.theirs) with
    | some p => .inTheWay p
    | none => if r.saves then .go ((r.files.filter (·.kind = .changed)).map (·.path)) else .unsaved

theorem mem_ups {p q : Path} : q ∈ ups p ↔ q ≠ [] ∧ q <+: p := by
  induction p generalizing q with
  | nil => simp only [ups, List.not_mem_nil, List.prefix_nil, false_iff]; exact fun h => h.1 h.2
  | cons x xs ih =>
    cases q with
    | nil => simp [ups]
    | cons y ys =>
      simp only [ups, List.mem_cons, List.mem_map, List.cons.injEq, List.cons_prefix_cons, ne_eq, reduceCtorEq,
        not_false_eq_true, true_and]
      constructor
      · rintro (⟨rfl, rfl⟩ | ⟨z, hz, rfl, rfl⟩)
        · exact ⟨rfl, List.nil_prefix⟩
        · exact ⟨rfl, (ih.mp hz).2⟩
      · rintro ⟨rfl, h⟩
        by_cases hy : ys = []
        · exact .inl ⟨rfl, hy⟩
        · exact .inr ⟨ys, ih.mpr ⟨hy, h⟩, rfl, rfl⟩

/-- The two look-ups find exactly what git would replace. -/
theorem clash_is_replaced (theirs : List Path) (p : Path) (hp : p ≠ []) (ht : [] ∉ theirs) :
    clash theirs p = replaced theirs p := by
  rw [Bool.eq_iff_iff]
  simp only [clash, folders, replaced, below, Bool.or_eq_true, List.contains_iff_mem, List.mem_flatMap, List.mem_filter,
    List.any_eq_true, mem_ups, decide_eq_true_eq, Bool.and_eq_true, List.isPrefixOf_iff_prefix]
  constructor
  · rintro (⟨t, h, ⟨_, h1⟩, h2⟩ | ⟨t, ⟨_, h1⟩, h⟩)
    · exact ⟨t, h, .inr ⟨h1, h2⟩⟩
    · by_cases e : t = p
      · exact ⟨t, h, .inl (.inl e)⟩
      · exact ⟨t, h, .inl (.inr ⟨h1, e⟩)⟩
  · rintro ⟨t, h, (rfl | ⟨h1, _⟩) | ⟨h1, h2⟩⟩
    · exact .inr ⟨t, ⟨hp, List.prefix_refl _⟩, h⟩
    · exact .inr ⟨t, ⟨fun e => ht (e ▸ h), h1⟩, h⟩
    · exact .inl ⟨t, h, ⟨hp, h1⟩, h2⟩

/-- **Nothing of yours is lost.** When the restore goes on, a file with work
that is not committed is in the stash, or git leaves it alone. -/
theorem nothing_of_yours_is_lost (r : Repo) (stash : List Path) (h : keep r = .go stash)
    (hf : ∀ f ∈ r.files, f.path ≠ []) (ht : [] ∉ r.theirs) (f : File) (hm : f ∈ r.files)
    (hk : f.kind = .changed ∨ f.kind = .untracked ∨ f.kind = .hidden) :
    f.path ∈ stash ∨ replaced r.theirs f.path = false := by
  unfold keep at h
  split at h
  · cases h
  · split at h
    · cases h
    · next hnone =>
      split at h
      · cases h
        rcases hk with hk | hk
        · exact .inl (List.mem_map.mpr ⟨f, List.mem_filter.mpr ⟨hm, by simp [hk]⟩, rfl⟩)
        · refine .inr ?_
          have mem : f.path ∈ onlyHere r := by
            refine List.mem_map.mpr ⟨f, ?_, rfl⟩
            rcases hk with hk | hk <;> simp [hm, hk]
          have := List.find?_eq_none.mp hnone _ mem
          rw [clash_is_replaced _ _ (hf f hm) ht] at this
          simpa using this
      · cases h

/-- **It refuses only for a reason**: the file it names is only here, and git
would have replaced it. -/
theorem a_refusal_names_a_loss (r : Repo) (p : Path) (h : keep r = .inTheWay p)
    (hf : ∀ f ∈ r.files, f.path ≠ []) (ht : [] ∉ r.theirs) :
    replaced r.theirs p = true ∧ ∃ f ∈ r.files, f.path = p ∧ (f.kind = .untracked ∨ f.kind = .hidden) := by
  unfold keep at h
  split at h
  · cases h
  · split at h
    · next q hq =>
      cases h
      obtain ⟨f, hm, rfl⟩ := List.mem_map.mp (List.mem_of_find?_eq_some hq)
      have hm' : f ∈ r.files ∧ (f.kind = .untracked ∨ f.kind = .hidden) := by
        rcases List.mem_append.mp hm with h | h <;> simp_all
      exact ⟨by rw [← clash_is_replaced _ _ (hf f hm'.1) ht]; exact List.find?_some hq, f, hm'.1, rfl, hm'.2⟩
    · split at h <;> cases h

/-- **No answer restores nothing**, and neither does a change that cannot be
saved. -/
theorem no_answer_restores_nothing (r : Repo) (h : r.answers = false ∨ r.saves = false) (stash : List Path) :
    keep r ≠ .go stash := by
  unfold keep
  rcases h with h | h
  · simp [h]
  · split
    · simp
    · split
      · simp
      · simp [h]

end Dotfiles.Restore
