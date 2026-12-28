/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Which generation is next, and which ones go

`dot_gen_list`, `dot_gen_default`, `dot_gen_prune` and `_dot_gen_settle` of
`lib/dot/generations.sh`. What a rollback does to the files is in
`Rollback.lean`.
-/

namespace Dotfiles.Generations

/-- One directory in the backups folder. `seq` is 0 for one of an older
version. `undone` is what its `.undone` file holds. -/
structure Gen where
  name : String
  seq : Nat
  undone : Option String := none
  deriving DecidableEq, Repr

/-- The name without `backup_` or `backup-`. -/
def stamp (g : Gen) : List Char := g.name.toList.drop 7

/-- Letter by letter, as `LC_ALL=C sort` compares ASCII. -/
def le : List Char → List Char → Bool
  | [], _ => true
  | _ :: _, [] => false
  | a :: as, b :: bs => if a = b then le as bs else decide (a.toNat < b.toNat)

/-- `sort -k1,1nr -k2,2r`: `a` is not after `b`. Names that differ only in
`backup_` and `backup-` fall back on the whole line. -/
def before (a b : Gen) : Bool :=
  if a.seq ≠ b.seq then decide (b.seq < a.seq)
  else if stamp a ≠ stamp b then le (stamp b) (stamp a)
  else le a.name.toList b.name.toList

theorem le_refl : ∀ l, le l l = true
  | [] => rfl
  | a :: as => by simp [le, le_refl as]

