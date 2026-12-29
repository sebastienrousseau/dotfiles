/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Installing, updating and signing in to AI tools

`plugins/ai/libexec/ai/ai-commands.sh`, `ai-update.sh`, `pattern-file.sh` and
`scripts/ops/ai-setup.sh`: `dot ai install`, `update`, `login` and `pattern
edit`. What an installer, mise or a login does is a hypothesis; what dot asks
for and what it says of the outcome is here.
-/

namespace Dotfiles.AiTools

/-! ## Installing -/

structure Tool where
  name : String
  present : Bool
  /-- an installer of its own: it needs no mise -/
  native : Bool
  /-- its installer ends well and the tool is there afterwards -/
  works : Bool
deriving DecidableEq, Repr

inductive Target | all | native | one (name : String)
deriving DecidableEq, Repr

/-- `_ai_install_todo`: what is to be installed. -/
def todo (roster : List Tool) : Target → List Tool
  | .all => roster.filter (!·.present)
  | .native => roster.filter fun t => t.native && !t.present
  | .one name => roster.filter fun t => t.name == name && !t.present

/-- `cmd_ai_install`: what is installed and whether that went well; a list is
asked about first, and `agreed` is `--yes` or the answer. No installer is
known for a name that is no tool's. -/
def install (roster : List Tool) (target : Target) (agreed : Bool) : List String × Bool :=
  let wanted := todo roster target
  match target with
  | .one name => (wanted.map (·.name), roster.any (·.name == name) && wanted.all (·.works))
  | _ => if agreed then (wanted.map (·.name), wanted.all (·.works)) else ([], true)

/-- **What is there is left alone, and nothing is installed unasked:** a tool
is installed only when it is missing, and by its name or after a yes. -/
theorem only_what_is_missing (roster : List Tool) (target : Target) (agreed : Bool) (n : String)
    (h : n ∈ (install roster target agreed).1) :
    (∃ t ∈ roster, t.name = n ∧ t.present = false) ∧ (agreed = true ∨ target = .one n) := by
  cases target <;> cases agreed <;> simp [install, todo] at h ⊢ <;> grind

/-- **An install that failed is said to have failed.** -/
theorem success_is_every_one (roster : List Tool) (target : Target) (agreed : Bool)
    (h : (install roster target agreed).2 = true) (asked : agreed = true ∨ ∃ n, target = .one n) :
    ∀ t ∈ todo roster target, t.works = true := by
  rcases asked with rfl | ⟨n, rfl⟩
  · cases target <;> simp [install] at h ⊢ <;> first | exact h | exact h.2
  · simp only [install, Bool.and_eq_true] at h
    simpa using h.2

/-! ## Updating -/

/-- The two places a pin is written in, and what is installed. -/
structure Pins where
  /-- `[ai_tools]`: what dot says is pinned -/
  data : Nat
  /-- mise's file in the checkout -/
  config : Nat
  installed : Nat
deriving DecidableEq, Repr

/-- What goes well: writing mise's file, writing `[ai_tools]`, putting mise's
file in place, and the install. -/
structure Luck where
  first : Bool
  second : Bool
  deploy : Bool
  install : Bool
deriving DecidableEq, Repr

/-- `_ai_pin_move`: a step that fails puts back what was written. -/
def move (p : Pins) (to : Nat) (l : Luck) : Pins × Bool :=
  if l.first && l.second && l.deploy then ({ p with data := to, config := to }, true) else (p, false)

/-- `_ai_update_mise`: `latest` is the newest release mise names, none when it
does not say; `checkout` whether there is one to move the pin in. And whether
it says "up to date". -/
def update (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck) : Pins × Bool :=
  let (p, ok) := match latest with
    | none => (p, true)
    | some v => if v ≤ p.data || !checkout then (p, true) else move p v l
  if !ok then (p, false)
  else if l.install then ({ p with installed := p.data }, true) else (p, false)

/-- **The two pins say the same, whatever fails:** a move is made in both
places or in none. -/
theorem the_pins_move_together (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck)
    (same : p.data = p.config) :
    (update p latest checkout l).1.data = (update p latest checkout l).1.config := by
  unfold update move
  cases latest with
  | none => cases l.install <;> simp [same]
  | some v =>
    simp only
    split <;> (try split) <;> simp_all <;> split <;> simp_all

/-- **Never back to an older release,** and none that mise did not name. -/
theorem no_step_back (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck) :
    p.data ≤ (update p latest checkout l).1.data ∧
      ((update p latest checkout l).1.data = p.data ∨ latest = some (update p latest checkout l).1.data) := by
  unfold update move
  cases latest with
  | none => cases l.install <;> simp
  | some v =>
    simp only
    split <;> (try split) <;> simp_all <;> split <;> simp_all <;> omega

