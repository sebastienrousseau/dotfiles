/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
What `dot shell clean` removes and `dot shell update` writes again:
the start-up code that each shell keeps from its tools. The code is
`_shell_clear_caches`, `cmd_clean_cache` and `cmd_prewarm` in
plugins/shell/libexec/shell.sh.
-/

namespace Dotfiles.Caches

inductive Shell | zsh | bash | fish | nushell
  deriving DecidableEq

inductive Kind | file | folder | brokenLink
  deriving DecidableEq

/-- What lies in a shell's cache folder. `fresh` is what this run wrote. -/
structure Entry where
  shell : Shell
  name : List Char
  kind : Kind
  fresh : Bool := false
  deriving DecidableEq

def endings : Shell → List String
  | .zsh => [".zsh", ".zsh.bin", ".zwc"]
  | .bash => [".bash", ".bash.bin"]
  | .fish => ["-init.fish", "-init.bin"]
  | .nushell => [".nu"]

/-- A shell passes over the names with a dot in front when it fills in `*`. -/
def ours (e : Entry) : Bool :=
  e.kind ≠ .folder && e.name.head? != some '.' && (endings e.shell).any fun s => s.toList.isSuffixOf e.name

/-- What is left; `refused` is a folder in which nothing can be removed. -/
def clear (refused : Shell → Bool) (l : List Entry) : List Entry := l.filter fun e => !ours e || refused e.shell

/-- `dot shell clean`: what is left, and whether it says "cleared". -/
def clean (refused : Shell → Bool) (l : List Entry) : List Entry × Bool :=
  let left := clear refused l
  (left, !left.any ours)

/-- `dot shell update`: `written` is what the tools gave. -/
def update (refused : Shell → Bool) (written l : List Entry) : List Entry × Bool :=
  if (clean refused l).2 then (clear refused l ++ written, true) else (clear refused l, false)

/-- Files of anybody else, and folders, stay. -/
theorem others_stay (refused : Shell → Bool) (written l : List Entry) (e : Entry) (m : e ∈ l) (h : ours e = false) :
    e ∈ (clean refused l).1 ∧ e ∈ (update refused written l).1 := by
  have c : e ∈ clear refused l := by simp [clear, m, h]
  refine ⟨c, ?_⟩
  unfold update
  split <;> simp [c]

/-- "Cleared" is said only when no old code is left to be run. -/
theorem cleared_is_true (refused : Shell → Bool) (l : List Entry) (h : (clean refused l).2 = true) :
    ∀ e ∈ (clean refused l).1, ours e = false := by
  simpa [clean] using h

/-- And where nothing refuses, it always is said. -/
theorem nothing_refused_is_cleared (l : List Entry) : (clean (fun _ => false) l).2 = true := by
  simp only [clean, clear, Bool.not_eq_true', List.any_eq_false, List.mem_filter]
  intro e h
  simpa using h.2

/-- After an update that succeeds each cache is of this run: one that an
older release or another PATH wrote is not left between them. -/
theorem no_old_cache_is_left (refused : Shell → Bool) (written l : List Entry) (w : ∀ e ∈ written, e.fresh = true)
    (h : (update refused written l).2 = true) : ∀ e ∈ (update refused written l).1, ours e = true → e.fresh = true := by
  unfold update at h ⊢
  split at h
  · next c =>
    simp only [c, ite_true]
    intro e m o
    rcases List.mem_append.mp m with m | m
    · have := cleared_is_true refused l c e m
      simp [this] at o
    · exact w e m
  · simp at h

/-- Clearing twice is clearing once. -/
theorem again_is_once (refused : Shell → Bool) (l : List Entry) :
    clean refused (clean refused l).1 = clean refused l := by
  simp [clean, clear, List.filter_filter]

end Dotfiles.Caches
