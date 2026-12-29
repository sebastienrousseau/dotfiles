/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Uninstall
import Vectors.Shared

/-! ## Checkouts with some of the user's work, and commands dot wrote or not -/

namespace UninstallVectors
open Dotfiles.Uninstall Vectors

/-- As `git clone` of a branch, and of a release's tag, leave it. Commit 1 is
at the remote. -/
def bases : List (String × Repo) :=
  [("branch", ⟨[⟨.remote, [1]⟩, ⟨.branch, [1]⟩, ⟨.head, [1]⟩, ⟨.reflog, [1]⟩], [.same], [], true⟩),
   ("release", ⟨[⟨.release, [1]⟩, ⟨.head, [1]⟩, ⟨.reflog, [1]⟩], [.same], [], true⟩)]

def refs (l : List Ref) (r : Repo) : Repo := { r with refs := r.refs ++ l }
def file (f : File) (r : Repo) : Repo := { r with files := f :: r.files }
def worktree (there : Bool) (r : Repo) : Repo := refs [⟨.head, [1]⟩] { r with worktrees := there :: r.worktrees }

/-- What does not matter, by itself. -/
def harmless : List (String × (Repo → Repo)) :=
  [("tag-on-remote", refs [⟨.tag, [1]⟩]),
   ("next-release", refs [⟨.release, [1, 2]⟩]),
   ("leftover", file .leftover),
   ("worktree-gone", fun r => { r with worktrees := false :: r.worktrees })]

def work : List (String × (Repo → Repo)) :=
  [("commit-on-a-branch", refs [⟨.branch, [1, 2]⟩]),
   ("commit-on-head", refs [⟨.head, [1, 2]⟩, ⟨.reflog, [1, 2]⟩]),
   ("own-release-tag", refs [⟨.tag, [1, 2]⟩]),
   ("strangers-release-tag", refs [⟨.tag, [1, 2]⟩]),
   ("release-by-another-name", refs [⟨.tag, [1, 2]⟩]),
   ("own-tag", refs [⟨.tag, [1, 2]⟩]),
   ("in-the-reflog", refs [⟨.reflog, [1, 2]⟩]),
   ("stash", refs [⟨.stash, [1, 3]⟩]),
   ("changed", file .changed),
   ("staged", file .changed),
   ("deleted", file .changed),
   ("new", file .new),
   ("ignored", file .ignored),
   ("env", file .ignored),
   ("assume-unchanged", file .unwatched),
   ("skip-worktree", file .unwatched),
   ("worktree", worktree true),
   ("worktree-by-relative-path", worktree true),
   ("unreadable", fun r => { r with answers := false })]

def show_ : Reason → String
  | .noGit => "no-git"
  | .noAnswer => "no-answer"
  | .files => "files"
  | .ignored => "ignored"
  | .unwatched => "unwatched"
  | .commits => "commits"
  | .reflog => "reflog"
  | .stashes => "stashes"
  | .worktree => "worktree"

/-- The base, what is added to it, what is found, and whether it goes. -/
def row (base : String) (things : List String) (f : Folder) : List String :=
  [base, " ".intercalate things, " ".intercalate ((localWork f).map show_), flag (deleted f)]

def pairs {α : Type} : List α → List (α × α)
  | [] => []
  | x :: xs => xs.map (x, ·) ++ pairs xs

/-- What `git status` of the checkout around a submodule says of it: changed
and new files, and another commit than the one that is noted. -/
def outside (thing : String) (r : Repo) : Repo :=
  if thing ∈ ["changed", "staged", "deleted", "new", "commit-on-head"] then file .changed r
  else if thing = "unreadable" then { r with answers := false }
  else r

/-- Things with files, which a submodule that is switched off does not have. -/
def needsFiles : List String :=
  ["leftover", "changed", "staged", "deleted", "new", "ignored", "env", "assume-unchanged", "skip-worktree"]

/-- One thing in a submodule, in one inside it, or in one that was then
switched off. `sub` and `deep` say whose reason it is. -/
def innerRows : Rows :=
  let clone : Repo := ⟨[⟨.remote, [1]⟩, ⟨.branch, [1]⟩, ⟨.head, [1]⟩, ⟨.reflog, [1]⟩], [.same], [], true⟩
  let found (l : List (String × Repo)) :=
    " ".intercalate (l.flatMap fun (n, r) => (repoWork r).map fun x => n ++ show_ x)
  let row (base thing : String) (top : Repo) (inner : List (String × Repo)) : List String :=
    [base, thing, found (("", top) :: inner), flag (deleted (.repo top (inner.map (·.2))))]
  let things := ("", id) :: (harmless ++ work)
  [row "not-cloned" "" clone []] ++
  (things.map fun (n, f) => row "submodule" n (outside n clone) [("deep:", clone), ("sub:", f clone)]) ++
  (things.map fun (n, f) =>
    row "nested" n (outside n clone) [("deep:", f clone), ("sub:", outside n clone)]) ++
  ((things.filter (·.1 ∉ needsFiles)).map fun (n, f) =>
    row "switched-off" n clone [("deep:", clone), ("sub:", f clone)])

def rows : Rows :=
  innerRows ++
  [row "absent" [] .absent, row "link" [] .link, row "empty" [] .empty, row "no-git" [] .noGit] ++
  bases.flatMap fun (b, r) =>
    [row b [] (.repo r [])] ++
    ((harmless ++ work).map fun (n, f) => row b [n] (.repo (f r) [])) ++
    ((pairs harmless ++ work.map fun w => (("next-release", refs [⟨.release, [1, 2]⟩]), w)).map
      fun ((n, f), (m, g)) => row b [n, m] (.repo (g (f r)) []))

/-- What chezmoi noted, what is there, and whether it goes. -/
def commands : Rows :=
  [none, some 1, some 2].flatMap fun w => [Place.absent, .link, .file 1, .file 2].map fun p =>
    [(w.map toString).getD "-",
     match p with
     | .absent => "absent"
     | .link => "link"
     | .file d => s!"file:{d}",
     flag (commandDeleted w p)]

end UninstallVectors
