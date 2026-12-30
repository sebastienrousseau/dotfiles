/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What uninstalling deletes

`local_work` and `is_as_applied` of `scripts/uninstall.sh`: whether a checkout
holds work that may be nowhere else, and whether a command is as dot wrote it.
The commits something holds are all those below it. That a remote-tracking
branch, and a release the maintainer signed, are at the remote is taken from
git and from the signature.
-/

namespace Dotfiles.Uninstall

abbrev Commit := Nat

/-- What keeps commits in a repository. `tag` is every tag but a release that
the maintainer signed, whatever its name. -/
inductive Holder | remote | release | branch | head | tag | reflog | stash
  deriving DecidableEq, Repr

structure Ref where
  holder : Holder
  commits : List Commit
  deriving DecidableEq, Repr

/-- A file, against the commit that is checked out. `leftover`: ignored, and
of a kind that dot or the system makes. `unwatched`: git was told not to
compare it. -/
inductive File | same | changed | new | ignored | leftover | unwatched
  deriving DecidableEq, Repr

structure Repo where
  refs : List Ref
  files : List File
  /-- For each linked worktree, whether its folder is still there. -/
  worktrees : List Bool
  /-- git can read it. -/
  answers : Bool
  deriving DecidableEq, Repr

/-- `inner`: every other repository in the folder, at any depth: a submodule,
also one that was switched off, one inside a submodule, or a clone. -/
inductive Folder
  | absent | link | empty | noGit
  | repo (r : Repo) (inner : List Repo)
  deriving DecidableEq, Repr

/-- What the command names as found. -/
inductive Reason | noGit | noAnswer | files | ignored | unwatched | commits | reflog | stashes | worktree
  deriving DecidableEq, Repr

def upstream (r : Ref) : Bool := r.holder = .remote || r.holder = .release

/-- The commits that are at the remote. -/
def atRemote (refs : List Ref) : List Commit := (refs.filter upstream).flatMap (·.commits)

/-- The commits of these refs that are not in `known`. -/
def beyond (known : List Commit) (refs : List Ref) : List Commit :=
  (refs.flatMap (·.commits)).filter fun c => c ∉ known

def when (b : Bool) (r : Reason) : List Reason := if b then [r] else []

/-- `local_work` of a repository. -/
def repoWork (r : Repo) : List Reason :=
  if !r.answers then [.noAnswer]
  else
    let known := atRemote r.refs
    let reflog := r.refs.filter (·.holder = .reflog)
    let others := r.refs.filter (·.holder ≠ .reflog)
    when (r.files.any fun f => f = .changed || f = .new) .files ++
    when (r.files.any (· = .ignored)) .ignored ++
    when (r.files.any (· = .unwatched)) .unwatched ++
    when (!(beyond known (others.filter (·.holder ≠ .stash))).isEmpty) .commits ++
    when (!(beyond (known ++ others.flatMap (·.commits)) reflog).isEmpty) .reflog ++
    when (r.refs.any (·.holder = .stash)) .stashes ++
    when (r.worktrees.any id) .worktree

/-- `local_work` -/
def localWork : Folder → List Reason
  | .absent | .link | .empty => []
  | .noGit => [.noGit]
  | .repo r inner => repoWork r ++ inner.flatMap repoWork

/-- `remove_source`: the folder (for a link: the link alone) is deleted only
when nothing was found. -/
def deleted (f : Folder) : Bool := (localWork f).isEmpty

theorem when_nil (b : Bool) (r : Reason) : when b r = [] ↔ b = false := by cases b <;> simp [when]

theorem mem_atRemote (refs : List Ref) (c : Commit) :
    c ∈ atRemote refs ↔ ∃ r ∈ refs, upstream r = true ∧ c ∈ r.commits := by
  simp [atRemote, and_assoc]

theorem beyond_nil (known : List Commit) (refs : List Ref) :
    beyond known refs = [] ↔ ∀ r ∈ refs, ∀ c ∈ r.commits, c ∈ known := by
  simp only [beyond, List.filter_eq_nil_iff, List.mem_flatMap, decide_eq_true_eq, Decidable.not_not]
  exact ⟨fun h r hr c hc => h c ⟨r, hr, hc⟩, fun h c ⟨r, hr, hc⟩ => h r hr c hc⟩

/-- What it takes for a repository to hold nothing of the user's: git could
read it, every commit that anything in it still holds (a branch, a tag, a
detached HEAD, the reflog) is at the remote, there is no stash, no file is
changed, new, ignored or hidden from git, and no worktree needs it. -/
def HoldsNothing (r : Repo) : Prop :=
  r.answers = true ∧ (∀ ref ∈ r.refs, ref.holder ≠ .stash ∧ ∀ c ∈ ref.commits, c ∈ atRemote r.refs) ∧
    (∀ f ∈ r.files, f = .same ∨ f = .leftover) ∧ ∀ w ∈ r.worktrees, w = false

