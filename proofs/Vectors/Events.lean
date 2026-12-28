/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Events
import Vectors.Shared

/-! The events of a session, and the state it is left in. -/

namespace EventsVectors

open Dotfiles.Events Vectors

def state_ : Option State → String
  | some .running => "running"
  | some .blocked => "blocked"
  | some .idle => "idle"
  | some .error => "error"
  | some .gone => "gone"
  | none => "-"

def names : List String :=
  ["UserPromptSubmit", "BeforeAgent", "PreToolUse", "PostToolUse", "Notification", "PermissionRequest",
   "Elicitation", "Stop", "AfterAgent", "SessionStart", "agent-turn-complete", "StopFailure", "SessionEnd",
   "PreCompact", "SubagentStop", "stop", ""]

def events : List Event :=
  names.flatMap fun n => if n = "Notification" then [(n, "idle_prompt"), (n, "permission_prompt"), (n, "")] else [(n, "")]

def text (e : Event) : String := s!"{e.1}:{e.2}"

/-- events in order, state -/
def rows : Rows :=
  (events.map fun e => [e]) ++
  ([("Stop", ""), ("PreToolUse", ""), ("PreCompact", "")].flatMap fun a => events.map fun b => [a, b]) |>.map
    fun es => [String.intercalate " " (es.map text), state_ (kept es)]

end EventsVectors