/-- **"Up to date" is said of what was installed:** the release that is pinned
now is the one that mise installed. -/
theorem up_to_date_is_installed (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck)
    (h : (update p latest checkout l).2 = true) :
    (update p latest checkout l).1.installed = (update p latest checkout l).1.data := by
  unfold update at h ⊢
  revert h
  generalize (match latest with
    | none => (p, true)
    | some v => if v ≤ p.data || !checkout then (p, true) else move p v l) = r
  obtain ⟨q, ok⟩ := r
  cases ok <;> cases l.install <;> simp

/-- The files of a move, with mise's own copy of its file. -/
structure Files where
  config : Nat
  deployed : Nat
  data : Nat
deriving DecidableEq, Repr

/-- `_ai_pin_write`, step by step. -/
def steps (to : Nat) : List (Files → Files) :=
  [fun f => { f with config := to }, fun f => { f with deployed := f.config }, fun f => { f with data := to }]

/-- What is there when it was killed after `k` steps. -/
def killed (to k : Nat) (f : Files) : Files := ((steps to).take k).foldl (fun f step => step f) f

/-- The next `dot ai update`, when nothing stops it: a move, if what is pinned
is older than the newest release. -/
def again (to : Nat) (f : Files) : Files := if f.data < to then killed to 3 f else f

/-- **A move that was killed is finished by the next update,** wherever it
stopped: the old pin stays what dot says until all the rest is done. -/
theorem a_killed_move_is_finished (f : Files) (to k : Nat) (h : f.data < to) :
    again to (killed to k f) = ⟨to, to, to⟩ := by
  match k with
  | 0 | 1 | 2 => simp [again, killed, steps, h]
  | k + 3 => simp [again, killed, steps]

/-- `dot ai update TOOL` for one with an installer of its own: `known` is
whether it is a tool of dot's, `there` and `after` whether it is installed
before and after, `ran` whether the installer ended well. -/
def updateOne (known there ran after : Bool) : Bool := known && there && ran && after

/-- **An installer that failed is no update,** also when the old release is
still there; nor is a name that is no tool's, or one that is not installed. -/
theorem an_update_is_one (known there ran after : Bool) (h : updateOne known there ran after = true) :
    known = true ∧ there = true ∧ ran = true ∧ after = true := by
  simpa [updateOne, and_assoc] using h

/-! ## Signing in -/

structure Login where
  /-- it is a tool that signs in: one of the rows of `dot ai list` -/
  listed : Bool
  present : Bool
  /-- it has a login of its own, which needs a terminal -/
  login : Bool
  works : Bool
deriving DecidableEq, Repr

/-- `setup_tool`: whether it is ready. -/
def signIn (terminal : Bool) (t : Login) : Bool :=
  t.listed && t.present && (!t.login || terminal) && t.works

/-- `dot ai login`: how many it says are ready of the `tools` it went through,
and whether it succeeds; `named` is whether you named them. -/
def login (named terminal : Bool) (tools : List Login) : Nat × Bool :=
  let ready := (tools.filter (signIn terminal)).length
  (ready, !named || ready == tools.length)

/-- **A tool you named is ready, or the command fails:** one that signs in, installed, signed in,
and its login had a terminal if it needs one. -/
theorem named_is_ready (terminal : Bool) (tools : List Login) (h : (login true terminal tools).2 = true) :
    ∀ t ∈ tools, t.listed = true ∧ t.present = true ∧ t.works = true ∧ (t.login = true → terminal = true) := by
  simp only [login, Bool.not_true, Bool.false_or, beq_iff_eq] at h
  intro t ht
  have := List.length_filter_eq_length_iff.mp h t ht
  obtain ⟨listed, present, needs, works⟩ := t
  cases listed <;> cases present <;> cases needs <;> cases works <;> cases terminal <;> simp_all [signIn]

/-- **The number it says is the number that are ready.** -/
theorem the_count_is_right (named terminal : Bool) (tools : List Login) :
    (login named terminal tools).1 = tools.countP (signIn terminal) := by
  simp [login, List.countP_eq_length_filter]

/-! ## A pattern -/

/-- `ai_pattern_file`: the parts of the path below the folder of patterns;
none for a name that is no name. -/
def patternFile (name : List Char) : Option (List Char) :=
  if name.isEmpty || name.contains '/' || name.head? == some '.' then none
  else some (name ++ ".md".toList)

/-- **A pattern is a file in the folder of patterns:** its name has no `/`, so
it leads to no other folder, and it is not hidden. -/
theorem a_pattern_stays_in_its_folder (name file : List Char) (h : patternFile name = some file) :
    '/' ∉ file ∧ file.head? ≠ some '.' ∧ file = name ++ ".md".toList := by
  unfold patternFile at h
  split at h
  · cases h
  · rename_i no
    simp only [Bool.or_eq_true, List.isEmpty_iff, List.contains_iff_mem, beq_iff_eq, not_or] at no
    cases h
    refine ⟨?_, ?_, rfl⟩
    · simp [no.1.2]
    · cases name with
      | nil => exact absurd rfl no.1.1
      | cons c rest => simpa using no.2

end Dotfiles.AiTools
