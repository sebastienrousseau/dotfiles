/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Starts
import Vectors.Shared

/-! What is started, by the words of `dot ai start` and `dot ai run`. -/

namespace StartsVectors
open Dotfiles.Starts Vectors

def text (w : List String) : String := "|".intercalate w

def box : Option Bool → String | none => "-" | some true => "on" | some false => "off"

def heads : List (List String) :=
  [[], ["--bg"], ["--sandbox"], ["--no-sandbox"], ["--no-network"], ["--name", "n"], ["--name"], ["--name", "--bg"],
   ["--cwd", "d"], ["--cwd", "--sandbox"], ["--bg", "--role", "review"], ["--role", "boss2"], ["--role"], ["--role", "--bg"], ["--name", "--no-network"], ["--name", "", "--bg"], ["-x"], ["--sandbox", "--bg"],
   ["--no-sandbox", "--sandbox"], ["--sandbox", "--no-sandbox"], ["--bg", "--name", "n", "--cwd", "d", "--sandbox", "--no-network"]]

def tails : List (List String) :=
  [[], ["codex"], ["codex", "fix", "it"], ["codex", "--bg"], ["codex", "use", "--sandbox"], ["codex", "--no-network"],
   ["codex", "", "--no-sandbox"], ["", "codex"]]

/-- the words; whether it starts in a terminal of its own; and in one: its
name, role, folder, sandbox, network, agent and task -/
def starts : Rows :=
  heads.flatMap fun h => tails.map fun t =>
    let words := h ++ t
    [text words, flag (wantsBg words)] ++ match background words with
      | some (o, agent, task) =>
        if agent = "" then ["usage"]
        else [o.name.getD "", o.role.getD "", o.cwd.getD "", box o.box, flag o.net, agent, text task]
      | none => ["usage"]

def prompts : List (List String) :=
  [[], ["fix"], ["fix", "the", "bug"], ["fix the bug"], ["", "fix"], [""], ["fix", "", "it"], ["--style", "p", "fix"], ["fix", "-p", "p"],
   ["fix", "--pattern"], ["--style", "--sandbox", "fix"], ["fix", "--sandbox"], ["--no-network", "fix", "it"], ["fix", "--no-sandbox"],
   ["--sandbox", "fix", "--no-sandbox"], ["--bg", "fix"], ["-x"], ["--style", "p"]]

/-- the words; the agent, the pattern, sandbox, network and the prompt -/
def onceRows : Rows :=
  [[], ["codex"], ["claude"], ["nobody"], ["--sandbox", "codex"], ["--no-network", "--no-sandbox", "codex"], ["fix", "codex"]].flatMap fun h =>
    prompts.map fun p =>
      let words := h ++ p
      [text words] ++ match oneshot ["claude", "codex"] {} words with
        | some (agent, r) => [agent, r.pattern.getD "", box r.opts.box, flag r.opts.net, " ".intercalate r.prompt]
        | none => ["usage"]

end StartsVectors
