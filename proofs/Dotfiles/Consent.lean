/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# When a command that asked may go on

`ui_can_ask` and `ui_confirm` of `lib/dot/ui-ask.sh`: the one question that
`dot config init`, `import` and `uninstall`, `dot doctor fix` and `rollback`,
`dot session restore`, `dot system clean` and `update`, and `dot ai install`
and `update` put before they change anything.
-/

namespace Dotfiles.Consent

/-- How the question is put. `enter` is what Enter means there: yes at `Y/n`,
no at `y/N`. -/
structure Setting where
  /-- `--yes` or `--force` -/
  agreed : Bool := false
  /-- `--dry-run` -/
  preview : Bool := false
  /-- stdin is a terminal -/
  input : Bool := true
  /-- stdout is a terminal -/
  out : Bool := true
  /-- stderr is a terminal -/
  err : Bool := true
  /-- `DOTFILES_NONINTERACTIVE=1` -/
  unattended : Bool := false
  /-- `CI` is set -/
  ci : Bool := false
  /-- `--quiet` -/
  quiet : Bool := false
  enter : Bool := false
  deriving DecidableEq, Repr

/-- What comes back: a line and Enter, nothing (the input ended, or the time
was up), or the exit status of `gum`. -/
inductive Answer
  | typed (line : List Char)
  | gone
  | gum (status : Nat)
  deriving DecidableEq, Repr

def blank (c : Char) : Bool := c = ' ' || c = '\t'

/-- The line as `read` gives it. -/
def trim (l : List Char) : List Char := ((l.dropWhile blank).reverse.dropWhile blank).reverse

def isYes (l : List Char) : Bool :=
  l.map Char.toLower = ['y'] || l.map Char.toLower = ['y', 'e', 's']

/-- 0 is yes, 1 is no, 2 is no answer. -/
def judge (enter : Bool) : Answer → Nat
  | .typed line => if (if trim line = [] then enter else isYes (trim line)) then 0 else 1
  | .gone => 2
  | .gum status => if status ≤ 1 then status else 2

/-- `ui_can_ask` -/
def canAsk (s : Setting) : Bool := s.input && (s.out || s.err) && !s.unattended && !s.ci

/-- `ui_confirm`: 3 is a preview. -/
def status (s : Setting) (a : Answer) : Nat :=
  if s.preview then 3 else if s.agreed then 0 else if canAsk s then judge s.enter a else 2

/-- The question is shown. -/
def asked (s : Setting) : Bool := !s.preview && !s.agreed && canAsk s

/-- A command that changes `home` only at a yes. -/
def run {Home : Type} (change : Home → Home) (home : Home) (s : Setting) (a : Answer) : Home :=
  if status s a = 0 then change home else home

/-- Somebody said yes: the word itself, Enter where the question says that
Enter is yes, or `gum`'s yes. -/
def SaidYes (enter : Bool) (a : Answer) : Prop :=
  (∃ line, a = .typed line ∧ (isYes (trim line) = true ∨ (trim line = [] ∧ enter = true))) ∨ a = .gum 0

theorem judge_is_yes (enter : Bool) (a : Answer) : judge enter a = 0 ↔ SaidYes enter a := by
  cases a with
  | typed line =>
    by_cases h : trim line = []
    · cases enter <;> simp [judge, SaidYes, h, isYes]
    · by_cases y : isYes (trim line) = true <;> simp [judge, SaidYes, h, y]
  | gone => simp [judge, SaidYes]
  | gum n =>
    by_cases h : n ≤ 1
    · simp [judge, SaidYes, h]
    · simp [judge, SaidYes, h]; omega

/-- **A command goes on exactly when it was told not to ask, or a person at a
terminal said yes**, and never in a preview. -/
theorem goes_on_only_with_a_yes (s : Setting) (a : Answer) :
    status s a = 0 ↔
      s.preview = false ∧ (s.agreed = true ∨ (canAsk s = true ∧ SaidYes s.enter a)) := by
  rw [← judge_is_yes]
  unfold status
  cases s.preview <;> cases s.agreed <;> cases canAsk s <;> simp

/-- **No answer is never a yes**, whatever Enter would have meant: the input
ended, the time was up, or `gum` was interrupted or failed. -/
theorem no_answer_is_never_a_yes (s : Setting) (a : Answer) (h : s.agreed = false)
    (none : a = .gone ∨ ∃ n, 1 < n ∧ a = .gum n) : status s a ≠ 0 := by
  rw [Ne, goes_on_only_with_a_yes]
  rintro ⟨-, g | ⟨-, y⟩⟩
  · simp [h] at g
  · rcases none with rfl | ⟨n, hn, rfl⟩
    · simp [SaidYes] at y
    · simp [SaidYes] at y; omega

/-- **A preview changes nothing**, also with `--yes`. -/
theorem a_preview_changes_nothing {Home : Type} (change : Home → Home) (home : Home)
    (s : Setting) (a : Answer) (h : s.preview = true) : run change home s a = home := by
  simp [run, status, h]

/-- **Without a terminal, in CI or when told that nobody is there, nothing
is changed unless `--yes` or `--force` says so**, whatever is on the input. -/
theorem nobody_there_changes_nothing {Home : Type} (change : Home → Home) (home : Home)
    (s : Setting) (a : Answer) (h : s.agreed = false)
    (alone : s.input = false ∨ (s.out = false ∧ s.err = false) ∨ s.unattended = true ∨ s.ci = true) :
    run change home s a = home := by
  have c : canAsk s = false := by
    unfold canAsk
    rcases alone with g | ⟨g, g'⟩ | g | g <;> simp [*]
  unfold run status
  cases s.preview <;> simp [h, c]

/-- **A person's no, no answer and a preview are told apart**: 2 says that
nobody answered, so a script never takes it for a no or for a success. -/
theorem no_answer_has_its_own_status (s : Setting) (a : Answer) :
    status s a = 2 ↔ s.preview = false ∧ s.agreed = false ∧
      (canAsk s = false ∨ a = .gone ∨ ∃ n, 1 < n ∧ a = .gum n) := by
  unfold status
  cases s.preview <;> cases s.agreed <;> cases canAsk s <;> simp
  cases a with
  | typed line => simp only [judge]; split <;> split <;> simp
  | gone => simp [judge]
  | gum n =>
    by_cases h : n ≤ 1
    · simp [judge, h]; omega
    · simp [judge, h]; omega

/-- **Enter at `y/N` is a no.** -/
theorem enter_is_no_where_no_is_shown (s : Setting) (h : s.enter = false) :
    status s (.typed []) = 0 → s.agreed = true := by
  rw [goes_on_only_with_a_yes]
  rintro ⟨-, g | ⟨-, y⟩⟩
  · exact g
  · simp [SaidYes, h, trim, isYes] at y

/-- **`--quiet` answers nothing**: the question and what follows stay the
same. -/
theorem quiet_is_no_answer (s : Setting) (q : Bool) (a : Answer) :
    status { s with quiet := q } a = status s a ∧ asked { s with quiet := q } = asked s :=
  ⟨rfl, rfl⟩

/-- **Whoever is not asked is not kept waiting**: without a question the
answer plays no part. -/
theorem unasked_needs_no_answer (s : Setting) (a b : Answer) (h : asked s = false) :
    status s a = status s b := by
  unfold asked at h
  unfold status
  revert h
  cases s.preview <;> cases s.agreed <;> cases canAsk s <;> simp

end Dotfiles.Consent
