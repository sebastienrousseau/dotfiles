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
takes the place of it, of the folder it is in, or of the file above. `disk`:
the name as the disk sees it, the same for `A` and `a` on a Mac. -/
def replaced (disk : String → String) (theirs : List Path) (p : Path) : Bool :=
  theirs.any fun t => t.map disk = p.map disk || below (t.map disk) (p.map disk) || below (p.map disk) (t.map disk)

/-- `key`: the names as they are compared, up to the first that cannot be
(`fold` has no answer for it), which could be any name. -/
def key (fold : String → Option String) : Path → Path
  | [] => []
  | x :: xs => match fold x with
    | none => []
    | some y => y :: key fold xs

/-- A path and the folders it is in, the top one, `[]`, too. -/
def ups : Path → List Path
  | [] => [[]]
  | x :: xs => [] :: (ups xs).map (x :: ·)

def folders (p : Path) : List Path := (ups p).filter (· ≠ p)

/-- `first_clash`: each path is looked up among the folders of REF, and it and
the folders it is in among its files. -/
def clash (fold : String → Option String) (theirs : List Path) (p : Path) : Bool :=
  let files := theirs.map (key fold)
  (files.flatMap folders).contains (key fold p) || (ups (key fold p)).any files.contains

/-- `fold` tells names apart no better than the disk does: two it takes for
different are different there. -/
def Careful (disk : String → String) (fold : String → Option String) : Prop :=
  ∀ a b x y, fold a = some x → fold b = some y → disk a = disk b → x = y

/-- For these names it always has an answer, and the disk's own. -/
def Exact (disk : String → String) (fold : String → Option String) (names : List String) : Prop :=
  ∀ a ∈ names, ∃ x, fold a = some x ∧ ∀ b ∈ names, fold b = some x → disk a = disk b

/-- A disk on which `A` and `a` are two names. -/
def exactly (s : String) : Option String := some s

def plain (c : Char) : Bool := 32 ≤ c.toNat && c.toNat < 127

/-- `any-case`: small letters, for a name in plain ASCII. -/
def anyCase (s : String) : Option String := if s.toList.all plain then some (String.ofList (s.toList.map Char.toLower)) else none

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
def keep (fold : String → Option String) (r : Repo) : Verdict :=
  if !r.answers then .noAnswer
  else match (onlyHere r).find? (clash fold r.theirs) with
    | some p => .inTheWay p
    | none => if r.saves then .go ((r.files.filter (·.kind = .changed)).map (·.path)) else .unsaved

theorem mem_ups {p q : Path} : q ∈ ups p ↔ q <+: p := by
  induction p generalizing q with
  | nil => simp [ups]
  | cons x xs ih =>
    cases q with
    | nil => simp [ups]
    | cons y ys =>
      simp only [ups, List.mem_cons, List.mem_map, List.cons.injEq, List.cons_prefix_cons, reduceCtorEq, false_or]
      constructor
      · rintro ⟨z, hz, rfl, rfl⟩; exact ⟨rfl, ih.mp hz⟩
      · rintro ⟨rfl, h⟩; exact ⟨ys, ih.mpr h, rfl, rfl⟩

/-- The two look-ups find each file of REF at, above or below the path. -/
theorem clash_iff (fold : String → Option String) (theirs : List Path) (p : Path) :
    clash fold theirs p = true ↔ ∃ t ∈ theirs, key fold t <+: key fold p ∨ key fold p <+: key fold t := by
  simp only [clash, folders, Bool.or_eq_true, List.contains_iff_mem, List.mem_flatMap, List.mem_filter, List.mem_map,
    List.any_eq_true, mem_ups, decide_eq_true_eq]
  constructor
  · rintro (⟨_, ⟨t, h, rfl⟩, h1, _⟩ | ⟨_, h1, t, h, rfl⟩)
    · exact ⟨t, h, .inr h1⟩
    · exact ⟨t, h, .inl h1⟩
  · rintro ⟨t, h, h1 | h1⟩
    · exact .inr ⟨_, h1, t, h, rfl⟩
    · by_cases e : key fold p = key fold t
      · exact .inr ⟨_, List.prefix_refl _, t, h, e.symm⟩
      · exact .inl ⟨_, ⟨t, h, rfl⟩, h1, e⟩

