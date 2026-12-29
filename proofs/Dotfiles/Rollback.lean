/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What a rollback does to the files

`_dot_gen_replace` and `_dot_gen_verify` of `lib/dot/generations.sh`, over a
home folder of files, symlinks and directories with their modes.

Not modelled: a disk that fails or is full, a directory that forbids
writing, and paths behind a symlink to a directory. The program reports each
path that is not as it was saved (`success_means_restored` needs none of
these assumptions).
-/

namespace Dotfiles.Rollback

/-- What is at a path: a file's mode and content, a symlink's target, a
directory's mode. -/
inductive Node | absent | file (mode content : Nat) | link (target : Nat) | dir (mode : Nat)
  deriving DecidableEq, Repr

abbrev Path := List String
abbrev Home := List (Path × Node)

def Node.isDir : Node → Bool
  | .dir _ => true
  | _ => false

def get (h : Home) (p : Path) : Node := ((h.find? (·.1 = p)).map (·.2)).getD .absent

/-- `q` lies below `p`. -/
def below (p q : Path) : Bool := p.isPrefixOf q && p ≠ q

def set (h : Home) (p : Path) (n : Node) : Home := (p, n) :: h.filter (·.1 ≠ p)
def remove (h : Home) (p : Path) : Home := h.filter (·.1 ≠ p)
/-- `rm -rf` -/
def clear (h : Home) (p : Path) : Home := h.filter fun e => !(p.isPrefixOf e.1)

/-- The mode `mkdir` gives with the umask 022. -/
def made : Node := .dir 755

/-- The folders above a path, outermost first. -/
def parents (p : Path) : List Path := (List.range p.length).drop 1 |>.map p.take

/-- `mkdir -p`, of these: `none` when something else is in the way. -/
def mkdirs (h : Home) : List Path → Option Home
  | [] => some h
  | p :: ps =>
    match get h p with
    | .dir _ => mkdirs h ps
    | .absent => mkdirs (set h p made) ps
    | _ => none

/-! ## The steps -/

/-- `_dot_gen_take_away` -/
def takeAway (h : Home) (p : Path) : Home :=
  if (get h p).isDir && h.any (fun e => below p e.1) then h else remove h p

/-- `_dot_gen_swap`: a step that fails changes nothing more. -/
def swap (h : Home) (p : Path) (n : Node) : Home :=
  let h := if (get h p).isDir then clear h p else h
  match mkdirs h (parents p) with
  | some h => set h p n
  | none => h

/-- `_dot_gen_put_back` -/
def putBack (h : Home) (e : Path × Node) : Home :=
  if get h e.1 = e.2 then h else
  match e.2 with
  | .dir _ =>
    if (get h e.1).isDir then h
    else match mkdirs (remove h e.1) (parents e.1) with
      | some h => set h e.1 made
      | none => remove h e.1
  | n => swap h e.1 n

/-- `_dot_gen_reversed dir`, for one line. -/
def setMode (h : Home) (e : Path × Node) : Home := if (get h e.1).isDir then set h e.1 e.2 else h

/-- `_dot_gen_replace` -/
def replace (saved h : Home) : Home :=
  let h := (saved.filter (·.2 = .absent)).foldr (fun e h => takeAway h e.1) h
  let h := (saved.filter (·.2 ≠ .absent)).foldl putBack h
  (saved.filter (·.2.isDir)).foldr (fun e h => setMode h e) h

/-- `_dot_gen_verify`, for one line. -/
def asSaved (h : Home) (e : Path × Node) : Bool := get h e.1 = e.2 || (e.2 = .absent && (get h e.1).isDir)

/-- `_dot_gen_replace` and `_dot_gen_verify`: the home after, and success. -/
def rollback (saved h : Home) : Home × Bool := (replace saved h, saved.all (asSaved (replace saved h)))

