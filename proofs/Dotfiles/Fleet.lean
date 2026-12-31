/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Sending work to other machines

`dot fleet apply` (`plugins/fleet/libexec/fleet/apply.sh`, with
`fleet_host_check` of `lib/dot/fleet-hosts.sh`), `dot fleet push user@host`
(`plugins/fleet/libexec/teleport.sh`), and `dot fleet policy set`. Whether a machine did
its work is what `ssh` says.
-/

namespace Dotfiles.Fleet

def alnum (c : Char) : Bool :=
  ('A' ≤ c && c ≤ 'Z') || ('a' ≤ c && c ≤ 'z') || ('0' ≤ c && c ≤ '9')

/-- A host's name becomes a file name. -/
def goodName (n : List Char) : Bool :=
  n ≠ [] && n.head? ≠ some '.' && n.all fun c => alnum c || c ∈ ['.', '_', '-']

/-- What `ssh` is given as the machine. -/
def goodTarget (t : List Char) : Bool :=
  t ≠ [] && t.head? ≠ some '-' && t.all fun c => alnum c || c ∈ ['.', '_', '@', ':', '+', '/', '-']

structure Host where
  name : List Char
  target : List Char
  /-- `ssh` reports success -/
  works : Bool
  deriving DecidableEq, Repr

def lower (n : List Char) : List Char := n.map Char.toLower

/-- The hosts may be contacted: each name and target is plain, no name twice. -/
def sound (hosts : List Host) : Bool :=
  hosts.all (fun h => goodName h.name && goodTarget h.target) && decide (hosts.map (lower ·.name)).Nodup

/-- Which machines are contacted. -/
def contacted (hosts : List Host) : List (List Char) := if sound hosts then hosts.map (·.target) else []

/-- `dot fleet apply` succeeds. -/
def applied (hosts : List Host) : Bool := hosts ≠ [] && sound hosts && hosts.all (·.works)

/-- One bad entry, and no machine is contacted at all. -/
theorem one_bad_entry_stops_all (hosts : List Host) (h : Host) (hm : h ∈ hosts)
    (hb : goodName h.name = false ∨ goodTarget h.target = false) : contacted hosts = [] := by
  have : sound hosts = false := by
    simp only [sound, Bool.and_eq_false_iff, List.all_eq_false]
    exact .inl ⟨h, hm, by rcases hb with hb | hb <;> simp [hb]⟩
  simp [contacted, this]

/-- `ssh` is never given an option, a blank or a quote in place of a machine. -/
theorem a_machine_is_never_an_option (hosts : List Host) (t : List Char) (h : t ∈ contacted hosts) :
    t.head? ≠ some '-' ∧ ' ' ∉ t ∧ ';' ∉ t ∧ '\'' ∉ t ∧ '$' ∉ t := by
  unfold contacted at h
  split at h
  · rename_i hs
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp h
    simp only [sound, Bool.and_eq_true, List.all_eq_true] at hs
    have hg := (hs.1 x hx).2
    simp only [goodTarget, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at hg
    refine ⟨hg.1.2, ?_, ?_, ?_, ?_⟩ <;> intro hc <;> exact absurd (hg.2 _ hc) (by decide)
  · simp at h

/-- Success means that every machine was contacted and did its work. Until
0.2.581 two entries of one name shared a result, and a failure was lost. -/
theorem success_means_every_machine (hosts : List Host) (h : applied hosts = true) :
    contacted hosts = hosts.map (·.target) ∧ ∀ x ∈ hosts, x.works = true := by
  simp only [applied, Bool.and_eq_true, List.all_eq_true] at h
  exact ⟨by simp [contacted, h.1.2], h.2⟩

/-- Each result has a name of its own. -/
theorem results_are_kept_apart (hosts : List Host) (h : contacted hosts ≠ []) :
    (hosts.map (lower ·.name)).Nodup := by
  unfold contacted at h
  split at h
  · rename_i hs
    simp only [sound, Bool.and_eq_true, decide_eq_true_eq] at hs
    exact hs.2
  · simp at h

/-! ## One machine named on the command line -/

/-- `user@host`, both starting with a plain letter or digit. -/
def goodPush (t : List Char) : Bool :=
  let user := t.takeWhile (· ≠ '@')
  let host := (t.dropWhile (· ≠ '@')).drop 1
  let plain := fun c => alnum c || c ∈ ['.', '_', '-']
  '@' ∈ t && user ≠ [] && host ≠ [] && user.all plain && host.all plain
    && user.head?.all (fun c => alnum c || c = '_') && host.head?.all alnum

/-- Something is sent: a good machine and no other word, so that `--dry-run`
is not passed over. -/
def pushed (t : List Char) (others : Nat) : Bool := goodPush t && others = 0

theorem a_word_more_sends_nothing (t : List Char) (n : Nat) : pushed t (n + 1) = false := by
  simp [pushed]

theorem a_push_is_never_an_option (t : List Char) (n : Nat) (h : pushed t n = true) :
    t.head? ≠ some '-' := by
  intro e
  cases t with
  | nil => simp at e
  | cons c rest =>
    simp at e; subst e
    simp [pushed, goodPush, List.takeWhile, alnum] at h

/-! ## The enforcement of the policy -/

/-- The policy file: gone, no policy at all, or one with this enforcement. -/
inductive Policy
  | gone | broken | says (mode : List Char)
  deriving DecidableEq, Repr

def modes : List (List Char) := ["advisory".toList, "strict".toList]

/-- `dot fleet policy set MODE`; `room`: the disk takes the new file. -/
def setMode (room : Bool) (p : Policy) (mode : List Char) : Bool × Policy :=
  match p with
  | .says old => if mode ∈ modes && room then (true, .says mode) else (false, .says old)
  | p => (false, p)

/-- "Set" is only said when the file says so. Until 0.2.581 it was said of an
empty file as well. -/
theorem set_means_it_says_so (room : Bool) (p : Policy) (mode : List Char)
    (h : (setMode room p mode).1 = true) :
    (setMode room p mode).2 = .says mode ∧ mode ∈ modes := by
  unfold setMode at h ⊢
  split
  · split <;> simp_all
  · simp_all

/-- A failure leaves the file as it was: never empty, which reads as the weaker
`advisory`. -/
theorem a_failed_set_changes_nothing (room : Bool) (p : Policy) (mode : List Char)
    (h : (setMode room p mode).1 = false) : (setMode room p mode).2 = p := by
  unfold setMode at h ⊢
  split
  · split <;> simp_all
  · rfl

end Dotfiles.Fleet
