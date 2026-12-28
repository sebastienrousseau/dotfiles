/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau

  Writes what the proved models answer to `vectors/*.tsv`. The tests in
  tests/unit/proofs/ replay each file against the real functions, so a model
  and the code it stands for cannot drift apart unnoticed.
-/
import Dotfiles

open Dotfiles

def write (name : String) (rows : List (List String)) : IO Unit := do
  IO.FS.writeFile s!"vectors/{name}.tsv" (String.join (rows.map fun r => "\t".intercalate r ++ "\n"))
  IO.println s!"{name}: {rows.length}"

/-! ## Dispatch: every name `dot` knows, and near misses of each -/

namespace DispatchVectors
open Dispatch

def bar (ws : List String) : String := "|".intercalate ws

def keys (l : List Table.Row) : List (List String) := l.map (words ·.key)

/-- Every spelling in the tables, as words: the new ones, then the rest. -/
def spellings : List (List String) := keys (real.domains ++ real.objects ++ real.commands)
def otherNames : List (List String) := keys (real.runs ++ real.aliases) ++ real.routes.map (words ·.1)

/-- A spelling with its last word misspelt. -/
def misspelt (ws : List String) : List String := ws.dropLast ++ [(ws.getLast?.getD "") ++ "q"]

def nearMisses (ws : List String) : List (List String) :=
  [ws, ws ++ ["zz", "a b"], misspelt ws, ws ++ ["--help"], ws ++ ["--", "--help"]]

def others : List (List String) :=
  let few := (spellings ++ otherNames).filter fun ws => ws.length = 1
  few.flatMap (fun ws => [["help"] ++ ws, ["help"] ++ ws ++ ["zz"], ["-v"] ++ ws, ws ++ ["-h", "x"], ws ++ ["--foo"],
      ws ++ [""]]) ++
    [[], [""], ["", "theme"], ["-v"], ["-V", "x"], ["--version", "--help"], ["-v", "-V"], ["--foo"], ["-x", "theme"],
     ["@theme"], ["@theme", "set"], ["Theme"], ["theme "], ["user-word"], ["user-word", "a", "--b"], ["../x"],
     ["help", "all"], ["help", "--all"], ["help", "--json"], ["help", "palette"], ["help", "PALETTE"],
     ["help", "nosuchword"], ["help", "theme", "wallpaper", "set"], ["theme", "wallpaper", "set", "x", "--help"],
     ["theme", "wallpaper", "zz", "--help"], ["theme", "--help", "zz"], ["sync", "zz", "--help"], ["help", "", "x"]]

def show_ : Outcome → List String
  | .entry d args lock => [bar ("entry" :: d :: args), lock.getD "-"]
  | .module m args lock => [bar ("module" :: m :: args), lock.getD "-"]
  | .user w args => [bar ("user" :: w :: args), "-"]
  | .shown => ["shown", "-"]
  | .refused n => [s!"refused|{n}", "-"]

/-- The user commands of the replay: one, and `ui`, whose name a domain has. -/
def users (w : String) : Bool := w = "user-word" || w = "ui"

def rows : List (List String) :=
  (spellings.flatMap nearMisses ++ otherNames.flatMap (fun ws => [ws, ws ++ ["zz"]]) ++ others).eraseDups.map fun ws =>
    bar ws :: show_ (dispatch real users ws)

end DispatchVectors

/-! ## What help and completions list -/

namespace ListingVectors
open Dispatch Listing

def rows : List (List String) :=
  let (listed, hidden) := helpAll real
  listed.map (["help", ·]) ++ [["planned", toString hidden]] ++
    ("" :: "help" :: "theme wallpaper set" :: (offered real).filter (children real · ≠ [])).map fun path =>
      ["offer", path, " ".intercalate (children real path)]

end ListingVectors

def main : IO Unit := do
  write "listing" ListingVectors.rows
  write "dispatch" DispatchVectors.rows
