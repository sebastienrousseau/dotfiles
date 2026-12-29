/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What agents are told

`dot agent context apply` and `check` (`plugins/agent/libexec/agents.sh`),
which copy CLAUDE.md to the files other agents read, and `dot agent skill
install` (`skill.sh`), which copies a skill to where agents look for one.
-/

namespace Dotfiles.Context

/-- A line, by what the copy makes of it. -/
inductive Line
  /-- begins with `<!--`; `shut`: and has `-->` too -/
  | opens (shut : Bool)
  /-- has `-->`, and does not begin with `<!--` -/
  | closes
  | blank
  /-- begins with `# CLAUDE.md` or `# AGENTS.md` -/
  | title
  /-- is `---` -/
  | rule
  /-- begins with `**Need richer context?**` -/
  | pointer
  | text (n : Nat)
deriving DecidableEq, Repr

structure Place where
  /-- the number of the line -/
  line : Nat
  /-- inside the comment at the top -/
  inside : Bool
  /-- that comment has ended -/
  shut : Bool
  /-- a line was copied, or the blank one below the comment left out -/
  begun : Bool

/-- The first `awk` of `_agents_body`: the comment at the top goes, with the
blank line below it. -/
def uncomment (p : Place) : List Line → List Line
  | [] => []
  | l :: rest =>
    let next := { p with line := p.line + 1 }
    match p.inside, l with
    | true, .closes => uncomment { next with inside := false, shut := true } rest
    | true, .opens true =>
      if p.line ≤ 5 then uncomment { next with inside := false, shut := true } rest
      else uncomment { next with inside := false, shut := true } rest
    | true, _ => uncomment next rest
    | false, .opens s =>
      if p.line ≤ 5 then uncomment { next with inside := !s, shut := p.shut || s } rest
      else .opens s :: uncomment { next with begun := true } rest
    | false, l =>
      if p.shut && !p.begun && l = .blank then uncomment { next with begun := true } rest
      else l :: uncomment { next with begun := true } rest

/-- The second: titles, rules and the pointer below the last rule go. -/
def strip (trailer : Bool) : List Line → List Line
  | [] => []
  | .title :: rest => strip trailer rest
  | .rule :: rest => strip true rest
  | .pointer :: rest => if trailer then strip true rest else .pointer :: strip false rest
  | .blank :: rest => if trailer then strip true rest else .blank :: strip false rest
  | l :: rest => l :: strip false rest

def start : Place := ⟨1, false, false, false⟩
/-- `_agents_body` -/
def body (file : List Line) : List Line := strip false (uncomment start file)

/-- `_agents_render_agents_md`, whose comment at the top has `n` lines. -/
def render (n : Nat) (file : List Line) : List Line :=
  .opens false :: List.replicate n (.text 0) ++ [.closes, .blank, .title] ++ body file ++
    [.blank, .rule, .blank, .pointer]

/-- `_agents_check`: whether the two say the same, blank lines aside. -/
def said (file : List Line) : List Line := (body file).filter (· ≠ .blank)
def inSync (claude agents : List Line) : Bool := said claude == said agents

theorem strip_clean (l : List Line) (t : Bool) : .title ∉ strip t l ∧ .rule ∉ strip t l := by
  fun_induction strip t l <;> simp_all <;> constructor <;> intro h <;> simp_all

theorem strip_again (a rest : List Line) (h : .title ∉ a) (g : .rule ∉ a) :
    strip false (a ++ rest) = a ++ strip false rest := by
  induction a with
  | nil => rfl
  | cons l a ih =>
    have ih := ih (fun x => h (List.mem_cons_of_mem _ x)) (fun x => g (List.mem_cons_of_mem _ x))
    cases l <;> simp_all [strip]

/-- Past the fifth line, and with the comment behind it, all is copied. -/
theorem uncomment_rest (l : List Line) (n : Nat) (h : 5 < n) (shut : Bool) :
    uncomment ⟨n, false, shut, true⟩ l = l := by
  induction l generalizing n with
  | nil => rfl
  | cons a l ih =>
    have : ¬ n ≤ 5 := by omega
    cases a <;> simp [uncomment, this, ih (n + 1) (by omega)]

theorem uncomment_inside (n k : Nat) (rest : List Line) (shut begun : Bool) :
    uncomment ⟨k, true, shut, begun⟩ (List.replicate n (.text 0) ++ rest) =
      uncomment ⟨k + n, true, shut, begun⟩ rest := by
  induction n generalizing k with
  | zero => rfl
  | succ n ih => simp [List.replicate_succ, uncomment, ih, Nat.add_assoc, Nat.add_comm 1 n]

/-- **After `apply`, `check` is content,** whatever CLAUDE.md holds. (The
comment that apply writes has at least three lines.) -/
theorem apply_then_check (n : Nat) (h : 3 ≤ n) (claude : List Line) :
    inSync claude (render n claude) = true := by
  have clean := strip_clean (uncomment start claude) false
  have : body (render n claude) = body claude ++ [.blank] := by
    unfold render
    generalize hb : body claude = b
    have hb' : .title ∉ b ∧ .rule ∉ b := hb ▸ clean
    have : uncomment start (.opens false :: List.replicate n (.text 0) ++ [.closes, .blank, .title] ++ b ++
        [.blank, .rule, .blank, .pointer]) = .title :: b ++ [.blank, .rule, .blank, .pointer] := by
      simp only [List.append_assoc, List.cons_append, List.nil_append, start, uncomment]
      simp only [Nat.reduceAdd, Nat.reduceLeDiff, ite_true, Bool.not_false, Bool.or_false]
      rw [uncomment_inside]
      simp only [uncomment, Bool.not_false, Bool.and_self, Bool.true_and, decide_true, ite_true]
      rw [show (.title :: (b ++ [.blank, .rule, .blank, .pointer]) : List Line) =
        .title :: (b ++ [.blank, .rule, .blank, .pointer]) from rfl, uncomment_rest _ _ (by omega)]
      rfl
    rw [body, this, List.cons_append, strip, strip_again _ _ hb'.1 hb'.2]
    rfl
  simp [inSync, said, this, List.filter_append]

