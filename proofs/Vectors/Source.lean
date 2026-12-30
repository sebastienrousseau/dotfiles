/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Source
import Vectors.Shared

/-! ## Updates of a small repository, signed by whom and going where -/

namespace SourceVectors
open Dotfiles.Source Vectors

/-- The commits: 3 merges 2 and 6, 4 is the newest, 7 has nothing to do with
them. -/
def ancestors : Commit → List Commit
  | 1 => [1]
  | 2 => [1, 2]
  | 6 => [1, 6]
  | 3 => [1, 2, 6, 3]
  | 4 => [1, 2, 6, 3, 4]
  | c => [c]

def history : History := fun a b => a ∈ ancestors b

def signers : List (String × Signer) :=
  [("maintainer", .maintainer), ("github", .github), ("newkey", .unchecked), ("unsigned", .nobody),
   ("stranger", .nobody), ("forged", .nobody)]

def showOrigin : Origin → String
  | .ours => "ours"
  | .other => "other"
  | .unknown => "unknown"

def showAsked : Asked → String
  | .no => "no"
  | .unreadable => "unreadable"
  | .signed | .unsigned => "stranger"

def showRelease : Option Release → String
  | none => "-"
  | some r => s!"{r.commit}:{if r.signed then "signed" else "unsigned"}"

/-- Where the remote-tracking branch and the files are. -/
def places : List (Commit × Commit) := [(3, 3), (3, 2), (3, 1), (3, 6), (2, 2), (4, 3)]

def releases : List (Option Release) :=
  [none, some ⟨2, true⟩, some ⟨2, false⟩, some ⟨6, true⟩, some ⟨3, true⟩, some ⟨4, true⟩, some ⟨7, true⟩]

/-- The facts, the name of the tip's signer and the checkout: what the
checkout is afterwards. -/
def row (i : Facts) (who : String) (tip : Commit) (at_ : Commit × Commit) : List String :=
  let c : Checkout := ⟨at_.1, at_.2, at_.2⟩
  [flag i.insecure, showOrigin i.origin, showAsked i.asked, flag i.installer, who, showRelease i.release,
   s!"{at_.1}", s!"{at_.2}", s!"{tip}",
   match update history i tip c with
   | some d => s!"{d.tracking} {d.head}"
   | none => "refused"]

def ours : Facts := ⟨false, .ours, .no, true, .maintainer, none⟩

def signed : Rows := signers.flatMap fun (who, s) => places.map fun p => row { ours with signer := s } who 4 p

def fallbacks : Rows := releases.flatMap fun r => places.map fun p =>
  row { ours with signer := .unchecked, release := r } "newkey" 4 p

/-- Tips that are older than what is there, or unrelated. -/
def back : Rows := [1, 2, 6, 7].flatMap fun t => [(3, 3), (3, 2)].map fun p => row ours "maintainer" t p

def noInstaller : Rows := signers.map fun (who, s) => row { ours with signer := s, installer := false } who 4 (3, 3)

def insecure : Rows := [Origin.ours, .other, .unknown].flatMap fun o => signers.flatMap fun (who, s) =>
  [true, false].map fun k => row ⟨true, o, .no, k, s, none⟩ who 4 (3, 2)

def insecureBack : Rows := [2, 7].map fun t => row { ours with insecure := true } "maintainer" t (3, 3)

/-- A remote of someone else, whose owner may have asked for the stranger's key. -/
def others : Rows := signers.flatMap fun (who, s) =>
  [Asked.no, .unreadable, if who = "stranger" then .signed else .unsigned].flatMap fun a => [true, false].map fun k =>
    row ⟨false, .other, if k then a else (if a = .signed then .unsigned else a), k, s, none⟩ who 4 (3, 2)

def othersBack : Rows := [2, 7].map fun t => row { ours with origin := .other } "maintainer" t (3, 3)

def unknown : Rows := signers.map fun (who, s) => row { ours with origin := .unknown, signer := s } who 4 (3, 3)

def rows : Rows :=
  signed ++ fallbacks ++ back ++ noInstaller ++ insecure ++ insecureBack ++ others ++ othersBack ++ unknown

/-- Checkouts at release 9, with an older, the same or a newer one there. -/
def release : Rows := bools.flatMap fun i => [Origin.ours, .other, .unknown].flatMap fun o =>
  (if o = .other then [Asked.no, .unreadable, .unsigned] else [.no]).flatMap fun a => bools.flatMap fun k => bools.flatMap fun s =>
    [8, 9, 10].map fun n =>
      [flag i, showOrigin o, showAsked a, flag k, flag s, "9", s!"{n}",
       match updateRelease ⟨i, o, a, k, .nobody, none⟩ 9 n s with
       | some n => toString n
       | none => "refused"]

end SourceVectors
