/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Prompt
import Vectors.Shared

/-! Prompts, answers and commands in every order, and what each command and
the last prompt were given. -/

namespace PromptVectors

open Dotfiles.Prompt Vectors

def letter : Event → String
  | .prompt n => s!"p{n}"
  | .miseAnswers => "m"
  | .starshipAnswers => "s"
  | .command e g => "c" ++ (if e then "e" else "") ++ (match g with | some d => toString d | none => "")

def answers : List (List Event) :=
  [[], [.miseAnswers], [.starshipAnswers], [.miseAnswers, .starshipAnswers], [.starshipAnswers, .miseAnswers]]

def commands : List Event :=
  [.command false none, .command true none, .command false (some 1), .command true (some 1)]

def traces : List (List Event) :=
  ([.prompt 0, .prompt 1].flatMap fun p => answers.flatMap fun a => commands.map fun c => p :: a ++ [c]).flatMap
    fun one => [[.prompt 0], [.prompt 0, .prompt 0], [.prompt 1, .miseAnswers], [.prompt 0, .starshipAnswers]].map
      fun two => one ++ two

def text : Text → String
  | .plain => "plain"
  | .full d s => s!"full({d},{s})"

def seen (s : State) : List Event → List String
  | [] => []
  | e :: es => (match e with
      | .command .. => let now := settle s; [s!"{now.env.1}:{now.env.2}"]
      | _ => []) ++ seen (step s e) es

def first : State := ⟨0, 0, (0, 0), 0, none, none, .plain, none⟩

/-- events, the environment of each command, the prompt at the end -/
def rows : Rows :=
  traces.map fun t =>
    [String.intercalate " " (t.map letter), String.intercalate " " (seen first (t ++ [.command false none])),
     text (run first t).text]

end PromptVectors
