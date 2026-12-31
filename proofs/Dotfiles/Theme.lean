/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Table

/-!
# Colours that can be read, and a switch that can be undone

`contrast`, `_passes`, `_walk` and `legible` of `plugins/theme/libexec/aaa.py`, and
the snapshots of `plugins/theme/libexec/sync/transaction.sh`.
-/

namespace Dotfiles.Theme

/-! ## Contrast

The luminance of a colour, in units of 1e-16: `Table.linear` is the script's
own `_linear` of each of the 256 values, rounded to 1e-12. -/

abbrev Rgb := Nat × Nat × Nat

def luminance (c : Rgb) : Nat :=
  let l (v : Nat) := Table.linear.getD v 0
  2126 * l c.1 + 7152 * l c.2.1 + 722 * l c.2.2

/-- 0.05, which WCAG adds to both sides. -/
def flare : Nat := 500000000000000

/-- A contrast of at least `ratio` between two luminances. -/
def reaches (ratio a b : Nat) : Bool := ratio * (min a b + flare) ≤ max a b + flare

/-- **It does not matter which of the two is the text.** -/
theorem contrast_is_symmetric (ratio a b : Nat) : reaches ratio a b = reaches ratio b a := by
  simp [reaches, Nat.min_comm, Nat.max_comm]

/-- **Moving text further from its background never makes it harder to
read**, so a colour that passes still passes after `_keep_ramp`. -/
theorem further_is_never_worse (ratio back text further : Nat) (h : reaches ratio text back = true)
    (away : back ≤ text ∧ text ≤ further ∨ further ≤ text ∧ text ≤ back) :
    reaches ratio further back = true := by
  simp only [reaches, decide_eq_true_eq] at *
  rcases away with ⟨h1, h2⟩ | ⟨h1, h2⟩
  · rw [Nat.min_eq_right h1, Nat.max_eq_left h1] at h
    rw [Nat.min_eq_right (by omega), Nat.max_eq_left (by omega)]; omega
  · rw [Nat.min_eq_left h2, Nat.max_eq_right h2] at h
    rw [Nat.min_eq_left (by omega), Nat.max_eq_right (by omega)]
    exact Nat.le_trans (Nat.mul_le_mul_left _ (by omega)) h

/-- 7:1 on every surface. -/
def passes (surfaces : List Nat) (text : Nat) : Bool := surfaces.all (reaches 7 text)

/-- `legible`: the colour itself, else the first step of a walk that passes,
else white or black. The walk goes to the side the text is on (`lighter`),
or to the other when the end of that one does not pass and the other end
reads better (`better`) on the surface that suits it least. -/
def legible {α : Type} (ok : α → Bool) (colour : α) (lighter better : Bool) (up down : List α)
    (white black : α) : α :=
  if ok colour then colour else
  if (if ok (if lighter then white else black) || !better then lighter else !lighter)
  then (up.find? ok).getD white else (down.find? ok).getD black

/-- **A colour that can be read is not changed.** -/
theorem readable_is_unchanged {α : Type} (ok : α → Bool) (c : α) (l b : Bool) (up down : List α)
    (white black : α) (h : ok c = true) : legible ok c l b up down white black = c := by
  simp [legible, h]

/-- **What `legible` gives can be read**, whenever white or black can: an end
that passes reads better than one that does not (`the_end_that_passes_reads_better`). -/
theorem result_can_be_read {α : Type} (ok : α → Bool) (c : α) (l better : Bool)
    (up down : List α) (white black : α) (h : ok white = true ∨ ok black = true)
    (reads : ok (if l then white else black) = false →
      ok (if l then black else white) = true → better = true) :
    ok (legible ok c l better up down white black) = true := by
  have walk : ∀ (steps : List α) (last : α), ok last = true →
      ok ((steps.find? ok).getD last) = true := by
    intro steps last hl
    cases e : steps.find? ok with
    | none => exact hl
    | some x => exact List.find?_some e
  unfold legible
  split
  · assumption
  · cases l <;> cases better <;> cases w : ok white <;> cases b : ok black <;> simp_all

/-- `_worst`, black against white: white is worst on the lightest surface
(`light`) and black on the darkest (`dark`), so black reads better where
`(dark + flare) / flare > (white + flare) / (light + flare)`. -/
def blackReadsBetter (dark light : Nat) : Bool :=
  (luminance (255, 255, 255) + flare) * flare < (dark + flare) * (light + flare)

/-- The same for white against black. -/
def whiteReadsBetter (dark light : Nat) : Bool :=
  (dark + flare) * (light + flare) < (luminance (255, 255, 255) + flare) * flare