/-- **A rollback that reports success has put back exactly what was saved**,
whatever happened on the way; the one exception is a directory the apply
created, which stays if it is not empty. -/
theorem success_means_restored (saved h : Home) (hs : (rollback saved h).2 = true) :
    ∀ e ∈ saved, get (rollback saved h).1 e.1 = e.2 ∨
      (e.2 = .absent ∧ (get (rollback saved h).1 e.1).isDir = true) := by
  intro e he
  simpa [asSaved, rollback] using List.all_eq_true.mp hs e he

/-! ## Reading after writing -/

theorem get_filter (h : Home) (keep : Path → Bool) (q : Path) :
    get (h.filter fun e => keep e.1) q = if keep q then get h q else .absent := by
  induction h with
  | nil => simp [get]
  | cons e h ih =>
    by_cases he : e.1 = q
    · cases hk : keep q with
      | true => simp [get, he, hk]
      | false => simp only [List.filter_cons, he, hk, Bool.false_eq_true, ite_false] at ih ⊢; exact ih
    · by_cases hk : keep e.1 = true
      · simp only [List.filter_cons, hk, ite_true]
        have : ∀ l : Home, get (e :: l) q = get l q := fun l => by simp [get, he]
        rw [this, this, ih]
      · have : get (e :: h) q = get h q := by simp [get, he]
        simp only [List.filter_cons, hk, Bool.false_eq_true, ite_false]
        rw [ih, this]

