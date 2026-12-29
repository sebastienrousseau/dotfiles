/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# A command behind one line

`_ui_run_quietly` of `plugins/ui/dot-ui`, the decision of `dot ui run`: what
the command printed is kept back, and shown when it fails.
-/

namespace Dotfiles.Quiet

/-- The exit status, and what is shown of the command's output. -/
def run (status : Nat) (output : List Char) : Nat × List Char :=
  (status, if status = 0 then [] else output)

/-- The status is the command's own, so a script that wraps a command in it
decides as it would without. -/
theorem the_status_is_the_commands (status : Nat) (output : List Char) : (run status output).1 = status := rfl

/-- A failure hides nothing of what the command said. -/
theorem a_failure_is_shown_whole (status : Nat) (output : List Char) (h : status ≠ 0) :
    (run status output).2 = output := by
  simp [run, h]

/-- Output that is kept back is that of a command that succeeded. -/
theorem kept_back_means_success (status : Nat) (output : List Char) (h : (run status output).2 ≠ output) :
    status = 0 := by
  by_cases hs : status = 0
  · exact hs
  · exact absurd (a_failure_is_shown_whole status output hs) h

end Dotfiles.Quiet