theorem replaced_iff (disk : String → String) (theirs : List Path) (p : Path) :
    replaced disk theirs p = true ↔ ∃ t ∈ theirs, t.map disk <+: p.map disk ∨ p.map disk <+: t.map disk := by
  simp only [replaced, below, List.any_eq_true, Bool.or_eq_true, Bool.and_eq_true, decide_eq_true_eq, List.isPrefixOf_iff_prefix]
  constructor
  · rintro ⟨t, h, (e | h1) | h1⟩
    · exact ⟨t, h, .inl (e ▸ List.prefix_refl _)⟩
    · exact ⟨t, h, .inl h1.1⟩
    · exact ⟨t, h, .inr h1.1⟩
  · rintro ⟨t, h, h1⟩
    by_cases e : t.map disk = p.map disk
    · exact ⟨t, h, .inl (.inl e)⟩
    · rcases h1 with h1 | h1
      · exact ⟨t, h, .inl (.inr ⟨h1, e⟩)⟩
      · exact ⟨t, h, .inr ⟨h1, fun q => e q.symm⟩⟩

theorem key_prefix (disk : String → String) (fold : String → Option String) (hc : Careful disk fold) (a b : Path)
    (h : a.map disk <+: b.map disk) : key fold a <+: key fold b ∨ key fold b <+: key fold a := by
  induction a generalizing b with
  | nil => exact .inl List.nil_prefix
  | cons x xs ih =>
    cases b with
    | nil => simp at h
    | cons y ys =>
      simp only [List.map_cons, List.cons_prefix_cons] at h
      cases hx : fold x with
      | none => exact .inl (by simp [key, hx])
      | some u =>
        cases hy : fold y with
        | none => exact .inr (by simp [key, hy])
        | some v =>
          have := hc x y u v hx hy h.1
          subst this
          simpa [key, hx, hy, List.cons_prefix_cons] using ih ys h.2

/-- **No loss is missed**, on any disk: what git would replace is a clash, for
names that cannot be compared too. -/
theorem no_loss_is_missed (disk : String → String) (fold : String → Option String) (hc : Careful disk fold)
    (theirs : List Path) (p : Path) (h : replaced disk theirs p = true) : clash fold theirs p = true := by
  obtain ⟨t, ht, h⟩ := (replaced_iff disk theirs p).mp h
  refine (clash_iff fold theirs p).mpr ⟨t, ht, ?_⟩
  rcases h with h | h
  · exact key_prefix disk fold hc t p h
  · exact (key_prefix disk fold hc p t h).symm

theorem prefix_key (disk : String → String) (fold : String → Option String) (names : List String)
    (he : Exact disk fold names) (a b : Path) (ha : ∀ x ∈ a, x ∈ names) (hb : ∀ x ∈ b, x ∈ names)
    (h : key fold a <+: key fold b) : a.map disk <+: b.map disk := by
  induction a generalizing b with
  | nil => exact List.nil_prefix
  | cons x xs ih =>
    obtain ⟨u, hx, hu⟩ := he x (ha x (List.mem_cons_self ..))
    cases b with
    | nil => simp [key, hx] at h
    | cons y ys =>
      obtain ⟨v, hy, _⟩ := he y (hb y (List.mem_cons_self ..))
      simp only [key, hx, hy, List.cons_prefix_cons] at h
      obtain ⟨rfl, h⟩ := h
      simp only [List.map_cons, List.cons_prefix_cons]
      exact ⟨hu y (hb y (List.mem_cons_self ..)) hy,
        ih ys (fun z hz => ha z (List.mem_cons_of_mem _ hz)) (fun z hz => hb z (List.mem_cons_of_mem _ hz)) h⟩

/-- The two ways to compare are careful on the disk they are for. -/
theorem exactly_is_careful : Careful id exactly := by
  intro a b x y ha hb h
  cases ha; cases hb; exact h

