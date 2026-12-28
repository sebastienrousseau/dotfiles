/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What an agent is doing

`_hook_state` of `plugins/cli/libexec/hook.sh`: the state an agent's event
stands for, which `dot session` and `dot top` show.
-/

namespace Dotfiles.Events

inductive State
  | running
  | blocked
  | idle
  | error
  | gone
  deriving DecidableEq, Repr

/-- The state after an event; none when it says nothing about it. -/
def state (event notification : String) : Option State :=
  if ["UserPromptSubmit", "BeforeAgent", "PreToolUse", "PostToolUse"].contains event then some .running
  else if event = "Notification" then
    if notification = "idle_prompt" then some .idle else some .blocked
  else if ["PermissionRequest", "Elicitation"].contains event then some .blocked
  else if ["Stop", "AfterAgent", "SessionStart", "agent-turn-complete"].contains event then some .idle
  else if event = "StopFailure" then some .error
  else if event = "SessionEnd" then some .gone
  else none

abbrev Event := String × String

/-- What is kept of a session: the state of its last event that has one. -/
def kept (events : List Event) : Option State :=
  events.foldl (fun s e => (state e.1 e.2).or s) none

/-- **The state shown is that of the last event that says one**; an event
this version does not know changes nothing. -/
theorem last_event_decides (before after : List Event) (e : Event) (s : State)
    (h : state e.1 e.2 = some s) (quiet : ∀ x ∈ after, state x.1 x.2 = none) :
    kept (before ++ e :: after) = some s := by
  have still : ∀ (l : List Event) (o : Option State), (∀ x ∈ l, state x.1 x.2 = none) →
      l.foldl (fun s e => (state e.1 e.2).or s) o = o := by
    intro l
    induction l with
    | nil => intro o _; rfl
    | cons x xs ih =>
      intro o q
      rw [List.foldl_cons, q x (List.mem_cons_self ..), Option.none_or]
      exact ih o fun y hy => q y (List.mem_cons_of_mem _ hy)
  simp only [kept, List.foldl_append, List.foldl_cons, h, Option.some_or]
  exact still after _ quiet

/-- **An agent that waits for a person is never shown as at work.** -/
theorem a_question_is_blocked (n : String) (h : n ≠ "idle_prompt") :
    state "PermissionRequest" n = some .blocked ∧ state "Elicitation" n = some .blocked ∧
    state "Notification" n = some .blocked := by
  refine ⟨by simp [state], by simp [state], by simp [state, h]⟩

end Dotfiles.Events
