/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# The commands of dot config that hand something on

`cmd_sync`, `cmd_add` and `cmd_edit` of `plugins/config/libexec/config.sh`,
`cmd_init` of `init.sh`, `scripts/ops/bundle-restore.sh`
(`dot config import`) and `git-ai-commit` (`dot config save`).
-/

namespace Dotfiles.Config

/-! ## dot config sync -/

inductive Route
  | apply (words : List String)
  | diff (words : List String)
  | update (words : List String)
  /-- `--pull` applies and `--check` must not: nothing runs. -/
  | refused
  deriving DecidableEq, Repr

def isCheck (w : String) : Bool := w = "--check" || w = "-c"

/-- `cmd_sync` -/
def sync (words : List String) : Route :=
  let rest := words.filter fun w => !(isCheck w || w = "--pull")
  match words.contains "--pull", words.any isCheck with
  | true, true => .refused
  | true, false => .update rest
  | false, true => .diff rest
  | false, false => .apply rest

/-- What runs only looks, or nothing runs. -/
def looks : Route → Bool
  | .diff _ | .refused => true
  | .apply _ | .update _ => false

/-- **`--check` changes nothing**, with `--pull` beside it, before or after
it, too: the two together are refused. -/
theorem check_only_looks (words : List String) (h : words.any isCheck = true) : looks (sync words) = true := by
  unfold sync
  cases hp : words.contains "--pull" <;> simp [h, looks]

/-- The words it hands on. -/
def handed : Route → List String
  | .apply ws | .diff ws | .update ws => ws
  | .refused => []

/-- **No word is lost or made up**: but for `--pull` and `--check`, what runs
gets every word you typed, in its order, and neither of those two, which
`chezmoi` would take for something else. -/
theorem sync_hands_on_every_word (words : List String) (h : sync words ≠ .refused) :
    handed (sync words) = words.filter fun w => !(isCheck w || w = "--pull") := by
  unfold sync at h ⊢
  cases hp : words.contains "--pull" <;> cases hc : words.any isCheck <;> simp_all [handed]

/-! ## dot config add and dot config edit -/

inductive Handed | usage | unmanaged (word : String) | folder | words (ws : List String)
  deriving DecidableEq, Repr

/-- `cmd_add` -/
def add (words : List String) : Handed :=
  if words.headD "" = "" then .usage else .words words

/-- **chezmoi adds the files that were named, or nothing.** -/
theorem add_hands_on_what_was_named (words ws : List String) (h : add words = .words ws) : ws = words ∧ ws ≠ [] := by
  unfold add at h
  split at h
  · cases h
  · next hn => cases h; exact ⟨rfl, by rintro rfl; exact hn rfl⟩

/-- `cmd_edit`; `managed`: chezmoi knows the source of this file. -/
def edit (managed : String → Bool) (words : List String) : Handed :=
  if words.isEmpty then .folder
  else match words.find? (!managed ·) with
    | some w => .unmanaged w
    | none => .words words

/-- **The editor opens the sources of the files that were named, or nothing**:
one that is not managed stops it for all, and is named. -/
theorem edit_opens_what_was_named (managed : String → Bool) (words ws : List String)
    (h : edit managed words = .words ws) : ws = words ∧ ∀ w ∈ ws, managed w = true := by
  unfold edit at h
  split at h
  · cases h
  · split at h
    · cases h
    · next hn => cases h; exact ⟨rfl, by simpa using hn⟩

/-! ## dot config save -/

/-- What the person does when the message is shown: a key (Enter is none), or
nothing at all, as with no terminal. -/
inductive Reply | silence | enter | key (c : Char)
  deriving DecidableEq, Repr

def agrees : Reply → Bool
  | .silence => false
  | .enter => true
  | .key c => c = 'y' || c = 'Y'

def knows : List String := ["claude", "aider", "agy", "sgpt", "ollama"]

/-- A line that only opens or closes a block of code. -/
def fence (l : String) : Bool :=
  "```".toList.isPrefixOf l.toList && (l.toList.drop 3).all fun c => 'a' ≤ c && c ≤ 'z'

/-- The lines of an answer that make the message. -/
def clean (answer : List String) : List String :=
  let kept := ((answer.filter (!fence ·)).dropWhile (· = "")).take 40
  (kept.reverse.dropWhile (· = "")).reverse

/-- `git-ai-commit`: the message of the commit, if there is one. `answer`: none
when the agent failed. `edited`: what the editor left, with `--edit`. -/
def save (staged : Bool) (agent : String) (answer : Option (List String)) (edited : Option (List String))
    (reply : Reply) : Option (List String) :=
  if !knows.contains agent || !staged then none
  else match answer with
    | none => none
    | some a =>
      if (clean a).isEmpty then none
      else
        let message := edited.getD (clean a)
        if message.isEmpty || !agrees reply then none else some message

