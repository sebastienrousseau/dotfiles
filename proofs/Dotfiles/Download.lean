/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Nothing unverified is kept

`lib/dot/verified-download.sh` and the installer's own download of chezmoi
and clone of a release (`install.sh`). Every check is a yes or no that the
model is given; that a SHA-256 or a signature means what it should is
cryptography, and assumed.
-/

namespace Dotfiles.Download

/-- What is at the destination afterwards: what was there before, nothing, or
the new file. -/
inductive Left | before | nothing | new
  deriving DecidableEq, Repr

structure Result where
  status : Nat
  left : Left
  deriving DecidableEq, Repr

def refused : Result := ⟨2, .before⟩
def failed : Result := ⟨1, .nothing⟩
def kept : Result := ⟨0, .new⟩

/-- `size`: not empty, and not over the limit. -/
structure Script where
  https : Bool
  pinned : Bool
  fetched : Bool
  size : Bool
  digest : Bool
  isScript : Bool

/-- `download_verified_script` -/
def script (i : Script) : Result :=
  if !i.https then refused
  else if !i.pinned then refused
  else if !i.fetched then failed
  else if !i.size then failed
  else if !i.digest then failed
  else if !i.isScript then failed
  else kept

structure Asset where
  https : Bool
  plainName : Bool
  listFetched : Bool
  listSmall : Bool
  /-- How often the list names the asset. -/
  named : Nat
  fetched : Bool
  size : Bool
  digest : Bool

/-- `download_verified_asset` -/
def asset (i : Asset) : Result :=
  if !i.https then refused
  else if !i.plainName then refused
  else if !i.listFetched then failed
  else if !i.listSmall then failed
  else if i.named ≠ 1 then failed
  else if !i.fetched then failed
  else if !i.size then failed
  else if !i.digest then failed
  else kept

structure Signed where
  https : Bool
  fetched : Bool
  size : Bool
  /-- `DOTFILES_INSECURE=1` -/
  insecure : Bool
  cosign : Bool
  bundleFetched : Bool
  signature : Bool

/-- `download_verified_sigstore_asset` -/
def signed (i : Signed) : Result :=
  if !i.https then refused
  else if !i.fetched then failed
  else if !i.size then failed
  else if i.insecure then kept
  else if !i.cosign then failed
  else if !i.bundleFetched then failed
  else if !i.signature then failed
  else kept

/-- **A script is kept only when every check passed**: over HTTPS, pinned in
this repository, of the right size and digest, and a script. -/
theorem script_is_verified (i : Script) : (script i).left = .new ↔
    i.https ∧ i.pinned ∧ i.fetched ∧ i.size ∧ i.digest ∧ i.isScript := by
  obtain ⟨a, b, c, d, e, f⟩ := i
  cases a <;> cases b <;> cases c <;> cases d <;> cases e <;> cases f <;> decide

/-- **A release file is kept only when its release's list names it once, with
the digest it has.** -/
theorem asset_is_verified (i : Asset) : (asset i).left = .new ↔
    i.https ∧ i.plainName ∧ i.listFetched ∧ i.listSmall ∧ i.named = 1 ∧ i.fetched ∧ i.size ∧ i.digest := by
  obtain ⟨a, b, c, d, n, e, f, g⟩ := i
  by_cases hn : n = 1
  · subst hn; cases a <;> cases b <;> cases c <;> cases d <;> cases e <;> cases f <;> cases g <;> decide
  · cases a <;> cases b <;> cases c <;> cases d <;> simp [asset, refused, failed, hn]

/-- **A signed file is kept only with a good signature**, unless the user has
switched the check off by name. -/
theorem signed_is_verified (i : Signed) : (signed i).left = .new ↔
    i.https ∧ i.fetched ∧ i.size ∧ (i.insecure ∨ (i.cosign ∧ i.bundleFetched ∧ i.signature)) := by
  obtain ⟨a, b, c, d, e, f, g⟩ := i
  cases a <;> cases b <;> cases c <;> cases d <;> cases e <;> cases f <;> cases g <;> decide

/-- A caller that looks at the status is told the same thing. -/
theorem status_says_what_is_left (i : Script) (j : Asset) (k : Signed) :
    ((script i).status = 0 ↔ (script i).left = .new) ∧ ((asset j).status = 0 ↔ (asset j).left = .new) ∧
      ((signed k).status = 0 ↔ (signed k).left = .new) := by
  refine ⟨?_, ?_, ?_⟩
  · unfold script; repeat' split
    all_goals simp [refused, failed, kept]
  · unfold asset; repeat' split
    all_goals simp [refused, failed, kept]
  · unfold signed; repeat' split
    all_goals simp [refused, failed, kept]

/-! ## The installer -/

/-- `_chezmoi_fetch_install`, after `chezmoi_release_sha256` found a pin.
`listAgrees`: the release's own list, when it can be had, names this digest
or does not name the file. -/
structure Bootstrap where
  pinned : Bool
  fetched : Bool
  listFetched : Bool
  listAgrees : Bool
  digest : Bool
  unpacked : Bool

/-- Whether the chezmoi in the archive gets installed. -/
def bootstrap (i : Bootstrap) : Bool :=
  i.pinned && i.fetched && (!i.listFetched || i.listAgrees) && i.digest && i.unpacked

/-- **The installer installs no chezmoi whose digest is not the reviewed
one**, whatever the release says of itself. -/
theorem bootstrap_is_verified (i : Bootstrap) (h : bootstrap i = true) : i.pinned ∧ i.digest := by
  simp only [bootstrap, Bool.and_eq_true] at h
  exact ⟨h.1.1.1.1, h.1.2⟩

/-- `clone_verified_source`: the tag's signature, that the tag calls itself
by the name asked for (an old release cannot stand in for a new one), and that
what was cloned is that tag's commit; `free`: nothing is in the way. -/
structure Clone where
  shallow : Bool
  full : Bool
  signature : Bool
  named : Bool
  sameCommit : Bool
  free : Bool

/-- Whether the source is put in place. -/
def clone (i : Clone) : Bool := (i.shallow || i.full) && i.signature && i.named && i.sameCommit && i.free

/-- **No source is used but the signed one of that name**, and none is overwritten. -/
theorem source_is_signed (i : Clone) (h : clone i = true) : i.signature ∧ i.named ∧ i.sameCommit ∧ i.free := by
  simp only [clone, Bool.and_eq_true] at h
  exact ⟨h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩

end Dotfiles.Download
