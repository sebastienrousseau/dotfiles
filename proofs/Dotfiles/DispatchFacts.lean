/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Dispatch

/-!
# What holds of every command line

Facts about the real table are checked over all of it by the kernel
(`decide`); facts about arguments hold for every list of words, by proof.
-/

namespace Dotfiles.Dispatch

open Dotfiles.Table (Row)

/-- The commands that run something, and those declared but not built. -/
def commands : List Row := real.commands.filter (·.a ≠ "")
def planned : List Row := real.commands.filter (·.a = "")

/-! ## Names do not clash -/

/-- A string as one number, which the kernel compares fast. -/
def code (s : String) : Nat := s.toList.foldl (fun n c => n * 1114112 + c.toNat) 0

def distinct : List Nat → Bool
  | [] => true
  | x :: xs => (xs.all fun y => !Nat.beq x y) && distinct xs

theorem nodup_of_distinct : ∀ l : List String, distinct (l.map code) = true → l.Nodup
  | [], _ => List.nodup_nil
  | x :: xs, h => by
    simp only [List.map_cons, distinct, Bool.and_eq_true, List.all_eq_true, List.mem_map, Bool.not_eq_true'] at h
    refine List.nodup_cons.mpr ⟨fun hx => ?_, nodup_of_distinct xs h.2⟩
    have := h.1 _ ⟨x, hx, rfl⟩
    simp at this

/-- **No name means two things**: every spelling is listed once, and no old
name is a domain or listed twice. -/
theorem names_are_distinct :
    ((real.domains ++ real.objects ++ real.commands).map (·.key)).Nodup ∧
      ((real.domains ++ real.aliases).map (·.key)).Nodup ∧ (real.runs.map (·.key)).Nodup :=
  ⟨nodup_of_distinct _ (by decide +kernel), nodup_of_distinct _ (by decide +kernel),
    nodup_of_distinct _ (by decide +kernel)⟩

/-- **No two commands run the same thing.** -/
theorem handlers_are_distinct : ((commands ++ real.runs).map (·.a)).Nodup :=
  nodup_of_distinct _ (by decide +kernel)

/-! ## Commands, with any arguments -/

theorem word_cons (a : String) (l : List String) : word (a :: l) 0 = a := rfl
theorem word_cons1 (a b : String) (l : List String) : word (a :: b :: l) 1 = b := rfl

theorem keyOk_of_record {l : List Row} {key : String} {r : Row} (h : record l key = some r) :
    keyOk key = true := by
  unfold record at h
  split at h
  · assumption
  · cases h

theorem starts_of_keyOk {key : String} (h : keyOk key = true) :
    key ≠ "" ∧ key ≠ "-V" ∧ key ≠ "--version" ∧ key ≠ "-v" ∧ starts key "@" = false := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · rintro rfl; revert h; decide +kernel
  · rintro rfl; revert h; decide +kernel
  · rintro rfl; revert h; decide +kernel
  · rintro rfl; revert h; decide +kernel
  · unfold keyOk at h
    unfold starts
    split at h
    · cases h
    · next c cs heq =>
      rw [heq]
      simp only [Bool.and_eq_true] at h
      have : c ≠ '@' := by rintro rfl; exact absurd h.1 (by decide)
      show List.isPrefixOf ['@'] (c :: cs) = false
      simp [List.isPrefixOf, Ne.symm this]

/-- What the second start does, for `dot help NAME`. -/
def second (t : Tables) (user : String → Bool) : List String → Outcome := step t user fun _ => .refused 70

/-- A line that starts with a domain's name is that domain's to resolve,
unless an old word whose time is over follows it. -/
theorem dispatch_domain {t : Tables} {user : String → Bool} {ws : List String} {d : Row}
    (h : record t.domains (word ws 0) = some d) (ho : oldWordStops t ws = false) :
    dispatch t user ws = domain t user (second t user) ws := by
  obtain ⟨h0, h1, h2, h3, h4⟩ := starts_of_keyOk (keyOk_of_record h)
  simp only [dispatch, step, h1, h2, h3, start]
  simp [h0, h4, h, ho, second]

/-- **An old word of a domain runs nothing once its time is over**, whatever
follows it: `dot ai dashboard` never becomes a prompt for a model. -/
theorem ended_word_runs_nothing {t : Tables} {user : String → Bool} {ws : List String} {d : Row}
    (h : record t.domains (word ws 0) = some d) (ho : oldWordStops t ws = true) :
    dispatch t user ws = .refused 127 := by
  obtain ⟨h0, h1, h2, h3, h4⟩ := starts_of_keyOk (keyOk_of_record h)
  simp only [dispatch, step, h1, h2, h3, start]
  simp [h0, h4, h, ho]

/-- Words that start like no old name are not stopped. -/
theorem oldWordStops_append {t : Tables} {ks : List String} (rest : List String) (hl : 1 < ks.length)
    (h : record t.aliases (word ks 0 ++ " " ++ word ks 1) = none) : oldWordStops t (ks ++ rest) = false := by
  have h0 : word (ks ++ rest) 0 = word ks 0 := by
    simp only [word, List.getD_eq_getElem?_getD, List.getElem?_append_left (Nat.lt_of_succ_lt hl)]
  have h1 : word (ks ++ rest) 1 = word ks 1 := by
    simp only [word, List.getD_eq_getElem?_getD, List.getElem?_append_left hl]
  simp [oldWordStops, h0, h1, h]

theorem longestGo_append (l : List Row) (rest : List String) :
    ∀ (ks : List String) (fuel : Nat) (key : String) (i : Nat) (best : String × Nat),
      (rest = [] ∨ someKey l (join (ks.foldl join key) (word rest 0)) = false) →
      longestGo l fuel key i best (ks ++ rest) = longestGo l fuel key i best ks := by
  intro ks
  induction ks with
  | nil =>
    intro fuel key i best h
    cases fuel with
    | zero => simp [longestGo]
    | succ n =>
      cases rest with
      | nil => simp [longestGo]
      | cons r rs =>
        rcases h with h | h
        · cases h
        · simp only [List.foldl, word, List.getD_cons_zero] at h
          simp [longestGo, h]
  | cons k ks ih =>
    intro fuel key i best h
    cases fuel with
    | zero => simp [longestGo]
    | succ n =>
      simp only [List.cons_append, longestGo]
      split
      · exact ih _ _ _ _ h
      · rfl

theorem longest_append (l : List Row) (ks rest : List String)
    (h : rest = [] ∨ someKey l (join (joined ks) (word rest 0)) = false) :
    longest l (ks ++ rest) = longest l ks :=
  longestGo_append l rest ks 6 "" 0 ("", 0) h

theorem helpFlag_append (ks rest : List String) (h : ks.all fun w => w ≠ "--" && w ≠ "--help" && w ≠ "-h") :
    helpFlag (ks ++ rest) = helpFlag rest := by
  induction ks with
  | nil => rfl
  | cons k ks ih =>
    simp only [List.all_cons, Bool.and_eq_true, decide_eq_true_eq] at h
    have := ih h.2
    simp only [helpFlag] at this ⊢
    rw [List.cons_append, List.takeWhile_cons_of_pos (by simp [h.1.1.1]), List.any_cons, this]
    simp [h.1.1.2, h.1.2]

/-! ## The options every command takes -/

theorem helpFlag_cons (w : String) (ws : List String) :
    helpFlag (w :: ws) = (w ≠ "--" && (w = "--help" || w = "-h" || helpFlag ws)) := by
  by_cases h : w = "--" <;> simp [helpFlag, h]

/-- Taking them out hides no `--help`. -/
theorem helpFlag_keptGo (t : Tables) (key : String) (pass : Bool) :
    ∀ (ws : List String) (skip : Bool), helpFlag (keptGo t key pass skip ws) = helpFlag ws := by
  intro ws
  induction ws with
  | nil => intro skip; cases skip <;> rfl
  | cons w ws ih =>
    intro skip
    cases skip with
    | true => simp only [keptGo, helpFlag_cons, ih]
    | false =>
      simp only [keptGo]
      split
      · rfl
      · split
        · split
          · split
            · next hc =>
              have : w ≠ "--" ∧ w ≠ "--help" ∧ w ≠ "-h" := by
                refine ⟨?_, ?_, ?_⟩ <;> rintro rfl <;> revert hc <;> decide +kernel
              simp [helpFlag_cons, ih, this]
            · simp only [helpFlag_cons, ih]
          · simp only [helpFlag_cons, ih]
        · split
          · rfl
          · simp only [helpFlag_cons, ih]

theorem helpFlag_kept (t : Tables) (key : String) (ws : List String) : helpFlag (kept t key ws) = helpFlag ws :=
  helpFlag_keptGo t key _ ws false

theorem keptGo_id (t : Tables) (key : String) (pass : Bool) :
    ∀ (ws : List String) (skip : Bool), (∀ w ∈ ws, common w = false) → keptGo t key pass skip ws = ws := by
  intro ws
  induction ws with
  | nil => intro skip _; cases skip <;> rfl
  | cons w ws ih =>
    intro skip h
    have hw := h w (by simp)
    have hs := fun skip => ih skip fun v hv => h v (by simp [hv])
    cases skip with
    | true => simp only [keptGo, hs]
    | false =>
      simp only [keptGo, hs, hw, Bool.false_eq_true, ite_false]
      split
      · rfl
      · split
        · split <;> rfl
        · split <;> rfl

/-- **Words without one of them are not touched.** -/
theorem kept_id (t : Tables) (key : String) (ws : List String) (h : ∀ w ∈ ws, common w = false) :
    kept t key ws = ws := keptGo_id t key _ ws false h

/-- A word that is no option stays, and stays first. -/
theorem kept_cons {t : Tables} {key v : String} {rest : List String} (hv : noVerb v = false) :
    ∃ more, kept t key (v :: rest) = v :: more := by
  simp only [noVerb, Bool.or_eq_false_iff] at hv
  simp only [kept, keptGo, hv.2, Bool.false_and, Bool.false_eq_true, ite_false]
  split
  · exact ⟨_, rfl⟩
  · split <;> exact ⟨_, rfl⟩

/-- What the kernel checks of each command `r` of domain `d`: it is found
whole, nothing shorter or older hides it, and it runs its own words. -/
def sound (r : Row) : Bool :=
  let ks := words r.key
  let d := word ks 0
  0 < ks.length && joined ks = r.key &&
    longest real.commands ks = (r.a, ks.length) && decide ((longest real.runs ks).2 < ks.length) &&
    (ks.all fun w => w ≠ "--" && w ≠ "--help" && w ≠ "-h") &&
    d ≠ "" && d ≠ "-V" && d ≠ "--version" && d ≠ "-v" && !starts d "@" && (record real.domains d).isSome &&
    r.a ≠ "" && words r.a = ("@" ++ d) :: ks.tail && starts ("@" ++ d) "@" &&
    String.ofList (("@" ++ d).toList.drop 1) = d &&
    record real.commands r.key = some r

theorem commands_are_sound : ∀ r ∈ commands, sound r = true := by decide +kernel

/-- No command is spelled like an old name. -/
theorem commands_are_no_old_names :
    ∀ r ∈ commands, 1 < (words r.key).length ∧
      record real.aliases (word (words r.key) 0 ++ " " ++ word (words r.key) 1) = none := by decide +kernel

/-- No longer spelling starts with these words. -/
def ends (key : String) (rest : List String) : Prop :=
  rest = [] ∨ (someKey real.commands (join key (word rest 0)) = false ∧
    someKey real.runs (join key (word rest 0)) = false)

/-- The lock a command runs under: its domain's when it writes, unless its
manifest says `lock = false`. -/
def expectedLock (r : Row) : Option String :=
  if (r.b = "write" || r.b = "destructive") && (record real.nolocks r.key).isNone then
    some (word (words r.key) 0)
  else none

/-- **Every command reaches its own handler, with whatever arguments follow
it, unchanged and in order**, but for the options that every command takes
(`kept`), and a command that writes holds its domain's lock. No user command
can take its place. The one exception is an option its manifest does not
declare: then nothing runs, and the exit code is 64. -/
theorem command_runs_its_handler_or_refuses (user : String → Bool) (r : Row) (hr : r ∈ commands)
    (rest : List String) (hh : helpFlag rest = false) (hn : ends r.key rest) :
    dispatch real user (words r.key ++ rest) =
      if refuses real r.key (kept real r.key rest) then .refused 64
      else .entry (word (words r.key) 0) ((words r.key).tail ++ kept real r.key rest) (expectedLock r) := by
  have hs := commands_are_sound r hr
  simp only [sound, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hs
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨hlen, hjoin⟩, hcmd⟩, hrun⟩, hplain⟩, h0⟩, h1⟩, h2⟩, h3⟩, h4⟩, hdom⟩, hne⟩, hwords⟩, hat⟩,
    hdrop⟩, hrec⟩ := hs
  have hw : word (words r.key ++ rest) 0 = word (words r.key) 0 := by
    simp only [word, List.getD_eq_getElem?_getD, List.getElem?_append_left hlen]
  have hf : helpFlag (words r.key ++ rest) = false := by rw [helpFlag_append _ _ hplain, hh]
  have hc : longest real.commands (words r.key ++ rest) = (r.a, (words r.key).length) := by
    rw [longest_append _ _ _ (hn.imp id fun h => by rw [hjoin]; exact h.1), hcmd]
  have hu : longest real.runs (words r.key ++ rest) = longest real.runs (words r.key) :=
    longest_append _ _ _ (hn.imp id fun h => by rw [hjoin]; exact h.2)
  have hb : resolve real (words r.key ++ rest) = ⟨r.a, (words r.key).length, some r, (r.key, (words r.key).length)⟩ := by
    have : built real (words r.key ++ rest) = ⟨r.a, (words r.key).length, some r, (r.key, (words r.key).length)⟩ := by
      simp only [built, hc, hu, hrun, ite_true, List.take_left, hjoin, hrec]
    simp only [resolve, this, hlen, ite_true]
  have ha : helpFlag ((words r.key).tail ++ kept real r.key rest) = false := by
    rw [helpFlag_append _ _ (by
      cases hk : words r.key with
      | nil => rfl
      | cons a b => rw [hk] at hplain; simp only [List.all_cons, Bool.and_eq_true] at hplain; exact hplain.2),
      helpFlag_kept, hh]
  have hl : lockOf real (word (words r.key ++ rest) 0) ⟨r.a, (words r.key).length, some r, (r.key, (words r.key).length)⟩ = expectedLock r := by
    rw [hw]; rfl
  obtain ⟨d, hdd⟩ := Option.isSome_iff_exists.mp hdom
  have hold := commands_are_no_old_names r hr
  rw [dispatch_domain (d := d) (by rw [hw]; exact hdd) (oldWordStops_append rest hold.1 hold.2)]
  have hkey : r.key ≠ "" := by rintro e; rw [e] at hlen; revert hlen; decide
  have ht : tidy real (words r.key ++ rest) ⟨r.a, (words r.key).length, some r, (r.key, (words r.key).length)⟩ =
      words r.key ++ kept real r.key rest := by
    have : max 1 (words r.key).length = (words r.key).length := by omega
    simp only [tidy, this, hkey, ne_eq, not_false_eq_true, ite_true, List.take_left, List.drop_left]
  simp only [domain, hf, hb, ht, hl, hwords, finish, Bool.false_and, Bool.false_eq_true, ite_false, hne, ne_eq,
    not_false_eq_true, ite_true, List.drop_left, List.cons_append, word_cons, List.tail_cons, ha, hat, hdrop,
    badOption, hkey, Option.isSome_some]

/-- **Every command reaches its own handler** when its options are its own. -/
theorem command_runs_its_handler (user : String → Bool) (r : Row) (hr : r ∈ commands) (rest : List String)
    (hh : helpFlag rest = false) (hn : ends r.key rest) (hc : ∀ w ∈ rest, common w = false)
    (ho : refuses real r.key rest = false) :
    dispatch real user (words r.key ++ rest) =
      .entry (word (words r.key) 0) ((words r.key).tail ++ rest) (expectedLock r) := by
  rw [command_runs_its_handler_or_refuses user r hr rest hh hn, kept_id _ _ _ hc, ho]; rfl

/-- **Every command takes the options that are every command's**, and runs as
it does without them. -/
theorem every_command_takes_the_common_options :
    ∀ r ∈ commands, ∀ o ∈ ["-q", "--quiet", "--plain", "--no-color", "--no-motion"],
      optionKnown real r.key o = none → kept real r.key [o] = [] := by
  intro r _ o ho hu
  have all : ∀ o ∈ ["-q", "--quiet", "--plain", "--no-color", "--no-motion"],
      o ≠ "--" ∧ starts o "-" = true ∧ o ≠ "-" ∧ common o = true := by decide +kernel
  have h := all o ho
  simp [kept, keptGo, h.1, h.2.1, h.2.2.1, h.2.2.2, hu]

/-- **An option that a command does not declare runs nothing**, whatever
stands around it: a mistyped `--dry-run` cannot do what it was to preview. -/
theorem undeclared_option_runs_nothing (user : String → Bool) (r : Row) (hr : r ∈ commands) (rest : List String)
    (hh : helpFlag rest = false) (hn : ends r.key rest) (ho : refuses real r.key (kept real r.key rest) = true) :
    dispatch real user (words r.key ++ rest) = .refused 64 := by
  rw [command_runs_its_handler_or_refuses user r hr rest hh hn, ho]; rfl

/-- What `refuses` finds, for a command that hands no words on: an option no
record declares, behind any plain words. -/
theorem refuses_undeclared (t : Tables) (key w : String) (before rest : List String)
    (hp : record t.passes key = none) (hb : before.all fun b => !starts b "-") (hw : starts w "-" = true)
    (h1 : w ≠ "-") (h2 : w ≠ "--") (hu : optionKnown t key w = none) :
    refuses t key (before ++ w :: rest) = true := by
  simp only [refuses, hp]
  induction before with
  | nil => simp [meetsUnknown, h1, h2, hw, hu]
  | cons b bs ih =>
    simp only [List.all_cons, Bool.and_eq_true, Bool.not_eq_true'] at hb
    have hne : b ≠ "--" := by rintro rfl; exact absurd hb.1 (by decide +kernel)
    simp [meetsUnknown, hne, hb.1, ih hb.2]

/-- What follows `--` is never an option. -/
theorem after_dashes_nothing_is_refused (t : Tables) (key : String) (rest : List String) :
    refuses t key ("--" :: rest) = false := by
  simp only [refuses]
  split <;> simp [meetsUnknown]

/-- **Every option a manifest declares is taken**, in both spellings and with
its value, by a command that is built. -/
theorem declared_options_are_taken :
    ∀ o ∈ real.options, let value := if o.c = "" then [] else ["-1"]
      refuses real o.key (("--" ++ o.a) :: value) = false ∧
      (o.b = "" ∨ refuses real o.key (("-" ++ o.b) :: value) = false) := by
  decide +kernel

/-- **No command starts with an option that lacks its value**, unless another
program reads its options. Before 0.2.584 `dot ui select --prompt` never
ended, and nine others stopped half way. -/
theorem a_value_is_never_missing :
    ∀ o ∈ real.options, o.c ≠ "" → (record real.passes o.key).map (·.a) ≠ some "options" →
      refuses real o.key ["--" ++ o.a] = true ∧ (o.b = "" ∨ refuses real o.key ["-" ++ o.b] = true) := by
  decide +kernel

/-- Without arguments, for all of them at once. -/
theorem command_alone_runs_its_handler (r : Row) (hr : r ∈ commands) :
    dispatch real noUser (words r.key) =
      .entry (word (words r.key) 0) (words r.key).tail (expectedLock r) := by
  have ho : refuses real r.key [] = false := by simp only [refuses]; split <;> simp [meetsUnknown]
  have := command_runs_its_handler noUser r hr [] rfl (.inl rfl) (by simp) ho
  simpa using this

/-! ## Old names -/

/-- **A removed name runs nothing and exits 127**, whatever follows it, in
any table: no plugin or user command can bring it back. -/
theorem removed_name_runs_nothing (t : Tables) (user : String → Bool) (ws : List String) (r : Row)
    (ha : record t.aliases (word ws 0) = some r) (hk : r.a = "removed")
    (hd : record t.domains (word ws 0) = none) : dispatch t user ws = .refused 127 := by
  obtain ⟨h0, h1, h2, h3, h4⟩ := starts_of_keyOk (keyOk_of_record ha)
  have : (r.a = "shortcut") = False := by rw [hk]; decide
  simp only [dispatch, step, h1, h2, h3, start]
  simp [h0, h4, hd, ha, hk]

/-- **A deprecated name still runs**: it is an old word of a domain, whose
release is still to come. -/
theorem deprecated_names_still_run :
    ∀ r ∈ real.aliases, r.a = "removed" ∨ r.a = "shortcut" ∨
      (r.a = "deprecated" ∧ (record real.domains (word (words r.key) 0)).isSome ∧
        oldWordStops real (words r.key) = false ∧ dispatch real noUser (words r.key) ≠ .refused 127) := by
  decide +kernel

/-- **An old name leads to its replacement in one step**: the words it names
are current ones, never another old name, so there is no loop, and they run
or list something. -/
theorem old_name_leads_to_a_current_one :
    ∀ r ∈ real.aliases,
      record real.aliases (word (words r.b) 0) = none ∧
        ((record real.domains (word (words r.b) 0)).isSome ∨ word (words r.b) 0 = "help") ∧
        dispatch real noUser (words r.b) ≠ .refused 127 := by
  decide +kernel

/-- A shortcut does what its target does, whatever follows it. -/
theorem shortcut_is_its_target (user : String → Bool) (r : Row) (hr : r ∈ real.aliases) (hk : r.a = "shortcut")
    (rest : List String) :
    dispatch real user (r.key :: rest) = dispatch real user (words r.b ++ rest) := by
  have key : ∀ r ∈ real.aliases, r.a = "shortcut" →
      record real.aliases r.key = some r ∧ record real.domains r.key = none ∧ 1 < (words r.b).length ∧
        (record real.domains (word (words r.b) 0)).isSome ∧
        record real.aliases (word (words r.b) 0 ++ " " ++ word (words r.b) 1) = none := by decide +kernel
  obtain ⟨ha, hd, hl, ht, hold⟩ := key r hr hk
  obtain ⟨h0, h1, h2, h3, h4⟩ := starts_of_keyOk (keyOk_of_record ha)
  have hw : word (words r.b ++ rest) 0 = word (words r.b) 0 := by
    simp only [word, List.getD_eq_getElem?_getD, List.getElem?_append_left (Nat.lt_of_succ_lt hl)]
  obtain ⟨d, hdom⟩ := Option.isSome_iff_exists.mp ht
  rw [dispatch_domain (ws := words r.b ++ rest) (d := d) (by rw [hw]; exact hdom) (oldWordStops_append rest hl hold)]
  simp only [dispatch, step, word_cons, h1, h2, h3, start]
  simp [h0, h4, hd, ha, hk, word_cons, second]

/-! ## What is not a command -/

/-- **An unknown word runs nothing and exits 127**, whatever follows it. -/
theorem unknown_word_runs_nothing (t : Tables) (user : String → Bool) (w : String) (rest : List String)
    (hflags : w ≠ "" ∧ w ≠ "-V" ∧ w ≠ "--version" ∧ w ≠ "-v" ∧ w ≠ "help")
    (hdom : record t.domains w = none) (halias : record t.aliases w = none)
    (hroute : t.routes.find? (·.1 = w) = none) (huser : user w = false) :
    dispatch t user (w :: rest) = .refused 127 := by
  obtain ⟨h0, h1, h2, h3, h4⟩ := hflags
  have e : word (w :: rest) 0 = w := rfl
  obtain ⟨more, hm⟩ : ∃ more, (if w = "help" || w = "version" then w :: kept t w rest else w :: rest) = w :: more := by
    split <;> exact ⟨_, rfl⟩
  have e' : word (w :: more) 0 = w := rfl
  simp only [dispatch, step, e, h1, h2, h3, start, List.tail_cons, ite_false, hm]
  by_cases hs : starts w "@" <;> simp [e', h0, h4, hs, hdom, halias, finish, runRoute, hroute, huser]

/-- The name of a plugin entry is the resolver's own: typed, it runs nothing. -/
theorem entry_name_is_refused (t : Tables) (user : String → Bool) (w : String) (rest : List String)
    (h : starts w "@" = true) : dispatch t user (w :: rest) = .refused 127 := by
  have n0 : w ≠ "" := by rintro rfl; revert h; decide +kernel
  have n1 : w ≠ "-V" := by rintro rfl; revert h; decide +kernel
  have n2 : w ≠ "--version" := by rintro rfl; revert h; decide +kernel
  have n3 : w ≠ "-v" := by rintro rfl; revert h; decide +kernel
  have e : word (w :: rest) 0 = w := rfl
  simp [dispatch, step, start, e, n0, n1, n2, n3, h]

theorem joined_nil : joined [] = "" := rfl

/-- Words after a word that is no option are not checked for the domain. -/
theorem no_bad_option {t : Tables} {d v : String} {rest : List String} {run : String} {used : Nat} {c : Option Row}
    (hv : noVerb v = false) : badOption t (d :: v :: rest) ⟨run, used, c, ("", 0)⟩ = false := by
  simp only [noVerb, Bool.or_eq_false_iff] at hv
  simp [badOption, word_cons1, hv.2]

/-- Behind such a word too, the common options are taken out. -/
theorem tidy_unspelled (t : Tables) (d v : String) (rest : List String) (run : String) {used : Nat}
    (c : Option Row) (hu : used ≤ 1) :
    tidy t (d :: v :: rest) ⟨run, used, c, ("", 0)⟩ = d :: kept t (ownCommand t d) (v :: rest) := by
  have : max 1 used = 1 := by omega
  simp [tidy, this, word_cons]

/-- The domains whose entry takes no word its table lacks. -/
def closed : List Row := real.domains.filter (·.b = "")

theorem longest_none (l : List Row) (d v : String) (rest : List String) (hj : join "" d = d)
    (hd : ((record l d).map (·.a)).getD "" = "") (hv : someKey l (join d v) = false) :
    longest l (d :: v :: rest) = ("", 0) := by
  simp only [longest, longestGo, hj, hv, Bool.false_eq_true, ite_false]
  split
  · split
    · next r hr => rw [hr] at hd; simp only [Option.map_some, Option.getD_some] at hd; simp [hd]
    · rfl
  · rfl

/-- **An unknown verb runs nothing and exits 127** in each domain that lists
all its words, whatever follows it. The other domains hand such a word to
their plugin (`unknown_verb_goes_to_the_plugin`). -/
theorem unknown_verb_runs_nothing (user : String → Bool) (r : Row) (hr : r ∈ closed) (v : String)
    (rest : List String) (hv : noVerb v = false) (hh : helpFlag (r.key :: v :: rest) = false)
    (hc : someKey real.commands (join r.key v) = false) (hu : someKey real.runs (join r.key v) = false)
    (ho : record real.objects (join r.key v) = none) :
    dispatch real user (r.key :: v :: rest) = .refused 127 := by
  have key : ∀ r ∈ closed, record real.domains r.key = some r ∧ r.b = "" ∧ join "" r.key = r.key ∧
      ((record real.commands r.key).map (·.a)).getD "" = "" ∧ ((record real.runs r.key).map (·.a)).getD "" = "" ∧
      real.routes.find? (·.1 = r.key) = none ∧ starts "" "@" = false := by decide +kernel
  obtain ⟨hd, hb, hj, h5, h6, h7, h8⟩ := key r hr
  have b0 : built real (r.key :: v :: rest) = nothing := by
    simp [built, longest_none real.commands r.key v rest hj h5 hc, longest_none real.runs r.key v rest hj h6 hu, nothing, joined_nil]
  have rs : resolve real (r.key :: v :: rest) = nothing := by
    simp [resolve, b0, word_cons, word_cons1, hv, ho, hd, hb, nothing]
  obtain ⟨more, hm⟩ := kept_cons (t := real) (key := ownCommand real r.key) (rest := rest) hv
  cases hold : oldWordStops real (r.key :: v :: rest) with
  | true => exact ended_word_runs_nothing (d := r) (by rw [word_cons]; exact hd) hold
  | false =>
  rw [dispatch_domain (d := r) (by rw [word_cons]; exact hd) hold]
  simp only [word_cons, hd, domain, hh, rs, nothing, finish, tidy_unspelled _ _ _ _ _ _ (Nat.zero_le 1), hm, no_bad_option hv,
    Option.map_some, Option.getD_some, hb, h8, runRoute, List.tail_cons]
  have h4 := (starts_of_keyOk (keyOk_of_record hd)).2.2.2.2
  simp [word_cons, h4, h7, hv]

/-- A domain with a fallback gives its plugin the words its table does not
know, unchanged but for the options every command takes; an old word whose
time is over is not one of them. -/
theorem unknown_verb_goes_to_the_plugin (user : String → Bool) (r : Row) (hr : r ∈ real.domains)
    (hopen : r.b ≠ "") (v : String) (rest : List String) (hv : noVerb v = false)
    (hh : helpFlag (r.key :: v :: rest) = false) (hc : someKey real.commands (join r.key v) = false)
    (hu : someKey real.runs (join r.key v) = false) (ho : record real.objects (join r.key v) = none)
    (hold : oldWordStops real (r.key :: v :: rest) = false) :
    dispatch real user (r.key :: v :: rest) = .entry r.key (kept real (ownCommand real r.key) (v :: rest)) none := by
  have key : ∀ r ∈ real.domains, r.b ≠ "" → record real.domains r.key = some r ∧ words r.b = [r.b] ∧
      join "" r.key = r.key ∧ ((record real.commands r.key).map (·.a)).getD "" = "" ∧
      ((record real.runs r.key).map (·.a)).getD "" = "" ∧ starts r.b "@" = true ∧
      String.ofList (r.b.toList.drop 1) = r.key ∧ (r.key ≠ "--" ∧ r.key ≠ "--help" ∧ r.key ≠ "-h") := by
    decide +kernel
  obtain ⟨hd, hw, hj, h5, h6, h7, h8, h9⟩ := key r hr hopen
  have b0 : built real (r.key :: v :: rest) = nothing := by
    simp [built, longest_none real.commands r.key v rest hj h5 hc, longest_none real.runs r.key v rest hj h6 hu, nothing, joined_nil]
  have rs : resolve real (r.key :: v :: rest) = ⟨r.b, 1, none, ("", 0)⟩ := by
    simp [resolve, b0, word_cons, word_cons1, hv, ho, hd, hopen, hc, nothing]
  have hf : helpFlag (v :: rest) = false := by
    rw [← helpFlag_append [r.key] (v :: rest) (by simp [h9]), List.singleton_append, hh]
  have hk : helpFlag (kept real (ownCommand real r.key) (v :: rest)) = false := by rw [helpFlag_kept, hf]
  obtain ⟨more, hm⟩ := kept_cons (t := real) (key := ownCommand real r.key) (rest := rest) hv
  rw [hm] at hk ⊢
  rw [dispatch_domain (d := r) (by rw [word_cons]; exact hd) hold]
  simp only [word_cons, domain, hh, rs, hw, finish, tidy_unspelled _ _ _ _ _ _ (Nat.le_refl 1), hm, no_bad_option hv, List.drop_succ_cons, List.drop_zero, List.singleton_append,
    List.tail_cons, h7, hk, h8, lockOf]
  simp [hopen]

/-- **A planned command runs nothing and exits 127**. -/
theorem planned_command_runs_nothing : ∀ r ∈ planned, dispatch real noUser (words r.key) = .refused 127 := by
  decide +kernel

/-! ## Help and the version -/

/-- **`dot --version` and `dot -V` print and start nothing**, whatever
follows. -/
theorem version_flag_only_shows (t : Tables) (user : String → Bool) (rest : List String) :
    dispatch t user ("--version" :: rest) = .shown ∧ dispatch t user ("-V" :: rest) = .shown := by
  constructor <;> simp [dispatch, step, word]

/-- **`dot`, `dot help`, `dot version` and the help of every domain, object
and command only print.** -/
theorem help_and_version_only_show :
    (∀ ws ∈ [[], ["help"], ["--help"], ["-h"], ["help", "all"], ["help", "--help"],
      ["help", "-h"], ["version"]], dispatch real noUser ws = .shown) ∧
    ∀ r ∈ real.domains ++ real.objects ++ commands, dispatch real noUser ("help" :: words r.key) = .shown := by
  decide +kernel

end Dotfiles.Dispatch