/-- **Nothing is committed that you did not agree to**: a commit has what you
staged, under the message that was shown, or what you made of it in the
editor; and there is none after a silence, or when the agent failed. -/
theorem a_commit_is_agreed_to (staged : Bool) (agent : String) (answer : Option (List String))
    (edited : Option (List String)) (reply : Reply) (message : List String)
    (h : save staged agent answer edited reply = some message) :
    staged = true ∧ agrees reply = true ∧ message ≠ [] ∧ ∃ a, answer = some a ∧ message = edited.getD (clean a) := by
  unfold save at h
  split at h
  · cases h
  · next h1 =>
    cases answer with
    | none => cases h
    | some a =>
      dsimp only at h
      split at h
      · cases h
      · split at h
        · cases h
        · next h2 =>
          cases h
          simp only [Bool.or_eq_true, Bool.not_eq_true', not_or, Bool.not_eq_false, List.isEmpty_iff] at h1 h2
          exact ⟨h1.2, h2.2, h2.1, a, rfl, rfl⟩

/-- Every line of that message is one the agent wrote. -/
theorem a_message_adds_nothing (answer : List String) (l : String) (h : l ∈ clean answer) : l ∈ answer := by
  unfold clean at h
  have h := (List.dropWhile_sublist _).mem (List.mem_reverse.mp h)
  have h := (List.dropWhile_sublist _).mem (List.mem_of_mem_take (List.mem_reverse.mp h))
  exact (List.mem_filter.mp h).1

/-! ## dot config init -/

structure Ask where
  who : String := ""
  look : Bool := false
  trust : Bool := false
  apply : Bool := true
  force : Bool := false
  deriving DecidableEq, Repr

inductive Said | help | wrong | ask (a : Ask)
  deriving DecidableEq, Repr

def named (a : Ask) (w : String) : Option Ask := if a.who = "" then some { a with who := w } else none

/-- After `--` every word is a name. -/
def names (a : Ask) : List String → Said
  | [] => .ask a
  | w :: ws => match named a w with
    | none => .wrong
    | some a => names a ws

/-- `_init_parse` -/
def parse (a : Ask) : List String → Said
  | [] => .ask a
  | w :: ws =>
    if w = "--dry-run" || w = "-n" then parse { a with look := true } ws
    else if w = "--yes" || w = "-y" then parse { a with trust := true } ws
    else if w = "--no-apply" then parse { a with apply := false } ws
    else if w = "--force" || w = "-f" then parse { a with force := true } ws
    else if w = "--help" || w = "-h" then .help
    else if w = "--" then names a ws
    else if w.toList.head? = some '-' then .wrong
    else match named a w with
      | none => .wrong
      | some a => parse a ws

def word (cs : List Char) : Bool := !cs.isEmpty && cs.all fun c => c.isAlphanum || c = '.' || c = '_' || c = '-'

def startsWith (p : String) (w : String) : Bool := p.toList.isPrefixOf w.toList

/-- `_init_resolve_url` -/
def address (w : String) : Option String :=
  if startsWith "http://" w then none
  else if startsWith "https://" w || (startsWith "git@" w && w.toList.contains ':') then some w
  else match w.splitOn "/" with
    | [u] => if word u.toList then some ("https://github.com/" ++ (u ++ "/dotfiles.git")) else none
    | [u, r] => if word u.toList && word r.toList then some ("https://github.com/" ++ (w ++ ".git")) else none
    | _ => none

/-- What is in the source folder. -/
inductive Source | free | emptyFolder | there
  deriving DecidableEq, Repr

inductive Init
  | help
  | wrong
  | preview (url : String)
  /-- Something is there, and nobody said `--force`. -/
  | taken
  | untrusted
  /-- `aside`: what was there is moved to a name of its own first. -/
  | run (url : String) (aside apply : Bool)
  deriving DecidableEq, Repr

/-- `cmd_init` -/
def init (words : List String) (source : Source) (agreed : Bool) : Init :=
  match parse {} words with
  | .help => .help
  | .wrong => .wrong
  | .ask a => match address a.who with
    | none => .wrong
    | some url =>
      if a.look then .preview url
      else if source ≠ .free && !a.force then .taken
      else if !(a.trust || agreed) then .untrusted
      else .run url (source = .there) a.apply

theorem parse_keeps_look (ws : List String) (a b : Ask) (hd : "--" ∉ ws)
    (hl : a.look = true ∨ "--dry-run" ∈ ws ∨ "-n" ∈ ws) (h : parse a ws = .ask b) : b.look = true := by
  induction ws generalizing a with
  | nil => cases h; simpa using hl
  | cons w ws ih =>
    simp only [List.mem_cons, not_or] at hd hl
    unfold parse at h
    split at h
    · exact ih _ hd.2 (.inl rfl) h
    · next h1 =>
      have hl' : a.look = true ∨ "--dry-run" ∈ ws ∨ "-n" ∈ ws := by
        simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at h1
        rcases hl with hl | (hl | hl) | (hl | hl)
        · exact .inl hl
        · exact absurd hl.symm h1.1
        · exact .inr (.inl hl)
        · exact absurd hl.symm h1.2
        · exact .inr (.inr hl)
      split at h
      · exact ih _ hd.2 (by simpa using hl') h
      · split at h
        · exact ih _ hd.2 (by simpa using hl') h
        · split at h
          · exact ih _ hd.2 (by simpa using hl') h
          · split at h
            · cases h
            · split at h
              · next h2 => exact absurd h2.symm hd.1
              · split at h
                · cases h
                · split at h
                  · cases h
                  · next q hq =>
                    refine ih _ hd.2 ?_ h
                    unfold named at hq
                    split at hq
                    · cases hq; exact hl'
                    · cases hq

/-- **A dry run runs nothing**, wherever its word stands before a `--`. -/
theorem a_dry_run_runs_nothing (words : List String) (source : Source) (agreed : Bool) (hd : "--" ∉ words)
    (hn : "--dry-run" ∈ words ∨ "-n" ∈ words) (url : String) (aside apply : Bool) :
    init words source agreed ≠ .run url aside apply := by
  unfold init
  cases hp : parse {} words with
  | help => simp
  | wrong => simp
  | ask a =>
    have := parse_keeps_look words {} a hd (.inr hn) hp
    cases hq : address a.who <;> simp [hq, this]

theorem prefixed (p s : String) : startsWith p (p ++ s) = true := by
  simp [startsWith, String.toList_append]

/-- **Only over a channel that cannot be read on the way**, and to git an
address is never an option: it begins with `https://` or `git@`. -/
theorem address_is_safe (w url : String) (h : address w = some url) :
    startsWith "https://" url = true ∨ startsWith "git@" url = true := by
  have https (s : String) : startsWith "https://" ("https://github.com/" ++ s) = true := by
    have : "https://github.com/" = "https://" ++ "github.com/" := by decide
    rw [this, String.append_assoc]; exact prefixed ..
  unfold address at h
  split at h
  · cases h
  · split at h
    · next h1 =>
      cases h
      simp only [Bool.or_eq_true, Bool.and_eq_true] at h1
      exact h1.imp id And.left
    · split at h
      · split at h
        · cases h; exact .inl (https _)
        · cases h
      · split at h
        · cases h; exact .inl (https _)
        · cases h
      · cases h

/-- **Nobody's repository is run without your word**, and what was in the
source folder is moved aside before, with `--force` only. -/
theorem init_runs_with_consent (words : List String) (source : Source) (agreed : Bool) (url : String) (aside apply : Bool)
    (h : init words source agreed = .run url aside apply) :
    ∃ a, parse {} words = .ask a ∧ address a.who = some url ∧ (a.trust = true ∨ agreed = true) ∧
      (source = .there → aside = true ∧ a.force = true) := by
  unfold init at h
  split at h
  · cases h
  · cases h
  · next a hp =>
    split at h
    · cases h
    · next u hu =>
      split at h
      · cases h
      · split at h
        · cases h
        · next h1 =>
          split at h
          · cases h
          · next h2 =>
            cases h
            refine ⟨a, hp, hu, by cases ht : a.trust <;> simp_all, fun hs => ?_⟩
            subst hs
            simpa using h1

/-! ## dot config import -/

/-- A path, cut at each `/`. -/
abbrev Name := List String

/-- Where it is on the disk: `//` is `/`. -/
def place (n : Name) : Name := n.filter (· ≠ "")

def dotted (n : Name) : Bool := n.any fun x => x = "." || x = ".."

def noEnd (n : Name) : Name := (n.reverse.dropWhile (· = "")).reverse

structure Home where
  home : Name
  /-- `DOTFILES_DIR` -/
  dir : Option Name

def chezmoi (h : Home) : Name := h.home ++ [".config", "chezmoi"]
def mise (h : Home) : Name := h.home ++ [".local", "share", "mise"]

/-- A bundle may write to it: it is absolute, plainly spelled, and does not
hold the home. -/
def allowed (h : Home) (c : Name) : Option Name :=
  if c.head? = some "" && 2 ≤ c.length && !dotted c && !(place c).isPrefixOf (place h.home) then some c else none

/-- `_checkout`: the checkout a bundle may write to. -/
def checkout (h : Home) : Option Name :=
  let c := h.dir.getD (h.home ++ [".dotfiles"])
  let c := if (mise h).isPrefixOf c then h.home ++ [".dotfiles"] else c
  allowed h (if c.getLast? = some "" then c.dropLast else c)

inductive Import
  | badCheckout
  | empty
  | stray (n : Name)
  /-- Nobody said yes to what it overwrites. -/
  | declined (roots : List Name)
  | restored (roots members : List Name)
  deriving DecidableEq, Repr

def under (roots : List Name) (m : Name) : Bool := !dotted (noEnd m) && roots.any fun r => r.isPrefixOf (noEnd m)

/-- The first folder that a file lies in. -/
def owner (roots : List Name) (m : Name) : Option Name := roots.find? fun r => r.isPrefixOf (noEnd m)

theorem owner_holds {roots : List Name} {m q : Name} (h : owner roots m = some q) : q <+: noEnd m := by
  unfold owner at h
  exact List.isPrefixOf_iff_prefix.mp (by simpa using List.find?_some h)

/-- `_check_members`, `_read_bundle` and `_restore`. -/
def importBundle (h : Home) (members : List Name) (yes : Bool) : Import :=
  match checkout h with
  | none => .badCheckout
  | some c =>
    let roots := [c, chezmoi h, mise h]
    match members.find? (!under roots ·) with
    | some m => .stray m
    | none =>
      if members.isEmpty then .empty
      else
        let held := roots.filter fun r => members.any fun m => owner roots m = some r
        if yes then .restored held members else .declined held

/-- **A bundle writes only where it said it would**, and only after a yes:
each file lies in a folder that the question named, and no name climbs out. -/
theorem import_writes_where_it_said (h : Home) (members roots written : List Name) (yes : Bool)
    (hi : importBundle h members yes = .restored roots written) :
    yes = true ∧ ∀ m ∈ written, dotted (noEnd m) = false ∧ ∃ r ∈ roots, r <+: noEnd m := by
  unfold importBundle at hi
  cases hc : checkout h with
  | none => simp [hc] at hi
  | some c =>
    simp only [hc] at hi
    split at hi
    · cases hi
    · next hn =>
      split at hi
      · cases hi
      · split at hi
        · next hy =>
          cases hi
          refine ⟨hy, fun m hm => ?_⟩
          have hu : under [c, chezmoi h, mise h] m = true := by simpa using List.find?_eq_none.mp hn m hm
          simp only [under, Bool.and_eq_true, Bool.not_eq_true', List.any_eq_true] at hu
          obtain ⟨hd, r, hr, hp⟩ := hu
          cases ho : owner [c, chezmoi h, mise h] m with
          | none => exact absurd hp (by simpa using List.find?_eq_none.mp ho r hr)
          | some q =>
            exact ⟨hd, q, List.mem_filter.mpr ⟨List.mem_of_find?_eq_some ho, List.any_eq_true.mpr ⟨m, hm, by simpa using ho⟩⟩,
              owner_holds ho⟩
        · cases hi

/-- **One stray name refuses the whole bundle.** -/
theorem one_stray_refuses_all (h : Home) (members : List Name) (yes : Bool) (c : Name) (hc : checkout h = some c)
    (m : Name) (hm : m ∈ members) (hs : under [c, chezmoi h, mise h] m = false) :
    ∃ s ∈ members, importBundle h members yes = .stray s := by
  unfold importBundle
  rw [hc]
  dsimp only
  split
  · next s hf => exact ⟨s, List.mem_of_find?_eq_some hf, rfl⟩
  · next hn => exact absurd hs (by simpa using List.find?_eq_none.mp hn m hm)

theorem allowed_holds_no_home (h : Home) (x c : Name) (ha : allowed h x = some c) :
    ¬ place c <+: place h.home := by
  unfold allowed at ha
  split at ha
  · next hk =>
    cases ha
    simp only [Bool.and_eq_true, Bool.not_eq_true'] at hk
    intro hp
    have := List.isPrefixOf_iff_prefix.mpr hp
    simp [this] at hk
  · cases ha

/-- **No folder a bundle writes to holds your home**, however `DOTFILES_DIR` is
spelled, so no bundle can replace your other files. -/
theorem no_root_holds_the_home (h : Home) (c : Name) (hc : checkout h = some c) :
    ∀ r ∈ [c, chezmoi h, mise h], ¬ place r <+: place h.home := by
  have longer (x y : String) (rest : List String) (hx : x ≠ "") :
      ¬ place (h.home ++ x :: y :: rest) <+: place h.home := by
    intro hp
    have := hp.length_le
    simp [place, List.filter_append, hx] at this
    omega
  intro r hr
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hr
  rcases hr with rfl | rfl | rfl
  · unfold checkout at hc
    exact allowed_holds_no_home h _ r hc
  · exact longer _ _ _ (by decide)
  · exact longer _ _ _ (by decide)

end Dotfiles.Config