/-- A line that says something: no heading, blank line, `---` or pointer. -/
def isText : Line → Bool | .text _ => true | _ => false

theorem strip_texts (l : List Line) (t : Bool) : (strip t l).filter isText = l.filter isText := by
  fun_induction strip t l
  case case8 l rest _ _ _ _ ih =>
    rw [List.filter_cons, List.filter_cons, ih]
  all_goals simp_all [isText]

theorem uncomment_texts (l : List Line) (n : Nat) (shut begun : Bool)
    (h : ∀ s, .opens s ∉ l.take (6 - n)) :
    (uncomment ⟨n, false, shut, begun⟩ l).filter isText = l.filter isText := by
  induction l generalizing n begun with
  | nil => rfl
  | cons a l ih =>
    have next : ∀ b, (uncomment ⟨n + 1, false, shut, b⟩ l).filter isText = l.filter isText := by
      intro b
      apply ih
      intro s hs
      by_cases g : n ≤ 5
      · apply h s
        rw [show 6 - n = (6 - (n + 1)) + 1 by omega, List.take_succ_cons]
        exact List.mem_cons_of_mem _ hs
      · simp [show 6 - (n + 1) = 0 by omega] at hs
    cases a with
    | opens s =>
      have g : ¬ n ≤ 5 := by
        intro g
        apply h s
        rw [show 6 - n = (5 - n) + 1 by omega, List.take_succ_cons]
        exact List.mem_cons_self
      simp [uncomment, g, isText, next]
    | blank => cases shut <;> cases begun <;> simp [uncomment, isText, next]
    | closes => simp [uncomment, isText, next]
    | title => simp [uncomment, isText, next]
    | rule => simp [uncomment, isText, next]
    | pointer => simp [uncomment, isText, next]
    | text m => simp [uncomment, isText, List.filter_cons, next]

/-- **No rule of the owner is lost:** where no comment opens in the first
five lines, every line that says something is copied, in its order. -/
theorem no_rule_is_lost (file : List Line) (h : ∀ s, .opens s ∉ file.take 5) :
    (body file).filter isText = file.filter isText := by
  rw [body, strip_texts]; exact uncomment_texts file 1 false false h

/-- **Nor below a comment** of one line, blank line after it or not. -/
theorem no_rule_is_lost_below_a_comment (file : List Line) (h : ∀ s, .opens s ∉ file.take 4) :
    (body (.opens true :: file)).filter isText = file.filter isText := by
  rw [body, strip_texts]
  simp only [start, uncomment, Nat.reduceLeDiff, ite_true, Bool.not_true, Bool.or_true, Nat.reduceAdd]
  exact uncomment_texts file 2 true false h

/-! ## Skills -/

/-- What is where a skill is to go. -/
inductive Spot | empty | same | other
deriving DecidableEq, Repr

/-- `_skill_todo`: the places to copy to; none when something is in the way. -/
def todo (force : Bool) (spots : List Spot) : Option (List Nat) :=
  if !force && spots.contains .other then none
  else some ((List.range spots.length).filter fun i => spots[i]? != some .same)

/-- **Another skill is replaced only with `--force`,** and without it nothing
is copied anywhere: agents never get a new copy here and an old one there. -/
theorem another_skill_is_not_replaced (spots : List Spot) (copies : List Nat)
    (h : todo false spots = some copies) : ∀ i ∈ copies, spots[i]? = some .empty := by
  unfold todo at h
  split at h
  · cases h
  · rename_i no
    cases h
    intro i hi
    obtain ⟨hr, hs⟩ := List.mem_filter.mp hi
    have hr := List.mem_range.mp hr
    have : spots[i]? = some spots[i] := List.getElem?_eq_getElem hr
    cases e : spots[i] with
    | empty => simp [this, e]
    | same => simp [this, e] at hs
    | other =>
      exact absurd (List.getElem_mem hr) (by rw [e]; simpa using no)

/-- The places once the skill is copied to `copies`. -/
def after (spots : List Spot) (copies : List Nat) : List Spot :=
  (List.range spots.length).map fun i => if i ∈ copies then .same else (spots[i]?).getD .empty

/-- **Afterwards each place has the skill,** so a second install copies
nothing. -/
theorem twice_is_once (force : Bool) (spots : List Spot) (copies : List Nat)
    (h : todo force spots = some copies) : ∀ s ∈ after spots copies, s = .same := by
  unfold todo at h
  split at h
  · cases h
  · cases h
    intro s hs
    obtain ⟨i, hi, rfl⟩ := List.mem_map.mp hs
    have hr := List.mem_range.mp hi
    have : spots[i]? = some spots[i] := List.getElem?_eq_getElem hr
    by_cases e : spots[i] = .same <;> simp [e, hr]

end Dotfiles.Context