/-- `disk` may take more names for one than small and capital letters, as a Mac
does with accents, so long as plain ASCII names are one only for their case. -/
theorem any_case_is_careful (disk : String → String)
    (h : ∀ a b, a.toList.all plain = true → b.toList.all plain = true → disk a = disk b →
      a.toList.map Char.toLower = b.toList.map Char.toLower) : Careful disk anyCase := by
  intro a b x y ha hb hd
  unfold anyCase at ha hb
  split at ha
  · next pa =>
    split at hb
    · next pb => cases ha; cases hb; rw [h a b pa pb hd]
    · cases hb
  · cases ha

/-- Names in plain ASCII are all told apart, or not, as that disk does. -/
theorem any_case_is_exact (disk : String → String) (names : List String) (hp : ∀ a ∈ names, a.toList.all plain = true)
    (h : ∀ a ∈ names, ∀ b ∈ names, a.toList.map Char.toLower = b.toList.map Char.toLower → disk a = disk b) :
    Exact disk anyCase names := by
  intro a ha
  refine ⟨_, by unfold anyCase; rw [ite_eq_left]; exact hp a ha, fun b hb he => h a ha b hb ?_⟩
  unfold anyCase at he
  rw [ite_eq_left (hp b hb)] at he
  exact (String.ofList_injective (Option.some.inj he)).symm

/-- **Nothing of yours is lost.** When the restore goes on, a file with work
that is not committed is in the stash, or git leaves it alone. -/
theorem nothing_of_yours_is_lost (disk : String → String) (fold : String → Option String) (hc : Careful disk fold)
    (r : Repo) (stash : List Path) (h : keep fold r = .go stash) (f : File) (hm : f ∈ r.files)
    (hk : f.kind = .changed ∨ f.kind = .untracked ∨ f.kind = .hidden) :
    f.path ∈ stash ∨ replaced disk r.theirs f.path = false := by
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
          have hn := List.find?_eq_none.mp hnone _ mem
          cases hr : replaced disk r.theirs f.path with
          | false => rfl
          | true => exact absurd (no_loss_is_missed disk fold hc _ _ hr) hn
      · cases h

/-- **It refuses only for a reason**: the file it names is only here, and, when
the names could all be compared, git would have replaced it. -/
theorem a_refusal_names_a_loss (disk : String → String) (fold : String → Option String) (names : List String)
    (he : Exact disk fold names) (r : Repo) (p : Path) (h : keep fold r = .inTheWay p)
    (ht : ∀ t ∈ r.theirs, ∀ x ∈ t, x ∈ names) :
    (∃ f ∈ r.files, f.path = p ∧ (f.kind = .untracked ∨ f.kind = .hidden)) ∧
      ((∀ x ∈ p, x ∈ names) → replaced disk r.theirs p = true) := by
  unfold keep at h
  split at h
  · cases h
  · split at h
    · next q hq =>
      cases h
      obtain ⟨f, hm, rfl⟩ := List.mem_map.mp (List.mem_of_find?_eq_some hq)
      refine ⟨⟨f, ?_⟩, fun hp => ?_⟩
      · rcases List.mem_append.mp hm with h | h <;> simp_all
      · obtain ⟨t, h, h1⟩ := (clash_iff fold r.theirs f.path).mp (List.find?_some hq)
        refine (replaced_iff disk r.theirs f.path).mpr ⟨t, h, ?_⟩
        rcases h1 with h1 | h1
        · exact .inl (prefix_key disk fold names he t f.path (ht t h) hp h1)
        · exact .inr (prefix_key disk fold names he f.path t hp (ht t h) h1)
    · split at h <;> cases h

/-- **No answer restores nothing**, and neither does a change that cannot be
saved. -/
theorem no_answer_restores_nothing (fold : String → Option String) (r : Repo) (h : r.answers = false ∨ r.saves = false)
    (stash : List Path) : keep fold r ≠ .go stash := by
  unfold keep
  rcases h with h | h
  · simp [h]
  · split
    · simp
    · split
      · simp
      · simp [h]

end Dotfiles.Restore
