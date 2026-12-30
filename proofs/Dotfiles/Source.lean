/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Which version an update takes

`_dot_accept`, `_dot_follow` and `_dot_moves` of `lib/dot/source-verify.sh`,
as `_dot_update_branch` and `_dot_update_release` use them. That a signature
means what it should is cryptography, and which commit comes before which is
git's answer: both are given to the model.
-/

namespace Dotfiles.Source

abbrev Commit := Nat

/-- `before a b`: `git merge-base --is-ancestor a b`. -/
abbrev History := Commit → Commit → Bool

/-- Where a fetch goes, by `_dot_source_origin`. -/
inductive Origin | ours | other | unknown
  deriving DecidableEq, Repr

/-- Who signed the newest commit. `unchecked`: GitHub's kind of signature,
and no way to check it here. `nobody` is no signature, a stranger's, or one
that does not fit the commit. -/
inductive Signer | maintainer | github | unchecked | nobody
  deriving DecidableEq, Repr

/-- `dotfiles.allowedSigners` of a remote that is not ours: not set, not
readable, or set, and then whether one of its keys signed. -/
inductive Asked | no | unreadable | signed | unsigned
  deriving DecidableEq, Repr

/-- The newest release of the remote. -/
structure Release where
  commit : Commit
  signed : Bool
  deriving DecidableEq, Repr

structure Facts where
  /-- `DOTFILES_INSECURE=1` -/
  insecure : Bool
  origin : Origin
  asked : Asked
  /-- The installer, which holds the signer check, is there. -/
  installer : Bool
  signer : Signer
  release : Option Release

/-- `_dot_accept_tag`, and the look whether it is on the branch. -/
def fallback (h : History) (i : Facts) (tip : Commit) : Option Commit :=
  match i.release with
  | some r => if r.signed && h r.commit tip then some r.commit else none
  | none => none

/-- `_dot_accept_other` -/
def acceptOther (a : Asked) (c : Commit) : Option Commit :=
  match a with
  | .no | .signed => some c
  | .unreadable | .unsigned => none

/-- `_dot_accept` for a branch whose upstream was at `old` and is at `tip`:
the commit to move to, or a refusal. -/
def accept (h : History) (i : Facts) (old tip : Commit) : Option Commit :=
  if i.insecure then some tip
  else match i.origin with
    | .unknown => none
    | .other => acceptOther i.asked tip
    | .ours =>
      if !i.installer then none
      else if !h old tip then none
      else match i.signer with
        | .maintainer | .github => some tip
        | .unchecked => fallback h i tip
        | .nobody => none

/-- `_dot_accept` for a checkout at a release: whether the newest one, `r`,
may be used. -/
def acceptRelease (i : Facts) (r : Release) : Bool :=
  if i.insecure then true
  else match i.origin with
    | .unknown => false
    | .other => (acceptOther i.asked r.commit).isSome
    | .ours => i.installer && r.signed

/-- The checkout: its remote-tracking branch, and what its files are of.
`base` is where the user's own commits begin: the last commit of the upstream
that is in it. -/
structure Checkout where
  tracking : Commit
  head : Commit
  base : Commit
  deriving DecidableEq, Repr

/-- `_dot_update_branch` after the fetch. A move puts the user's own commits
on top of the target, which is git's work: here the head is the target. -/
def update (h : History) (i : Facts) (tip : Commit) (c : Checkout) : Option Checkout :=
  (accept h i c.tracking tip).map fun target =>
    let tracking := if target = tip || h c.tracking target then target else c.tracking
    if h target c.head then { c with tracking }
    else if target = tip || h c.base target then ⟨tracking, target, target⟩
    else { c with tracking }

/-- `_dot_update_release`: a checkout at release `here`, with `newest` at the
remote, whose numbers are in the order of their versions: the release it is at
afterwards, or a refusal. -/
def updateRelease (i : Facts) (here newest : Nat) (signed : Bool) : Option Nat :=
  if acceptRelease i ⟨newest, signed⟩ then some (if here ≤ newest then newest else here) else none