/-- **An end that passes reads better than the other**, so `legible` does not
have to try it: on one surface the contrasts of white and black multiply to
21, and 7 times 7 is more. -/
theorem the_end_that_passes_reads_better (dark light : Nat)
    (h : dark ≤ 10000000000000000 ∧ light ≤ 10000000000000000) :
    (passes [dark, light] (luminance (0, 0, 0)) = true → blackReadsBetter dark light = true) ∧
    (passes [dark, light] (luminance (255, 255, 255)) = true →
      whiteReadsBetter dark light = true) := by
  have w : luminance (255, 255, 255) = 10000000000000000 := by decide +kernel
  have k : luminance (0, 0, 0) = 0 := by decide +kernel
  simp only [passes, List.all_cons, List.all_nil, Bool.and_true, Bool.and_eq_true, reaches,
    blackReadsBetter, whiteReadsBetter, w, k, flare, decide_eq_true_eq]
  refine ⟨fun ⟨a, b⟩ => ?_, fun ⟨a, b⟩ => ?_⟩ <;>
    replace a := of_decide_eq_true a <;> replace b := of_decide_eq_true b
  · rw [Nat.min_eq_left (Nat.zero_le _), Nat.max_eq_right (Nat.zero_le _)] at a b
    have a' : 3500000000000000 ≤ dark + 500000000000000 := by omega
    have b' : 3500000000000000 ≤ light + 500000000000000 := by omega
    exact Nat.lt_of_lt_of_le (by decide) (Nat.mul_le_mul a' b')
  · rw [Nat.min_eq_right h.1, Nat.max_eq_left h.1] at a
    rw [Nat.min_eq_right h.2, Nat.max_eq_left h.2] at b
    have a' : dark + 500000000000000 ≤ 1500000000000000 :=
      Nat.le_of_mul_le_mul_left (Nat.le_trans a (by decide)) (by decide : 0 < 7)
    have b' : light + 500000000000000 ≤ 1500000000000000 :=
      Nat.le_of_mul_le_mul_left (Nat.le_trans b (by decide)) (by decide : 0 < 7)
    exact Nat.lt_of_le_of_lt (Nat.mul_le_mul a' b') (by decide)

/-- **White can be read on every surface up to a luminance of 0.1, and
black on every one from 0.3.** Between the two no text reaches 7:1 for
certain; no theme of the catalogue has a surface there, which its replay
checks. -/
theorem last_resort_can_be_read (surfaces : List Nat) :
    ((∀ s ∈ surfaces, s ≤ 1000000000000000) → passes surfaces (luminance (255, 255, 255)) = true) ∧
    ((∀ s ∈ surfaces, 3000000000000000 ≤ s) → passes surfaces (luminance (0, 0, 0)) = true) := by
  have w : luminance (255, 255, 255) = 10000000000000000 := by decide +kernel
  have k : luminance (0, 0, 0) = 0 := by decide +kernel
  have above : ∀ s, s ≤ 1000000000000000 → reaches 7 10000000000000000 s = true := fun s h =>
    decide_eq_true (by
      rw [Nat.min_eq_right (Nat.le_trans h (by decide)), Nat.max_eq_left (Nat.le_trans h (by decide))]
      exact Nat.le_trans (Nat.mul_le_mul_left 7 (Nat.add_le_add_right h flare)) (by decide))
  have below : ∀ s, 3000000000000000 ≤ s → reaches 7 0 s = true := fun s h =>
    decide_eq_true (by
      rw [Nat.min_eq_left (Nat.zero_le _), Nat.max_eq_right (Nat.zero_le _)]
      exact Nat.le_trans (by decide) (Nat.add_le_add_right h flare))
  rw [w, k]
  exact ⟨fun h => List.all_eq_true.mpr fun s hs => above s (h s hs),
    fun h => List.all_eq_true.mpr fun s hs => below s (h s hs)⟩

/-- How many colours `legible` tries: the text, the end of its side, and the
walk to the first that passes. -/
def tried {α : Type} (ok : α → Bool) (colour : α) (walk : List α) : Nat :=
  if ok colour then 1 else 2 + min (walk.findIdx ok + 1) walk.length

/-- **No more than 202 colours are tried**, since a walk has 200 steps. -/
theorem legible_is_bounded {α : Type} (ok : α → Bool) (c : α) (walk : List α)
    (h : walk.length ≤ 200) : tried ok c walk ≤ 202 := by
  unfold tried; split <;> omega

/-! ## A switch that fails -/

/-- What is at a path: nothing, a file or a link. -/
inductive Entry
  | absent
  | file (text : Nat)
  | link (to : Nat)
  deriving DecidableEq, Repr

abbrev Files := Nat → Entry

def put (f : Files) (p : Nat) (e : Entry) : Files := fun q => if q = p then e else f q

/-- `_theme_txn_snapshot_targets`. -/
def snapshot (f : Files) (targets : List Nat) : List (Nat × Entry) := targets.map fun p => (p, f p)

/-- `_theme_txn_restore_files`: from the last snapshot to the first. -/
def restore (f : Files) (snaps : List (Nat × Entry)) : Files :=
  snaps.reverse.foldl (fun f s => put f s.1 s.2) f

/-- **After a rollback every target is as it was before the switch**,
whatever the switch did to it, **and nothing else is touched.** -/
theorem rollback_undoes_the_switch (before after : Files) (targets : List Nat) (p : Nat) :
    restore after (snapshot before targets) p = if p ∈ targets then before p else after p := by
  have go : ∀ (l : List Nat) (f : Files),
      (l.map fun p => (p, before p)).foldl (fun f s => put f s.1 s.2) f p =
        if p ∈ l then before p else f p := by
    intro l
    induction l with
    | nil => intro f; simp
    | cons x xs ih =>
      intro f
      simp only [List.map_cons, List.foldl_cons, ih, List.mem_cons, put]
      by_cases h : p ∈ xs <;> by_cases g : p = x <;> simp [h, g]
  simp only [restore, snapshot, ← List.map_reverse, go, List.mem_reverse]

end Dotfiles.Theme
