/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What `dot top` runs without a terminal

`plugins/top/dot-top` gives `record` and `report` to the program `dot-top` when
the one that is installed knows them, and says what to install when it does not.
`dot top record start` writes to the disk until it is stopped, so an older
program, which would do something else with the word, never gets it.
-/

namespace Dotfiles.Top

/-- The program `dot-top` on this machine: none, or one that knows these words. -/
abbrev Program := Option (List String)

inductive Answer
  /-- the program runs, with the words that were typed -/
  | program
  /-- it says what to install, and fails -/
  | install
  /-- the status card -/
  | card
  /-- no such command -/
  | unknown
  deriving DecidableEq, Repr

def knows (p : Program) (word : String) : Bool := (p.getD []).contains word

def answer (p : Program) (word : String) : Answer :=
  if word = "" then .card
  else if word = "record" ∨ word = "report" then
    if knows p word then .program else .install
  else .unknown

/-- **The program runs only for a word that it knows.** -/
theorem only_a_program_that_knows_the_word_runs (p : Program) (word : String)
    (h : answer p word = .program) : knows p word = true := by
  unfold answer at h
  split at h
  · cases h
  · split at h
    · split at h
      · assumption
      · cases h
    · cases h

/-- **Nothing is recorded or reported without the program**, and it is said. -/
theorem without_the_program_it_says_what_to_install (word : String)
    (h : word = "record" ∨ word = "report") : answer none word = .install := by
  rcases h with rfl | rfl <;> decide

/-- **What `dot` does not know never reaches the program**, even if the program
knows it. -/
theorem an_unknown_word_reaches_no_program (p : Program) (word : String)
    (a : word ≠ "") (b : word ≠ "record") (c : word ≠ "report") : answer p word = .unknown := by
  simp [answer, a, b, c]

end Dotfiles.Top