/-! ## What an owner wants -/

/-- **Nothing unsigned is taken.** A commit of this project is taken only when
the maintainer or GitHub signed it, or it is a release the maintainer signed.
A stranger's signature, none, a forged one and one that cannot be checked
never do; only `DOTFILES_INSECURE=1` goes past this. -/
theorem nothing_unsigned_is_taken (h : History) (i : Facts) (old tip c : Commit)
    (ha : accept h i old tip = some c) (hs : i.insecure = false) (ho : i.origin ≠ .other) :
    i.origin = .ours ∧ i.installer = true ∧
      ((c = tip ∧ (i.signer = .maintainer ∨ i.signer = .github)) ∨
        ∃ r, i.release = some r ∧ r.signed = true ∧ c = r.commit) := by
  unfold accept fallback at ha
  simp only [hs, Bool.false_eq_true, ite_false] at ha
  split at ha
  · simp at ha
  · next e => exact absurd e ho
  · next e =>
    split at ha
    · simp at ha
    · next hi =>
      split at ha
      · simp at ha
      · refine ⟨e, by simpa using hi, ?_⟩
        split at ha
        · next e => exact .inl ⟨by simpa using ha.symm, .inl e⟩
        · next e => exact .inl ⟨by simpa using ha.symm, .inr e⟩
        · split at ha
          · next r hr =>
            split at ha
            · next hc =>
              simp only [Bool.and_eq_true] at hc
              exact .inr ⟨r, hr, hc.1, by simpa using ha.symm⟩
            · simp at ha
          · simp at ha
        · simp at ha

/-- **An older or unrelated commit is never taken for an update**: a branch of
this project whose new commit does not follow the old one is refused, however
well it is signed; and what is taken in its place is part of that branch. -/
theorem an_older_commit_is_never_an_update (h : History) (refl : ∀ c, h c c = true) (i : Facts)
    (old tip c : Commit) (ha : accept h i old tip = some c) (hs : i.insecure = false) (ho : i.origin = .ours) :
    h old tip = true ∧ h c tip = true := by
  unfold accept fallback at ha
  simp only [hs, ho, Bool.false_eq_true, ite_false] at ha
  split at ha
  · simp at ha
  · split at ha
    · simp at ha
    · next hf =>
      refine ⟨by simpa using hf, ?_⟩
      split at ha
      · simp only [Option.some.injEq] at ha; subst ha; exact refl _
      · simp only [Option.some.injEq] at ha; subst ha; exact refl _
      · split at ha
        · split at ha
          · next hc => simp only [Option.some.injEq] at ha; subst ha; simp only [Bool.and_eq_true] at hc; exact hc.2
          · simp at ha
        · simp at ha
      · simp at ha

/-- **No answer is a refusal**: not knowing where a fetch goes, a list of
signers that cannot be read, no installer to check with, and no release to
fall back on are never a yes. -/
theorem no_answer_is_a_refusal (h : History) (i : Facts) (old tip : Commit) (hs : i.insecure = false) :
    (i.origin = .unknown → accept h i old tip = none) ∧
    (i.origin = .other → i.asked = .unreadable → accept h i old tip = none) ∧
    (i.origin = .ours → i.installer = false → accept h i old tip = none) ∧
    (i.origin = .ours → i.signer = .unchecked → i.release = none → accept h i old tip = none) := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · intro a; simp [accept, hs, a]
  · intro a b; simp [accept, acceptOther, hs, a, b]
  · intro a b; simp [accept, hs, a, b]
  · intro a b c; simp [accept, fallback, hs, a, b, c]

/-- **Who asked for their own signers gets them checked**, for a branch and a
release alike. -/
theorem asked_signers_are_required (h : History) (i : Facts) (old tip : Commit) (r : Release)
    (hs : i.insecure = false) (ho : i.origin = .other) (hn : i.asked ≠ .no) :
    ((accept h i old tip).isSome = true → i.asked = .signed) ∧ (acceptRelease i r = true → i.asked = .signed) := by
  cases ha : i.asked <;> simp_all [accept, acceptRelease, acceptOther]