theorem repoWork_nil (r : Repo) : repoWork r = [] ↔ HoldsNothing r := by
  unfold HoldsNothing repoWork
  cases ha : r.answers with
  | false => simp
  | true =>
    simp only [Bool.not_true, Bool.false_eq_true, ite_false, List.isEmpty_iff, List.append_eq_nil_iff, when_nil,
      Bool.not_eq_false', beyond_nil, true_and]
    constructor
    · rintro ⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩
      have hs : ∀ ref ∈ r.refs, ref.holder ≠ .stash := by simpa using h6
      have ho : ∀ ref ∈ r.refs, ref.holder ≠ .reflog → ∀ c ∈ ref.commits, c ∈ atRemote r.refs := fun ref hr hn =>
        h4 ref (by simp [hr, hn, hs ref hr])
      refine ⟨fun ref hr => ⟨hs ref hr, fun c hc => ?_⟩, fun f hf => ?_, by simpa using h7⟩
      · by_cases hl : ref.holder = .reflog
        · rcases List.mem_append.mp (h5 ref (by simp [hr, hl]) c hc) with h | h
          · exact h
          · obtain ⟨o, hm, hc'⟩ := List.mem_flatMap.mp h
            obtain ⟨hm, hn⟩ := List.mem_filter.mp hm
            exact ho o hm (by simpa using hn) c hc'
        · exact ho ref hr hl c hc
      · simp only [List.any_eq_false] at h1 h2 h3
        have a := h1 f hf; have b := h2 f hf; have d := h3 f hf
        cases f <;> simp_all
    · rintro ⟨hr, hf, hw⟩
      refine ⟨⟨⟨⟨⟨⟨?_, ?_⟩, ?_⟩, ?_⟩, ?_⟩, ?_⟩, by simpa using hw⟩
      · simp only [List.any_eq_false]; intro f h; rcases hf f h with rfl | rfl <;> simp
      · simp only [List.any_eq_false]; intro f h; rcases hf f h with rfl | rfl <;> simp
      · simp only [List.any_eq_false]; intro f h; rcases hf f h with rfl | rfl <;> simp
      · intro ref h c hc; exact (hr ref (List.mem_filter.mp (List.mem_filter.mp h).1).1).2 c hc
      · intro ref h c hc; exact List.mem_append_left _ ((hr ref (List.mem_filter.mp h).1).2 c hc)
      · simp only [List.any_eq_false]; intro ref h; simpa using (hr ref h).1

/-- **Exactly what holds nothing of the user's is deleted.** A checkout goes
only when that is so of itself and of every repository inside it, at any
depth. And a checkout of which all that is true does go. -/
theorem only_what_is_at_the_remote_is_deleted (r : Repo) (inner : List Repo) :
    deleted (.repo r inner) = true ↔ HoldsNothing r ∧ ∀ i ∈ inner, HoldsNothing i := by
  simp [deleted, localWork, repoWork_nil]

/-- **Nothing the user adds makes a checkout look deletable.** Whatever is
kept stays kept when a branch, a tag of any name, a stash or an entry of the
reflog is added, with whatever commits: only the remote, or a release that
the maintainer signed, can say that something is not only here. -/
theorem your_own_refs_never_hide_work (r : Repo) (inner : List Repo) (ref : Ref) (h : upstream ref = false)
    (hd : deleted (.repo { r with refs := ref :: r.refs } inner) = true) : deleted (.repo r inner) = true := by
  rw [only_what_is_at_the_remote_is_deleted] at hd ⊢
  obtain ⟨⟨ha, hr, hf, hw⟩, hi⟩ := hd
  refine ⟨⟨ha, fun x hx => ?_, hf, hw⟩, hi⟩
  have same : atRemote (ref :: r.refs) = atRemote r.refs := by simp [atRemote, h]
  have := hr x (List.mem_cons_of_mem _ hx)
  exact ⟨this.1, fun c hc => same ▸ this.2 c hc⟩

/-- **Work in a submodule keeps the whole checkout**, whatever the checkout
itself says and wherever the submodule is. -/
theorem work_inside_keeps_the_folder (r i : Repo) (inner : List Repo) (hi : i ∈ inner) (h : repoWork i ≠ []) :
    deleted (.repo r inner) = false := by
  rw [Bool.eq_false_iff, Ne, only_what_is_at_the_remote_is_deleted]
  exact fun hd => h ((repoWork_nil i).mpr (hd.2 i hi))

/-- **No answer keeps the folder**: one that git cannot read, itself or a
repository inside it, or that is no git checkout at all, is never deleted. -/
theorem no_answer_deletes_nothing (r : Repo) (inner : List Repo) (h : ∃ x ∈ r :: inner, x.answers = false) :
    deleted (.repo r inner) = false ∧ deleted .noGit = false := by
  refine ⟨?_, by simp [deleted, localWork]⟩
  rw [Bool.eq_false_iff, Ne, only_what_is_at_the_remote_is_deleted]
  rintro ⟨hr, hi⟩
  obtain ⟨x, hx, ha⟩ := h
  rcases List.mem_cons.mp hx with rfl | hm
  · simp [HoldsNothing, ha] at hr
  · have := hi x hm; simp [HoldsNothing, ha] at this

/-! ## The commands -/

/-- What is at the place of a command, with the digest of a file. -/
inductive Place | absent | link | file (digest : Nat)
  deriving DecidableEq, Repr

/-- `is_as_applied`: `written` is the digest chezmoi noted when it wrote the
file, or nothing when it did not, or cannot say. -/
def commandDeleted (written : Option Nat) : Place → Bool
  | .file d => written = some d
  | _ => false

/-- **A command goes only when it is, to the byte, what dot wrote there.** An
edited one, one of the user's own of that name, a link, and one nothing is
known of all stay. -/
theorem only_what_dot_wrote_is_deleted (written : Option Nat) (p : Place) :
    commandDeleted written p = true ↔ ∃ d, p = .file d ∧ written = some d := by
  cases p <;> simp [commandDeleted]

end Dotfiles.Uninstall