theorem get_set (h : Home) (p q : Path) (n : Node) : get (set h p n) q = if q = p then n else get h q := by
  by_cases e : q = p
  · subst e; simp [set, get]
  · have e' : p ≠ q := fun x => e x.symm
    have : get (set h p n) q = get (h.filter fun x => decide (x.1 ≠ p)) q := by simp [set, get, e']
    rw [this, get_filter h (fun x => decide (x ≠ p))]; simp [e]

theorem get_remove (h : Home) (p q : Path) : get (remove h p) q = if q = p then .absent else get h q := by
  rw [remove, get_filter h (fun x => decide (x ≠ p))]; by_cases e : q = p <;> simp [e]

theorem get_clear (h : Home) (p q : Path) : get (clear h p) q = if p.isPrefixOf q then .absent else get h q := by
  rw [clear, get_filter h (fun x => !p.isPrefixOf x)]; cases p.isPrefixOf q <;> simp

/-! ## Between before and after -/

/-- What a manifest is when it was taken of a real tree, parents first: what
lies above something saved is a directory. -/
structure Snapshot (saved : Home) : Prop where
  names : (saved.map (·.1)).Nodup
  tree : ∀ e ∈ saved, e.2 ≠ .absent → ∀ d ∈ saved, d.1 ∈ parents e.1 → d.2.isDir = true
  order : saved.Pairwise fun a b => b.1 ∉ parents a.1

/-- A home some way through a rollback of `h`: each path is as it was, gone,
a directory, or as saved. -/
def Between (saved h h' : Home) : Prop :=
  ∀ q, get h' q = get h q ∨ get h' q = .absent ∨ (get h' q).isDir = true ∨ (q, get h' q) ∈ saved

theorem between_refl (saved h : Home) : Between saved h h := fun _ => .inl rfl

theorem between_trans {saved a b c : Home} (h1 : Between saved a b) (h2 : Between saved b c) :
    Between saved a c := by
  intro q
  rcases h2 q with h | h
  · rw [h]; exact h1 q
  · exact .inr h

theorem between_filter (saved h : Home) (keep : Path → Bool) :
    Between saved h (h.filter fun e => keep e.1) := by
  intro q
  rw [get_filter]
  split
  · exact .inl rfl
  · exact .inr (.inl rfl)

theorem mkdirs_spec : ∀ ps h h', mkdirs h ps = some h' → ∀ q,
    (get h' q = get h q ∨ (get h q = .absent ∧ q ∈ ps ∧ get h' q = made)) ∧ (q ∈ ps → (get h' q).isDir = true)
  | [], h, h', e, q => by cases e; exact ⟨.inl rfl, fun h => by cases h⟩
  | p :: ps, h, h', e, q => by
    unfold mkdirs at e
    split at e
    · next m hp =>
      obtain ⟨h1, h2⟩ := mkdirs_spec ps h h' e q
      refine ⟨h1.imp id fun ⟨a, b, c⟩ => ⟨a, List.mem_cons_of_mem _ b, c⟩, fun hq => ?_⟩
      rcases List.mem_cons.mp hq with rfl | hq
      · rcases h1 with h | ⟨h, _⟩
        · rw [h, hp]; rfl
        · rw [hp] at h; cases h
      · exact h2 hq
    · next hp =>
      obtain ⟨h1, h2⟩ := mkdirs_spec ps _ h' e q
      rw [get_set] at h1
      by_cases hqp : q = p
      · subst hqp
        simp only [ite_true] at h1
        have : get h' q = made := by
          rcases h1 with h | ⟨h, _⟩
          · exact h
          · cases h
        exact ⟨.inr ⟨hp, List.mem_cons_self .., this⟩, fun _ => by rw [this]; rfl⟩
      · simp only [hqp, ite_false] at h1
        refine ⟨h1.imp id fun ⟨a, b, c⟩ => ⟨a, List.mem_cons_of_mem _ b, c⟩, fun hq => ?_⟩
        exact h2 ((List.mem_cons.mp hq).resolve_left hqp)
    · cases e

theorem mkdirs_works : ∀ ps h, (∀ q ∈ ps, get h q = .absent ∨ (get h q).isDir = true) → ∃ h', mkdirs h ps = some h'
  | [], h, _ => ⟨h, rfl⟩
  | p :: ps, h, hq => by
    have rest := fun q hq' => hq q (List.mem_cons_of_mem p hq')
    unfold mkdirs
    split
    · exact mkdirs_works ps h rest
    · refine mkdirs_works ps _ fun q hq' => ?_
      rw [get_set]
      split
      · exact .inr rfl
      · exact rest q hq'
    · next h1 h2 =>
      rcases hq p (List.mem_cons_self ..) with hp | hp
      · exact absurd hp h2
      · cases hn : get h p <;> simp_all [Node.isDir]

theorem between_mkdirs {saved h h' : Home} {ps : List Path} (e : mkdirs h ps = some h') : Between saved h h' := by
  intro q
  rcases (mkdirs_spec ps h h' e q).1 with h | ⟨_, _, h⟩
  · exact .inl h
  · exact .inr (.inr (.inl (by rw [h]; rfl)))

theorem between_set {saved h : Home} {p : Path} {n : Node} (hn : n.isDir = true ∨ (p, n) ∈ saved) :
    Between saved h (set h p n) := by
  intro q
  rw [get_set]
  split
  · next e => subst e; exact .inr (.inr hn)
  · exact .inl rfl

theorem between_takeAway (saved h : Home) (p : Path) : Between saved h (takeAway h p) := by
  unfold takeAway
  split
  · exact between_refl _ _
  · exact between_filter saved h fun q => decide (q ≠ p)

theorem between_swap (saved h : Home) (e : Path × Node) (he : e ∈ saved) : Between saved h (swap h e.1 e.2) := by
  have first : Between saved h (if (get h e.1).isDir then clear h e.1 else h) := by
    split
    · exact between_filter saved h fun q => !e.1.isPrefixOf q
    · exact between_refl _ _
  unfold swap
  simp only
  split
  · next hm => exact between_trans (between_trans first (between_mkdirs hm)) (between_set (.inr he))
  · exact first

theorem between_putBack (saved h : Home) (e : Path × Node) (he : e ∈ saved) : Between saved h (putBack h e) := by
  unfold putBack
  split
  · exact between_refl _ _
  · split
    · have first := between_filter saved h fun q => decide (q ≠ e.1)
      split
      · exact between_refl _ _
      · split
        · next hm => exact between_trans (between_trans first (between_mkdirs hm)) (between_set (.inl rfl))
        · exact first
    · exact between_swap saved h e he

/-! ## Everything comes back -/

/-- Nothing but a directory has come in the way above a saved path. -/
def Open (saved h : Home) : Prop :=
  ∀ e ∈ saved, e.2 ≠ .absent → ∀ q ∈ parents e.1, q ∉ saved.map (·.1) → get h q = .absent ∨ (get h q).isDir = true

theorem open_between {saved h h' : Home} (ho : Open saved h) (hb : Between saved h h') : Open saved h' := by
  intro e he hn q hq hs
  rcases hb q with h | h | h | h
  · rw [h]; exact ho e he hn q hq hs
  · exact .inl h
  · exact .inr h
  · exact absurd (List.mem_map_of_mem (f := (·.1)) h) hs

/-- What the program checks, but for the mode of a directory, which it sets
last. -/
def Good (h : Home) (e : Path × Node) : Prop :=
  match e.2 with
  | .absent => get h e.1 = .absent ∨ (get h e.1).isDir = true
  | .dir _ => (get h e.1).isDir = true
  | n => get h e.1 = n

theorem prefix_below {p q : Path} (h : p.isPrefixOf q = true) (hne : p ≠ q) (h0 : p ≠ []) : p ∈ parents q := by
  obtain ⟨t, rfl⟩ := List.isPrefixOf_iff_prefix.mp h
  have hp : 0 < p.length := List.length_pos_iff.mpr h0
  have ht : 0 < t.length := List.length_pos_iff.mpr fun e => hne (by simp [e])
  refine List.mem_map.mpr ⟨p.length, ?_, by simp⟩
  rw [List.mem_iff_getElem?]
  refine ⟨p.length - 1, ?_⟩
  simp only [List.getElem?_drop, List.length_append]
  rw [List.getElem?_range (by omega)]
  congr 1; omega

theorem parent_is_shorter {p q : Path} (h : p ∈ parents q) : p ≠ q := by
  obtain ⟨n, hn, rfl⟩ := List.mem_map.mp h
  have : n < q.length := List.mem_range.mp (List.mem_of_mem_drop hn)
  intro e
  have := congrArg List.length e
  simp only [List.length_take] at this
  omega

/-- Putting one line back makes it good, and leaves the others good. -/
theorem putBack_good (saved h : Home) (e : Path × Node) (done : Home) (hs : Snapshot saved)
    (h0 : ∀ x ∈ saved, x.1 ≠ []) (ho : Open saved h) (he : e ∈ saved) (hn : e.2 ≠ .absent)
    (hd : ∀ d ∈ done, d ∈ saved ∧ d.1 ≠ e.1 ∧ Good h d)
    (up : ∀ d ∈ saved, d.1 ∈ parents e.1 → d ∈ done) :
    Good (putBack h e) e ∧ ∀ d ∈ done, Good (putBack h e) d := by
  have free : ∀ h', Between saved h h' → (∀ d ∈ done, d.1 ∈ parents e.1 → (get h' d.1).isDir = true) →
      ∃ h'', mkdirs h' (parents e.1) = some h'' := by
    intro h' hb hk
    refine mkdirs_works _ _ fun q hq => ?_
    by_cases hqs : q ∈ saved.map (·.1)
    · obtain ⟨d, hd', rfl⟩ := List.mem_map.mp hqs
      exact .inr (hk d (up d hd' hq) hq)
    · exact open_between ho hb e he hn q hq hqs
  have dirs : ∀ d ∈ done, d.1 ∈ parents e.1 → (get h d.1).isDir = true := by
    intro d hdd hp
    have hdir := hs.tree e he hn d (hd d hdd).1 hp
    have hg := (hd d hdd).2.2
    unfold Good at hg
    cases hd2 : d.2 <;> rw [hd2] at hdir hg <;> simp_all [Node.isDir]
  -- Making the folders above and setting the path leaves a good line good.
  have still : ∀ h1 h2 n, mkdirs h1 (parents e.1) = some h2 → ∀ d ∈ done,
      Good h1 d → Good (set h2 e.1 n) d := by
    intro h1 h2 n hm d hdd hg
    have hne := (hd d hdd).2.1
    have hsp := (mkdirs_spec _ _ _ hm d.1).1
    have hget : get (set h2 e.1 n) d.1 = get h2 d.1 := by rw [get_set]; simp [hne]
    unfold Good at hg ⊢
    rcases hsp with hsame | ⟨habs, hpar, hmade⟩
    · rw [hget, hsame]; exact hg
    · have hdir := hs.tree e he hn d (hd d hdd).1 hpar
      rw [hget, hmade]
      cases hd2 : d.2 <;> rw [hd2] at hdir <;> simp_all [Node.isDir, made]
  have swapGood : ∀ n, e.2 = n → n.isDir = false →
      get (swap h e.1 n) e.1 = n ∧ ∀ d ∈ done, Good (swap h e.1 n) d := by
    intro n hen hnd
    -- What lay below the path is gone: nothing good was there but absence.
    have cleared : ∀ d ∈ done, Good (clear h e.1) d := by
      intro d hdd
      obtain ⟨hds, hne, hg⟩ := hd d hdd
      have hget := get_clear h e.1 d.1
      by_cases hp : e.1.isPrefixOf d.1 = true
      · have hpar := prefix_below hp (fun x => hne x.symm) (h0 e he)
        by_cases ha : d.2 = .absent
        · unfold Good; rw [ha]; exact .inl (by rw [hget]; simp [hp])
        · have := hs.tree d hds ha e he hpar
          rw [hen, hnd] at this; cases this
      · unfold Good at hg ⊢
        rw [hget]; simp only [hp, Bool.false_eq_true, ite_false]; exact hg
    have clearedDirs : ∀ d ∈ done, d.1 ∈ parents e.1 → (get (clear h e.1) d.1).isDir = true := by
      intro d hdd hp
      rw [get_clear, ite_eq_right]
      · exact dirs d hdd hp
      · intro hp'
        have h1 := (List.isPrefixOf_iff_prefix.mp hp').length_le
        obtain ⟨k, hk, hk'⟩ := List.mem_map.mp hp
        have : k < e.1.length := List.mem_range.mp (List.mem_of_mem_drop hk)
        have := congrArg List.length hk'
        simp only [List.length_take] at this
        omega
    unfold swap
    by_cases hdir : (get h e.1).isDir = true
    · simp only [hdir, ite_true]
      obtain ⟨h2, hm⟩ := free _ (between_filter saved h fun q => !e.1.isPrefixOf q) clearedDirs
      have hm' : mkdirs (clear h e.1) (parents e.1) = some h2 := hm
      rw [hm']
      exact ⟨by rw [get_set]; simp, fun d hdd => still _ _ _ hm' d hdd (cleared d hdd)⟩
    · simp only [hdir, Bool.false_eq_true, ite_false]
      obtain ⟨h2, hm⟩ := free h (between_refl _ _) dirs
      rw [hm]
      exact ⟨by rw [get_set]; simp, fun d hdd => still _ _ _ hm d hdd (hd d hdd).2.2⟩
  obtain ⟨p, n⟩ := e
  unfold putBack
  split
  · next hsame =>
    refine ⟨?_, fun d hdd => (hd d hdd).2.2⟩
    unfold Good
    simp only at hsame ⊢
    cases n <;> simp_all [Node.isDir]
  · cases n with
    | absent => exact absurd rfl hn
    | file m c =>
      obtain ⟨h1, h2⟩ := swapGood (.file m c) rfl rfl
      exact ⟨h1, h2⟩
    | link t =>
      obtain ⟨h1, h2⟩ := swapGood (.link t) rfl rfl
      exact ⟨h1, h2⟩
    | dir m =>
      simp only
      split
      · next hdir => exact ⟨hdir, fun d hdd => (hd d hdd).2.2⟩
      · have keep : ∀ d ∈ done, get (remove h p) d.1 = get h d.1 := by
          intro d hdd; rw [get_remove]; simp [(hd d hdd).2.1]
        obtain ⟨h2, hm⟩ := free (remove h p) (between_filter saved h fun q => decide (q ≠ p))
          (fun d hdd hp => by rw [keep d hdd]; exact dirs d hdd hp)
        simp only at hm
        rw [hm]
        refine ⟨?_, fun d hdd => still _ _ _ hm d hdd ?_⟩
        · unfold Good; simp only; rw [get_set]; simp [made, Node.isDir]
        · have := (hd d hdd).2.2
          unfold Good at this ⊢
          rw [keep d hdd]; exact this

/-- One name has one line. -/
theorem one_line : ∀ (s : Home), (s.map (·.1)).Nodup → ∀ d e, d ∈ s → e ∈ s → d.1 = e.1 → d = e
  | [], _, _, _, h, _, _ => by cases h
  | x :: s, hn, d, e, hd, he, h => by
    obtain ⟨hx, hs⟩ := List.nodup_cons.mp hn
    rcases List.mem_cons.mp hd with h1 | hd <;> rcases List.mem_cons.mp he with h2 | he
    · rw [h1, h2]
    · exact absurd (List.mem_map.mpr ⟨e, he, by rw [← h1]; exact h.symm⟩) hx
    · exact absurd (List.mem_map.mpr ⟨d, hd, by rw [← h2]; exact h⟩) hx
    · exact one_line s hs d e hd he h

theorem absents_go (saved : Home) (h0 : (saved.map (·.1)).Nodup) : ∀ (l : Home), l.Sublist saved →
    (∀ e ∈ l, e.2 = .absent) → ∀ h, Between saved h (l.foldr (fun e h => takeAway h e.1) h) ∧
      ∀ e ∈ l, Good (l.foldr (fun e h => takeAway h e.1) h) e := by
  intro l
  induction l with
  | nil => intro _ _ h; exact ⟨between_refl _ _, fun e he => by cases he⟩
  | cons x l ih =>
    intro hl ha h
    obtain ⟨h1, h2⟩ := ih ((List.sublist_cons_self x l).trans hl) (fun e he => ha e (List.mem_cons_of_mem _ he)) h
    simp only [List.foldr_cons]
    refine ⟨between_trans h1 (between_takeAway _ _ _), fun e he => ?_⟩
    have hea := ha e he
    rcases List.mem_cons.mp he with rfl | he
    · have : get (takeAway (l.foldr (fun e h => takeAway h e.1) h) e.1) e.1 = .absent ∨
          (get (takeAway (l.foldr (fun e h => takeAway h e.1) h) e.1) e.1).isDir = true := by
        unfold takeAway
        split
        · next hk => exact .inr (Bool.and_eq_true_iff.mp hk).1
        · exact .inl (by rw [get_remove]; simp)
      unfold Good
      rw [hea]
      exact this
    · have hg := h2 e he
      have hne : e.1 ≠ x.1 := by
        have := (List.pairwise_cons.mp ((hl.map (·.1)).nodup h0)).1 e.1 (List.mem_map_of_mem he)
        exact fun e => this e.symm
      have same : get (takeAway (l.foldr (fun e h => takeAway h e.1) h) x.1) e.1 =
          get (l.foldr (fun e h => takeAway h e.1) h) e.1 := by
        unfold takeAway
        split
        · rfl
        · rw [get_remove]; simp [hne]
      unfold Good at hg ⊢
      rw [same]; exact hg

theorem puts_come_back (saved : Home) (hs : Snapshot saved) (h0 : ∀ x ∈ saved, x.1 ≠ []) (gone : Home)
    (hgone : ∀ d ∈ gone, d ∈ saved ∧ d.2 = .absent) : ∀ (l before : Home),
    before ++ l = saved.filter (·.2 ≠ .absent) → ∀ h, Open saved h → (∀ d ∈ gone ++ before, Good h d) →
      Between saved h (l.foldl putBack h) ∧ ∀ d ∈ gone ++ before ++ l, Good (l.foldl putBack h) d := by
  intro l
  induction l with
  | nil => intro before _ h _ hg; exact ⟨between_refl _ _, by simpa using hg⟩
  | cons e l ih =>
    intro before heq h ho hg
    have hsub : (before ++ e :: l).Sublist saved := heq ▸ List.filter_sublist
    have mem : ∀ d ∈ before ++ e :: l, d ∈ saved ∧ d.2 ≠ .absent := by
      intro d hd
      rw [heq] at hd
      simpa using List.mem_filter.mp hd
    obtain ⟨he, hn⟩ := mem e (by simp)
    have hnames := (hsub.map (·.1)).nodup hs.names
    have horder := hs.order.sublist hsub
    rw [List.pairwise_append] at horder
    have ds : ∀ d ∈ gone ++ before, d ∈ saved ∧ d.1 ≠ e.1 ∧ Good h d := by
      intro d hd
      refine ⟨?_, fun heq1 => ?_, hg d hd⟩
      · rcases List.mem_append.mp hd with h | h
        · exact (hgone d h).1
        · exact (mem d (by simp [h])).1
      · rcases List.mem_append.mp hd with h | h
        · have := one_line saved hs.names d e (hgone d h).1 he heq1
          exact hn (this ▸ (hgone d h).2)
        · rw [List.map_append, List.nodup_append] at hnames
          exact hnames.2.2 d.1 (List.mem_map_of_mem h) e.1 (by simp) heq1
    have up : ∀ d ∈ saved, d.1 ∈ parents e.1 → d ∈ gone ++ before := by
      intro d hds hp
      have hdir := hs.tree e he hn d hds hp
      have absent : d.2 ≠ .absent := by intro h; rw [h] at hdir; cases hdir
      have : d ∈ before ++ e :: l := by rw [heq]; exact List.mem_filter.mpr ⟨hds, by simpa using absent⟩
      rcases List.mem_append.mp this with h | h
      · exact List.mem_append_right _ h
      · rcases List.mem_cons.mp h with rfl | h
        · exact absurd rfl (parent_is_shorter hp)
        · exact absurd hp ((List.pairwise_cons.mp horder.2.1).1 d h)
    obtain ⟨g1, g2⟩ := putBack_good saved h e (gone ++ before) hs h0 ho he hn ds up
    have hb := between_putBack saved h e he
    obtain ⟨r1, r2⟩ := ih (before ++ [e]) (by simpa using heq) (putBack h e) (open_between ho hb) (by
      intro d hd
      rw [← List.append_assoc] at hd
      rcases List.mem_append.mp hd with h | h
      · exact g2 d h
      · rw [List.mem_singleton.mp h]; exact g1)
    exact ⟨between_trans hb r1, by simpa using r2⟩

theorem get_setMode (h : Home) (e : Path × Node) (q : Path) :
    get (setMode h e) q = if q = e.1 ∧ (get h e.1).isDir = true then e.2 else get h q := by
  unfold setMode
  by_cases hd : (get h e.1).isDir = true
  · simp only [hd, ite_true, and_true]; exact get_set ..
  · simp [hd]

/-- The modes of the directories, last. -/
theorem modes_come_back (l : Home) (hd : ∀ e ∈ l, e.2.isDir = true) (hn : (l.map (·.1)).Nodup) (h : Home) :
    (∀ q, (get (l.foldr (fun e h => setMode h e) h) q).isDir = (get h q).isDir) ∧
    (∀ q, q ∉ l.map (·.1) → get (l.foldr (fun e h => setMode h e) h) q = get h q) ∧
    ∀ e ∈ l, (get h e.1).isDir = true → get (l.foldr (fun e h => setMode h e) h) e.1 = e.2 := by
  induction l with
  | nil => exact ⟨fun _ => rfl, fun _ _ => rfl, fun e he => by cases he⟩
  | cons x l ih =>
    have hx := List.nodup_cons.mp hn
    obtain ⟨i1, i2, i3⟩ := ih (fun e he => hd e (List.mem_cons_of_mem _ he)) hx.2
    simp only [List.foldr_cons, get_setMode, i1]
    refine ⟨fun q => ?_, fun q hq => ?_, fun e he hdir => ?_⟩
    · split
      · next hq => rw [hq.1, hd x (List.mem_cons_self ..), hq.2]
      · exact i1 q
    · have : q ≠ x.1 := fun e => hq (by simp [e])
      simp only [this, false_and, ite_false]
      exact i2 q fun h => hq (List.mem_cons_of_mem _ h)
    · rcases List.mem_cons.mp he with rfl | he
      · simp [hdir]
      · have : e.1 ≠ x.1 := fun heq => hx.1 (List.mem_map.mpr ⟨e, he, heq⟩)
        simp only [this, false_and, ite_false]
        exact i3 e he hdir

/-- **A rollback succeeds, and so puts back exactly what was saved**, from any
home at all, provided only that no file has come in the way of a folder that
was not saved itself. -/
theorem rollback_restores (saved h : Home) (hs : Snapshot saved) (h0 : ∀ x ∈ saved, x.1 ≠ []) (ho : Open saved h) :
    (rollback saved h).2 = true := by
  unfold rollback replace
  simp only [List.all_eq_true]
  intro e he
  generalize hg : saved.filter (fun e => decide (e.2 = .absent)) = gone
  have hgone : ∀ d ∈ gone, d ∈ saved ∧ d.2 = .absent := by
    intro d hd; rw [← hg] at hd; simpa using List.mem_filter.mp hd
  obtain ⟨b1, g1⟩ := absents_go saved hs.names gone (hg ▸ List.filter_sublist) (fun d hd => (hgone d hd).2) h
  obtain ⟨_, g2⟩ := puts_come_back saved hs h0 gone hgone _ [] (List.nil_append _) _ (open_between ho b1)
    (by simpa using g1)
  obtain ⟨m1, m2, m3⟩ := modes_come_back (saved.filter (·.2.isDir)) (fun e he => (List.mem_filter.mp he).2)
    ((List.filter_sublist.map _).nodup hs.names)
    ((saved.filter (·.2 ≠ .absent)).foldl putBack (gone.foldr (fun e h => takeAway h e.1) h))
  have good := g2 e (by
    by_cases ha : e.2 = .absent
    · rw [← hg]; simp [he, ha]
    · simp [he, ha])
  -- A file, a symlink and an absent path are no directory line.
  have single : ∀ d ∈ saved, d.1 = e.1 → d = e := fun d hds => one_line saved hs.names d e hds he
  have other : e.2.isDir = false → e.1 ∉ (saved.filter (·.2.isDir)).map (·.1) := by
    intro hnd hm
    obtain ⟨d, hd, heq⟩ := List.mem_map.mp hm
    obtain ⟨hds, hdd⟩ := List.mem_filter.mp hd
    rw [single d hds heq, hnd] at hdd; cases hdd
  unfold asSaved Good at *
  cases hn : e.2 with
  | absent => rw [hn] at good; simp only [m1]; rw [m2 _ (other (by rw [hn]; rfl))]; simpa using good
  | file m c => rw [hn] at good; rw [m2 _ (other (by rw [hn]; rfl))]; simpa using good
  | link t => rw [hn] at good; rw [m2 _ (other (by rw [hn]; rfl))]; simpa using good
  | dir m =>
    rw [hn] at good
    have := m3 e (List.mem_filter.mpr ⟨he, by rw [hn]; rfl⟩) good
    rw [hn] at this; rw [this]; simp

/-- **Killed at any point, a rollback is finished by running it again.** `h'`
is any home in which each path is as it was before, gone, a directory, or as
saved: that is every state a step leaves (`between_takeAway`,
`between_putBack`), also with half of an `rm -rf` done (`between_filter`). -/
theorem interrupted_rollback_finishes (saved h h' : Home) (hs : Snapshot saved) (h0 : ∀ x ∈ saved, x.1 ≠ [])
    (ho : Open saved h) (hb : Between saved h h') : (rollback saved h').2 = true :=
  rollback_restores saved h' hs h0 (open_between ho hb)

end Dotfiles.Rollback