/-- **A release is used only when the maintainer signed it.** -/
theorem a_release_is_signed (i : Facts) (r : Release) (ha : acceptRelease i r = true) (hs : i.insecure = false)
    (ho : i.origin ≠ .other) : i.origin = .ours ∧ i.installer = true ∧ r.signed = true := by
  cases e : i.origin <;> simp_all [acceptRelease]

/-- **A release never goes back**, whatever its remote is and whatever is
switched off. -/
theorem a_release_never_goes_back (i : Facts) (here newest n : Nat) (signed : Bool)
    (hu : updateRelease i here newest signed = some n) : here ≤ n := by
  unfold updateRelease at hu
  split at hu
  · simp only [Option.some.injEq] at hu; split at hu <;> omega
  · simp at hu

/-- **An update of this project only goes forward**: neither the
remote-tracking branch nor the part of the upstream in the checkout is ever
left behind, not even when an older release stands in for the newest commit. -/
theorem an_update_goes_forward (h : History) (refl : ∀ c, h c c = true)
    (trans : ∀ a b c, h a b = true → h b c = true → h a c = true) (i : Facts) (tip : Commit) (c d : Checkout)
    (hu : update h i tip c = some d) (hb : h c.base c.tracking = true) (hs : i.insecure = false)
    (ho : i.origin = .ours) : h c.tracking d.tracking = true ∧ h c.base d.base = true := by
  unfold update at hu
  obtain ⟨t, ht, hd⟩ := Option.map_eq_some_iff.mp hu
  obtain ⟨h1, _⟩ := an_older_commit_is_never_an_update h refl i _ _ _ ht hs ho
  have hbt : h c.base tip = true := trans _ _ _ hb h1
  have track : h c.tracking (if (t = tip || h c.tracking t) then t else c.tracking) = true := by
    split
    · next e =>
      simp only [Bool.or_eq_true, decide_eq_true_eq] at e
      rcases e with rfl | e
      · exact h1
      · exact e
    · exact refl _
  simp only at hd
  split at hd
  · subst hd; exact ⟨track, refl _⟩
  · split at hd
    · next e =>
      subst hd
      refine ⟨track, ?_⟩
      simp only [Bool.or_eq_true, decide_eq_true_eq] at e
      rcases e with rfl | e
      · exact hbt
      · exact e
    · subst hd; exact ⟨track, refl _⟩

/-- **Doing it twice is doing it once**: with nothing new at the remote, a
second update of this project changes nothing. -/
theorem updating_twice_is_once (h : History) (refl : ∀ c, h c c = true) (i : Facts) (tip : Commit) (c d : Checkout)
    (hu : update h i tip c = some d) (hs : i.insecure = false) (ho : i.origin = .ours) (e : Checkout)
    (hv : update h i tip d = some e) : e = d := by
  unfold update at hu hv
  obtain ⟨t, ht, hd⟩ := Option.map_eq_some_iff.mp hu
  obtain ⟨t', ht', he⟩ := Option.map_eq_some_iff.mp hv
  have same : t' = t := by
    unfold accept at ht ht'
    simp only [hs, ho, Bool.false_eq_true, ite_false] at ht ht'
    split at ht
    · simp at ht
    · next hi =>
      simp only [hi, Bool.false_eq_true, ite_false] at ht'
      split at ht
      · simp at ht
      · split at ht'
        · simp at ht'
        · exact Option.some.inj (ht'.symm.trans ht)
  subst same
  simp only at hd he
  have a : (t' = tip ∨ h c.tracking t' = true) ∨ ¬(t' = tip ∨ h c.tracking t' = true) := Classical.em _
  have g : (t' = tip ∨ h c.base t' = true) ∨ ¬(t' = tip ∨ h c.base t' = true) := Classical.em _
  cases b : h t' c.head <;> rcases a with a | a <;> rcases g with g | g <;>
    (subst hd; simp [a, b, g, refl] at he ⊢; exact he.symm)

end Dotfiles.Source
