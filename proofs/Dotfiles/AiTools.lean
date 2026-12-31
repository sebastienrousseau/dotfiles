/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Installing, updating and signing in to AI tools

`plugins/ai/libexec/ai/ai-commands.sh`, `ai-update.sh`, `pattern-file.sh` and
`plugins/ai/libexec/ai-setup.sh`: `dot ai install`, `update`, `login` and `pattern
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

/-- The places a pin is written in, and what is installed. -/
structure Pins where
  /-- `[ai_tools]`: what the dotfiles pin -/
  data : Nat
  /-- mise's file in the checkout -/
  config : Nat
  /-- the user's own pin, in mise's global file; 0 is none -/
  own : Nat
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

/-- `_ai_update_pin`: the release in use before the update. Without a checkout
the newer one of the dotfiles' pin and the user's own. -/
def current (p : Pins) (checkout : Bool) : Nat := if checkout then p.data else max p.data p.own

/-- What an update says. -/
inductive Says
  /-- the tool is at the newest release now, and was not before -/
  | moved
  | upToDate
  /-- the pin is installed; mise did not say which release is the newest -/
  | unknown
  | failed
deriving DecidableEq, Repr

/-- `_ai_mise_install`: the release `v` is installed, and mise uses it: by the
dotfiles' pin when that says so, else by the user's own. -/
def settle (p : Pins) (v : Nat) (l : Luck) (says : Says) : Pins × Says :=
  if l.install then ({ p with installed := v, own := if v = p.data then 0 else v }, says) else (p, .failed)

/-- `_ai_update_mise`: `latest` is the newest release mise names, none when it
does not say; `checkout` whether there is one to move the pin in. -/
def update (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck) : Pins × Says :=
  match latest with
  | none => settle p (current p checkout) l .unknown
  | some v =>
    if v ≤ current p checkout then settle p (current p checkout) l .upToDate
    else if checkout then
      let (q, ok) := move p v l
      if ok then settle q v l .moved else (p, .failed)
    else settle p v l .moved

/-- **The two pins of the dotfiles say the same, whatever fails:** a move is
made in both places or in none. -/
theorem the_pins_move_together (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck)
    (same : p.data = p.config) :
    (update p latest checkout l).1.data = (update p latest checkout l).1.config := by
  unfold update move settle
  cases latest <;> cases checkout <;> grind

/-- **Never back to an older release:** what is in use afterwards is no older
than what was, and it is that one or the one mise named. -/
theorem no_step_back (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck) :
    current p checkout ≤ current (update p latest checkout l).1 checkout ∧
      (current (update p latest checkout l).1 checkout = current p checkout ∨
        latest = some (current (update p latest checkout l).1 checkout)) := by
  unfold update move settle current
  cases latest <;> cases checkout <;> grind

/-- **"Up to date" is said of the newest release:** when it says so, or that
it moved, mise named a release and what is installed is no older. Said of the
pin alone, it hid that a newer one was out. -/
theorem up_to_date_is_newest (p : Pins) (latest : Option Nat) (checkout : Bool) (l : Luck)
    (h : (update p latest checkout l).2 = .upToDate ∨ (update p latest checkout l).2 = .moved) :
    ∃ v, latest = some v ∧ v ≤ (update p latest checkout l).1.installed := by
  revert h
  unfold update move settle
  cases latest <;> cases checkout <;> grind

/-- **Without a checkout the update is made all the same:** the newest release
is installed, unless its install fails. -/
theorem no_checkout_is_no_obstacle (p : Pins) (v : Nat) (l : Luck) (works : l.install = true) :
    v ≤ (update p (some v) false l).1.installed := by
  unfold update settle
  grind

/-- **An own pin never holds a tool back:** the one that an update leaves is
newer than the dotfiles' pin, or there is none. -/
theorem an_own_pin_is_newer (p : Pins) (latest : Option Nat) (l : Luck) (works : l.install = true) :
    (update p latest false l).1.own = 0 ∨ p.data < (update p latest false l).1.own := by
  unfold update settle current
  cases latest <;> grind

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
