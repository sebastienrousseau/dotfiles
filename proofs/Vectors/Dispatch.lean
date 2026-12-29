/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## Dispatch: every name `dot` knows, and near misses of each -/

namespace DispatchVectors
open Dotfiles Dotfiles.Dispatch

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
     ["theme", "wallpaper", "zz", "--help"], ["theme", "--help", "zz"], ["sync", "zz", "--help"], ["help", "", "x"]] ++
    -- Words of FEATURE-MATRIX.md that a plugin resolves by itself.
    [["ai", "tools"], ["ai", "tools", "install"], ["ai", "watch", "service", "status"], ["ai", "dash", "--help"], ["ai", "eco"], ["ai", "doctor"], ["ai", "delegate", "a b"], ["ai", "chat"],
     ["ai", "serve"], ["ai", "run", "claude", "a b"], ["mcp", "doctor"], ["mcp", "doctor", "--json"], ["mcp", "registry"],
     ["agent", "a2a-card"], ["agent", "conformance", "--strict"], ["fleet", "events", "5"], ["fleet", "ns"],
     ["fleet", "enforce", "set", "strict"], ["shell", "alias", "status", "--tiers"]]

/-- Options: one that nothing declares, in each place it can stand, and every
declared one, alone, with a value and with a misspelling. -/
def optionLines : List (List String) :=
  (keys real.commands).flatMap (fun ws => [ws ++ ["--no-such-option"], ws ++ ["a", "-Z"], ws ++ ["--", "-Z"]]) ++
  (keys real.domains).flatMap (fun ws => [ws ++ ["--json"], ws ++ ["-n", "x"], ws ++ ["--yes=1"]]) ++
  real.options.flatMap (fun o =>
    let ws := words o.key
    [ws ++ ["--" ++ o.a], ws ++ ["--" ++ o.a, "-Z"], ws ++ ["--" ++ o.a ++ "=-Z", "x"], ws ++ ["--" ++ o.a ++ "x"]] ++
      if o.b = "" then [] else [ws ++ ["-" ++ o.b], ws ++ ["y", "-" ++ o.b, "x"]]) ++
  -- The options every command takes, in each place they can stand.
  (keys real.commands).flatMap (fun ws => [ws ++ ["--plain"], ws ++ ["-q", "x", "--no-color", "--", "--quiet"]]) ++
  (keys real.domains).flatMap (fun ws => [ws ++ ["--no-motion"], ws ++ ["zz", "--quiet"], ws ++ ["--plain", "-Z"]]) ++
  [["fleet", "apply", "--cmd", "--quiet", "--plain"], ["agent", "run", "--plain", "claude", "--plain"], ["help", "--plain"],
   ["help", "tool", "--plain"], ["version", "--no-color"], ["update", "-q"], ["--plain"], ["--plain", "theme"], ["-v", "tool", "list", "-q"],
   ["config", "apply", "--sandbox", "--plain"], ["config", "apply", "--plain", "--sandbox"], ["ai", "a b", "--quiet"]] ++
  [["config", "apply", "--sandbox", "-Z"], ["config", "apply", "-Z"], ["doctor", "perf", "--ready", "--pty", "--foo"],
   ["update", "--dry-rnu"], ["shell", "clean", "-"], ["shell", "clean", "--="], ["shell", "clean", "-1"], ["theme", "undo", "-Z"]]

def show_ : Outcome → List String
  | .entry d args lock => [bar ("entry" :: d :: args), lock.getD "-"]
  | .module m args lock => [bar ("module" :: m :: args), lock.getD "-"]
  | .user w args => [bar ("user" :: w :: args), "-"]
  | .shown => ["shown", "-"]
  | .refused n => [s!"refused|{n}", "-"]

/-- The user commands of the replay: one, and `ui`, whose name a domain has. -/
def users (w : String) : Bool := w = "user-word" || w = "ui"

def rows : List (List String) :=
  (spellings.flatMap nearMisses ++ otherNames.flatMap (fun ws => [ws, ws ++ ["zz"]]) ++ others ++ optionLines).eraseDups.map fun ws =>
    bar ws :: show_ (dispatch real users ws)

end DispatchVectors