theorem le_total : ∀ a b, le a b = true ∨ le b a = true
  | [], _ => .inl rfl
  | _ :: _, [] => .inr rfl
  | a :: as, b :: bs => by
    by_cases h : a = b
    · subst h; simpa [le] using le_total as bs
    · have hn : a.toNat ≠ b.toNat := fun e => h (Char.toNat_inj.mp e)
      have h' : b ≠ a := fun e => h e.symm
      simp only [le, h, h', ite_false, decide_eq_true_eq]
      omega

theorem le_antisymm : ∀ a b, le a b = true → le b a = true → a = b
  | [], [], _, _ => rfl
  | [], _ :: _, _, h => by simp [le] at h
  | _ :: _, [], h, _ => by simp [le] at h
  | a :: as, b :: bs, h1, h2 => by
    by_cases h : a = b
    · subst h
      simp only [le, ite_true] at h1 h2
      rw [le_antisymm as bs h1 h2]
    · have h' : b ≠ a := fun e => h e.symm
      simp only [le, h, h', ite_false, decide_eq_true_eq] at h1 h2
      omega

theorem le_trans : ∀ a b c, le a b = true → le b c = true → le a c = true
  | [], _, _, _, _ => rfl
  | _ :: _, [], _, h, _ => by simp [le] at h
  | _ :: _, _ :: _, [], _, h => by simp [le] at h
  | a :: as, b :: bs, c :: cs, h1, h2 => by
    simp only [le] at h1 h2 ⊢
    split at h1 <;> split at h2
    · subst_vars; simpa using le_trans as bs cs h1 h2
    · next e h => subst e; simp only [h, ite_false]; exact h2
    · next h e => subst e; simp only [h, ite_false]; exact h1
    · simp only [decide_eq_true_eq] at h1 h2
      have : a ≠ c := by rintro rfl; omega
      simp only [this, ite_false, decide_eq_true_eq]
      omega

/-- **The order of the generations is total**: any two with different names
have one that comes first, and it does not depend on how they were found. -/
theorem order_is_total (a b : Gen) :
    (before a b = true ∨ before b a = true) ∧ (before a b = true → before b a = true → a.name = b.name) := by
  unfold before
  by_cases hs : a.seq = b.seq
  · by_cases ht : stamp a = stamp b
    · simp only [hs, ht, ne_eq, not_true_eq_false, ite_false]
      exact ⟨le_total _ _, fun h1 h2 => String.toList_inj.mp (le_antisymm _ _ h1 h2)⟩
    · have ht' : stamp b ≠ stamp a := fun e => ht e.symm
      simp only [hs, ht, ht', ne_eq, not_true_eq_false, not_false_eq_true, ite_false, ite_true]
      exact ⟨le_total _ _, fun h1 h2 => absurd (le_antisymm _ _ h2 h1) ht⟩
  · have hs' : b.seq ≠ a.seq := fun e => hs e.symm
    simp only [hs, hs', ne_eq, not_false_eq_true, ite_true, decide_eq_true_eq]
    exact ⟨by omega, fun h1 h2 => by omega⟩

def insert (g : Gen) : List Gen → List Gen
  | [] => [g]
  | x :: xs => if before g x then g :: x :: xs else x :: insert g xs

/-- `dot_gen_list`: newest first. -/
def sorted (gs : List Gen) : List Gen := gs.foldr insert []

theorem insert_perm (g : Gen) : ∀ l, (insert g l).Perm (g :: l)
  | [] => .refl _
  | x :: xs => by
    unfold insert
    split
    · exact .refl _
    · exact ((insert_perm g xs).cons x).trans (.swap g x xs)

/-- Every generation is listed, once. -/
theorem list_is_complete : ∀ gs, (sorted gs).Perm gs
  | [] => .refl _
  | g :: gs => (insert_perm g _).trans ((list_is_complete gs).cons g)

/-- `_dot_gen_seal`: the number a new one gets. -/
def nextSeq (gs : List Gen) : Nat := gs.foldl (fun n g => max n g.seq) 0 + 1

theorem foldl_max (gs : List Gen) : ∀ n, n ≤ gs.foldl (fun n g => max n g.seq) n ∧
    ∀ g ∈ gs, g.seq ≤ gs.foldl (fun n g => max n g.seq) n := by
  induction gs with
  | nil => intro n; exact ⟨Nat.le_refl _, fun g h => by cases h⟩
  | cons x xs ih =>
    intro n
    obtain ⟨h1, h2⟩ := ih (max n x.seq)
    simp only [List.foldl_cons]
    refine ⟨by omega, fun g hg => ?_⟩
    rcases List.mem_cons.mp hg with rfl | hg
    · omega
    · exact h2 g hg

/-- **A new generation is listed first**, whatever the clock says. -/
theorem new_one_is_first (gs : List Gen) (g : Gen) (h : g.seq = nextSeq gs) :
    sorted (g :: gs) = g :: sorted gs := by
  show insert g (sorted gs) = g :: sorted gs
  cases hs : sorted gs with
  | nil => rfl
  | cons x xs =>
    have hx : x ∈ gs := (list_is_complete gs).subset (hs ▸ List.mem_cons_self ..)
    have := (foldl_max gs 0).2 x hx
    unfold nextSeq at h
    have hne : g.seq ≠ x.seq := by omega
    have hlt : x.seq < g.seq := by omega
    simp [insert, before, hne, hlt]

/-! ## Pruning -/

/-- `backup-<time>` was never pruned. -/
def prunable (g : Gen) : Bool := "backup_".toList.isPrefixOf g.name.toList

/-- `dot_gen_prune`, over the sorted list, `n` counted so far: what stays. -/
def keep (limit : Nat) (needed : List String) : Nat → List Gen → List Gen
  | _, [] => []
  | n, g :: gs =>
    if !prunable g then g :: keep limit needed n gs
    else if n + 1 ≤ limit ∨ g.name ∈ needed then g :: keep limit needed (n + 1) gs
    else keep limit needed (n + 1) gs

/-- **Pruning never removes what an unfinished rollback needs**, nor one of
the newest `limit`, nor a `backup-<time>`. -/
theorem prune_keeps_what_is_needed (limit : Nat) (needed : List String) : ∀ gs n,
    ∀ g ∈ gs, (g.name ∈ needed ∨ prunable g = false) → g ∈ keep limit needed n gs := by
  intro gs
  induction gs with
  | nil => intro n g h; cases h
  | cons x xs ih =>
    intro n g hg h
    unfold keep
    rcases List.mem_cons.mp hg with rfl | hg
    · rcases h with h | h
      · split
        · exact List.mem_cons_self ..
        · simp [h]
      · simp [h]
    · split
      · exact List.mem_cons_of_mem _ (ih _ g hg h)
      · split
        · exact List.mem_cons_of_mem _ (ih _ g hg h)
        · exact ih _ g hg h

theorem prune_keeps_the_newest (limit : Nat) (needed : List String) : ∀ (gs : List Gen) n,
    ((gs.filter prunable).take (limit - n)).Sublist ((keep limit needed n gs).filter prunable) := by
  intro gs
  induction gs with
  | nil => intro n; simp [keep]
  | cons x xs ih =>
    intro n
    unfold keep
    cases hp : prunable x with
    | false => simp only [List.filter_cons, hp, Bool.not_false, ite_true, Bool.false_eq_true, ite_false]; exact ih n
    | true =>
      simp only [List.filter_cons, hp, Bool.not_true, ite_true, Bool.false_eq_true, ite_false]
      split
      · next h =>
        simp only [List.filter_cons, hp, ite_true]
        cases hm : limit - n with
        | zero => simp
        | succ m =>
          rw [List.take_succ_cons]
          have := ih (n + 1)
          rw [show limit - (n + 1) = m by omega] at this
          exact this.cons_cons x
      · next h =>
        have h0 : limit - n = 0 := by omega
        rw [h0]; simp

/-- **Pruning leaves at most `limit` and those needed.** A rollback needs two:
its target and its safety copy. -/
theorem prune_leaves_few (limit : Nat) (needed : List String) (gs : List Gen) (hd : (gs.map (·.name)).Nodup) :
    ((keep limit needed 0 gs).filter prunable).length ≤ limit + needed.length := by
  have count : ∀ (gs : List Gen) n, ((keep limit needed n gs).filter prunable).length ≤
      (limit - n) + (gs.filter fun g => g.name ∈ needed).length := by
    intro gs
    induction gs with
    | nil => intro n; simp [keep]
    | cons x xs ih =>
      intro n
      have h := ih n
      have h' := ih (n + 1)
      unfold keep
      cases hp : prunable x with
      | false =>
        simp only [Bool.not_false, ite_true, List.filter_cons, hp, Bool.false_eq_true, ite_false]
        split <;> (try simp only [List.length_cons]) <;> omega
      | true =>
        simp only [Bool.not_true, Bool.false_eq_true, ite_false]
        by_cases hn : x.name ∈ needed
        · simp only [hn, or_true, ite_true, List.filter_cons, hp, decide_true, List.length_cons]; omega
        · by_cases hl : n + 1 ≤ limit
          · simp only [hn, hl, or_false, ite_true, List.filter_cons, hp, decide_false, Bool.false_eq_true,
              ite_false, List.length_cons]; omega
          · simp only [hn, hl, or_false, ite_false, List.filter_cons, decide_false, Bool.false_eq_true]; omega
  have few : (gs.filter fun g => g.name ∈ needed).length ≤ needed.length := by
    have hsub : ((gs.filter fun g => g.name ∈ needed).map (·.name)).Nodup :=
      hd.sublist (List.filter_sublist.map _)
    have := hsub.length_le_of_subset (l₂ := needed) (fun x hx => by
      obtain ⟨g, hg, rfl⟩ := List.mem_map.mp hx
      simpa using (List.mem_filter.mp hg).2)
    simpa using this
  have := count gs 0
  omega

/-! ## Which one a rollback goes to -/

def contains (part : List Char) : List Char → Bool
  | [] => part.isPrefixOf []
  | c :: cs => part.isPrefixOf (c :: cs) || contains part cs

/-- A safety copy, made by a rollback. -/
def isSafety (g : Gen) : Bool := contains "_pre_rollback".toList g.name.toList

def candidate (g : Gen) : Bool := !isSafety g && g.undone.isNone

/-- `dot_gen_default`, over the sorted list. -/
def next (gs : List Gen) : Option Gen := gs.find? candidate

/-- `_dot_gen_settle`, over the sorted list: `passed` once the target has
been seen. -/
def settle (target safety : String) : Bool → List Gen → List Gen
  | _, [] => []
  | passed, g :: gs =>
    let g' := if g.undone = some target then { g with undone := none }
      else if !passed && candidate g then { g with undone := some safety } else g
    g' :: settle target safety (passed || g.name = target) gs

theorem settle_past (target safety : String) : ∀ gs, settle target safety true gs =
    gs.map fun g => if g.undone = some target then { g with undone := none } else g
  | [] => rfl
  | g :: gs => by simp [settle, settle_past target safety gs]

/-- **Each rollback goes one further back**: after going to the newest that
no rollback has gone past, the next is the one after it. No `.undone` names
such a target (`hu`), since they name safety copies. -/
theorem next_is_one_further_back (safety : String) (gs : List Gen) (g : Gen) (hg : next gs = some g)
    (hu : ∀ x ∈ gs, x.undone ≠ some g.name) (hd : (gs.map (·.name)).Nodup) :
    ∃ newer older, gs = newer ++ g :: older ∧ next (settle g.name safety false gs) = next older := by
  obtain ⟨hc, newer, older, rfl, hn⟩ := List.find?_eq_some_iff_append.mp hg
  refine ⟨newer, older, rfl, ?_⟩
  have older_same : settle g.name safety true older = older := by
    rw [settle_past]
    conv => rhs; rw [← List.map_id older]
    exact List.map_congr_left fun x hx => by simp [hu x (by simp [hx])]
  have go : ∀ l : List Gen, (∀ x ∈ l, candidate x = false ∧ x.undone ≠ some g.name ∧ x.name ≠ g.name) →
      next (settle g.name safety false (l ++ g :: older)) = next older := by
    intro l
    induction l with
    | nil =>
      intro _
      have hug : g.undone ≠ some g.name := hu g (by simp)
      have hs : isSafety g = false ∧ g.undone = none := by simpa [candidate] using hc
      simp [settle, hs, older_same, next, candidate]
    | cons x xs ih =>
      intro h
      obtain ⟨h1, h2, h3⟩ := h x (List.mem_cons_self ..)
      have := ih fun y hy => h y (List.mem_cons_of_mem _ hy)
      simp only [List.cons_append, settle, h2, h1, h3, ite_false, Bool.and_false, Bool.false_eq_true, decide_false,
        Bool.or_false]
      rw [← this]
      simp [next, h1]
  refine go newer fun x hx => ⟨by simpa using hn x hx, hu x (by simp [hx]), fun e => ?_⟩
  rw [List.map_append, List.nodup_append] at hd
  exact hd.2.2 x.name (List.mem_map_of_mem hx) g.name (by simp) e

/-- **Going back to a rollback's safety copy undoes it**: what that rollback
went past can be gone back to again. -/
theorem safety_copy_undoes_the_rollback (safety safety' : String) (hs : safety' ≠ safety) : ∀ gs passed,
    ∀ x ∈ settle safety safety' passed gs, x.undone ≠ some safety := by
  intro gs
  induction gs with
  | nil => intro passed x hx; simp [settle] at hx
  | cons g gs ih =>
    intro passed x hx
    rcases List.mem_cons.mp hx with rfl | hx
    · split
      · simp
      · split
        · simpa using hs
        · assumption
    · exact ih _ x hx

end Dotfiles.Generations
