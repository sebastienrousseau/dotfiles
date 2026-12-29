/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Context
import Vectors.Shared

/-! What is copied of CLAUDE.md, and where a skill goes. -/

namespace ContextVectors
open Dotfiles.Context Vectors

/-- A line in a letter. -/
def letter : Line → String
  | .opens true => "o" | .opens false => "O" | .closes => "c" | .blank => "b"
  | .title => "t" | .rule => "r" | .pointer => "p" | .text n => toString n

def word (l : List Line) : String := String.join (l.map letter)

def all : List Line := [.opens true, .opens false, .closes, .blank, .title, .rule, .pointer, .text 1]

def exactly : Nat → List (List Line)
  | 0 => [[]]
  | n + 1 => all.flatMap fun x => (exactly n).map (x :: ·)

/-- Longer ones: a comment after the fifth line, content on both sides of a
rule, a comment that never ends. -/
def longer : List (List Line) :=
  [[.opens false, .text 0, .text 0, .text 0, .text 0, .text 0, .closes, .blank, .title, .blank, .text 1, .rule, .blank, .text 2],
   [.title, .blank, .text 1, .text 2, .text 3, .opens true, .text 4, .opens false, .text 5, .closes, .text 6],
   [.text 1, .text 2, .text 3, .text 4, .opens false, .text 5, .closes, .text 6],
   [.text 1, .opens false, .text 2, .text 3, .text 4, .opens true, .text 5],
   [.opens false, .text 1, .text 2, .text 3, .text 4, .text 5, .text 6],
   [.opens true, .text 1, .text 2, .blank, .text 3],
   [.text 1, .rule, .blank, .pointer, .blank, .text 2, .pointer, .rule, .text 3, .pointer]]

/-- the file, and what of it is copied -/
def bodies : Rows :=
  ((exactly 1 ++ exactly 2 ++ exactly 3 ++ longer).map fun f => [word f, word (body f)])

def spot : Spot → String | .empty => "empty" | .same => "same" | .other => "other"

/-- what is in the two places, `--force`, and where the skill is copied to -/
def copies : Rows :=
  [Spot.empty, .same, .other].flatMap fun a => [Spot.empty, .same, .other].flatMap fun b => bools.map fun f =>
    [spot a, spot b, flag f, match todo f [a, b] with
      | none => "refused"
      | some l => " ".intercalate (l.map toString)]

end ContextVectors
