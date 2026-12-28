/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# A prompt that waits for nothing

`defaults/dot_config/zsh/rc.d/25-async-prompt.zsh`: starship and mise run in
the background. A prompt is drawn at once; a command waits for mise, so that
it has the environment of its directory.
-/

namespace Dotfiles.Prompt

/-- The environment mise gives: of a directory, under a configuration. -/
abbrev Env := Nat × Nat

inductive Text
  /-- the plain one: directory and status -/
  | plain
  /-- starship's, for a directory and a status -/
  | full (dir status : Nat)
  deriving DecidableEq, Repr

structure State where
  dir : Nat
  /-- changes when a command edits a configuration of mise -/
  config : Nat
  env : Env
  status : Nat
  /-- the environment the job at work will give -/
  mise : Option Env
  /-- the directory and status starship was asked about -/
  star : Option (Nat × Nat)
  text : Text
  /-- the text the next prompt here starts from -/
  last : Option (Nat × Text)
  deriving Repr

inductive Event
  /-- a prompt, after a command that ended with this status -/
  | prompt (status : Nat)
  | miseAnswers
  | starshipAnswers
  /-- a command; it may edit the configuration, and go elsewhere -/
  | command (edits : Bool) (goes : Option Nat)
  deriving Repr

/-- `_dot_async_finish mise`. -/
def finishMise (s : State) : State :=
  match s.mise with
  | some e => { s with env := e, mise := none }
  | none => s

/-- `_dot_async_settle`: what a command has before it starts. -/
def settle (s : State) : State := finishMise { s with star := none }

def step (s : State) : Event → State
  | .prompt status =>
    let s := { s with status, mise := s.mise.or (some (s.dir, s.config)) }
    { s with
      text := match s.last with
        | some (d, t) => if d = s.dir then t else .plain
        | none => .plain
      star := some (s.dir, status) }
  | .miseAnswers => finishMise s
  | .starshipAnswers =>
    match s.star with
    | some (d, st) =>
      { s with star := none, text := .full d st,
               last := if s.status = 0 then some (s.dir, .full d st) else s.last }
    | none => s
  | .command edits goes =>
    let s := settle s
    let s := if edits then { s with config := s.config + 1 } else s
    match goes with
    | some d => { s with dir := d, env := (d, s.config), mise := none }
    | none => s

def run (s : State) (events : List Event) : State := events.foldl step s

/-- The environment is right, or the job that will make it so is at work. -/
def Fresh (s : State) : Prop :=
  match s.mise with
  | some e => e = (s.dir, s.config)
  | none => s.env = (s.dir, s.config)

/-- A job at work is always about where the shell is. -/
def Current (s : State) : Prop := ∀ e, s.mise = some e → e = (s.dir, s.config)

theorem step_current (s : State) (ev : Event) (h : Current s) : Current (step s ev) := by
  intro e he
  cases ev with
  | prompt st =>
    simp only [step] at he ⊢
    cases m : s.mise with
    | none => simp [m] at he; exact he.symm
    | some x => simp [m] at he; subst he; exact h x m
  | miseAnswers =>
    simp only [step, finishMise] at he
    split at he <;> simp_all
  | starshipAnswers =>
    simp only [step] at he ⊢
    cases m : s.star <;> simp only [m] at he ⊢ <;> exact h e he
  | command edits goes =>
    simp only [step, settle, finishMise] at he
    cases m : s.mise <;> cases edits <;> cases goes <;> simp [m] at he

theorem run_current (events : List Event) (s : State) (h : Current s) : Current (run s events) := by
  induction events generalizing s with
  | nil => exact h
  | cons e es ih => exact ih _ (step_current s e h)

/-- An answer, or another prompt. -/
def quiet : Event → Bool
  | .command .. => false
  | _ => true

theorem quiet_keeps_fresh (s : State) (e : Event) (q : quiet e = true) (h : Fresh s) :
    Fresh (step s e) := by
  cases e with
  | prompt st =>
    unfold Fresh at h ⊢
    cases m : s.mise <;> simp_all [step]
  | miseAnswers =>
    unfold Fresh at h ⊢
    cases m : s.mise <;> simp_all [step, finishMise]
  | starshipAnswers =>
    unfold Fresh at h ⊢
    cases m : s.star <;> simp_all [step]
  | command _ _ => simp [quiet] at q

/-- **A command always runs with the environment of its directory**, under
the configuration as it is: whatever came before, and whether or not mise
had answered when Enter was pressed. -/
theorem command_has_its_environment (s : State) (start : Current s) (before quietly : List Event)
    (status : Nat) (q : ∀ e ∈ quietly, quiet e = true) :
    let now := run s (before ++ .prompt status :: quietly)
    (settle now).env = (now.dir, now.config) := by
  have cur := run_current before s start
  have fresh : Fresh (step (run s before) (.prompt status)) := by
    unfold Fresh
    cases m : (run s before).mise with
    | none => simp [step, m]
    | some e => simp only [step, m, Option.some_or]; exact cur e m
  have all : ∀ (l : List Event) (t : State), (∀ e ∈ l, quiet e = true) → Fresh t → Fresh (run t l) := by
    intro l
    induction l with
    | nil => intro t _ h; exact h
    | cons e es ih =>
      intro t q h
      exact ih _ (fun x hx => q x (List.mem_cons_of_mem _ hx))
        (quiet_keeps_fresh t e (q e (List.mem_cons_self ..)) h)
  have f := all quietly _ q fresh
  have e : run s (before ++ .prompt status :: quietly) =
      run (step (run s before) (.prompt status)) quietly := by simp [run]
  rw [e]
  generalize run (step (run s before) (.prompt status)) quietly = now at f ⊢
  unfold Fresh at f
  cases m : now.mise <;> simp_all [settle, finishMise]

/-- **A failure is not carried into the next prompt**: what one starts from
was drawn after a command that succeeded. -/
theorem failure_is_not_remembered (s : State) (h : s.status ≠ 0) :
    (step s .starshipAnswers).last = s.last := by
  simp only [step]; split <;> simp [h]

/-! ## How long it holds you up -/

/-- The programs the shell waits for. The one a `cd` runs is part of the
command. -/
def waitsFor (s : State) : Event → Nat
  | .command _ _ => if s.mise.isSome then 1 else 0
  | _ => 0

/-- **No prompt waits for a program**, whatever the repository is like, and
a command waits for one at most. -/
theorem prompt_waits_for_nothing (s : State) :
    (∀ status, waitsFor s (.prompt status) = 0) ∧ ∀ e, waitsFor s e ≤ 1 := by
  refine ⟨fun _ => rfl, fun e => ?_⟩
  cases e <;> simp only [waitsFor] <;> first | omega | (split <;> omega)

end Dotfiles.Prompt
