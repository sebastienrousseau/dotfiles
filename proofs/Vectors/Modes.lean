/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Modes
import Vectors.Shared

/-! Under which profile a command starts, and what a new mode keeps. -/

namespace ModesVectors
open Dotfiles.Modes Vectors

/-- The profiles file of the replay, strict and with delegation or not. -/
def config (strict delegation : Bool) : Config where
  strict := strict
  roles := [("viewer", ["ask"]), ("developer", ["ask", "apply"]), ("admin", ["ask", "apply", "audit", "gone"])]
  profiles := [("ask", false), ("apply", true), ("audit", true)]
  delegation := delegation
  delegates := [("reader", "ask"), ("tester", "apply"), ("reviewer", "audit"), ("ghost", "gone")]

def answer : Answer → List String
  | .refused => ["refused", "-"]
  | .warned p => ["warned", p]
  | .starts p => ["starts", p]

def ways : List (String × Way) :=
  (["ask", "apply", "audit", "gone", "Apply"].map fun p => ("set " ++ p, .set p)) ++
  (["ask", "apply", "audit", "gone"].map fun p => ("run " ++ p, .run p)) ++
  (["reader", "tester", "reviewer", "ghost", "nobody"].map fun n => ("delegate " ++ n, .delegate n)) ++
  (["ask", "audit", "gone"].map fun p => ("replay " ++ p, .replay p))

/-- strict, delegation, role, profile now, what is asked; and the answer with
the profile the command gets -/
def starts : Rows :=
  bools.flatMap fun s => bools.flatMap fun d => ["viewer", "developer", "admin", "stranger"].flatMap fun role =>
    ["ask", "apply"].flatMap fun now =>
      (ways.filter fun w => match w.2 with | .delegate _ => true | _ => d && now = "ask").map fun (text, w) =>
        [flag s, flag d, role, now, text] ++ answer (ask (config s d) role now w)

/-- the words, a comma between them ("n" is a word of two lines); and the
profile and the words that are kept -/
def saved : Rows :=
  [["apply", "echo", "a"], ["probe"], ["apply"], ["gone", "x"], ["ask", "", "a  b"], ["audit", "apply", "echo"],
   ["echo", "", "-n", "z"], ["probe", "n", "n"], ["ask", "--", "x"], ["probe", "--args", "x"], ["", "x"], ["apply", "ask"]].map fun w =>
    [",".intercalate w] ++ match save (config false false) "ask" w with
      | none => ["refused", "-"]
      | some (p, argv) => [p, ",".intercalate argv]

def lines (s : State) : String := " ".intercalate (s.map fun (n, v) => n ++ "=" ++ v)

def states : List State :=
  [[], [("PROFILE", "ask")], [("ROLE", "admin"), ("PROFILE", "ask")], [("SANDBOX", "off"), ("PROFILE", "ask")],
   [("ROLE", "admin"), ("SANDBOX", "on"), ("PROFILE", "ask"), ("APPROVAL", "manual")],
   [("ROLE", "viewer"), ("ROLE", "admin")], [("ROLE", "admin"), ("ROLE", "")], [("SANDBOX", "on"), ("SANDBOX", "off")]]

def limits (profile : String) : State :=
  let l := if profile = "ask" then ["manual", "read-only", "off", "strict", "1"] else ["on-request", "workspace-write", "on", "strict", "6"]
  ["APPROVAL", "FILESYSTEM", "NETWORK", "MCP_PROFILE", "MAX_STEPS"].zip l

/-- the file before, the option for the sandbox, the profile; the file after -/
def kept : Rows :=
  states.flatMap fun s => ["", "off"].flatMap fun o => ["ask", "apply"].map fun p =>
    [lines s, if o = "" then "" else "--no-sandbox", p, lines (keep s o p (limits p))]

end ModesVectors
