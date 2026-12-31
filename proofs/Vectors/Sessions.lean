/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Sessions
import Vectors.Shared

/-! Which session a name selects, which are stopped, forgotten and started. -/

namespace SessionsVectors
open Dotfiles.Sessions Vectors

def tries : List String :=
  ["web", "a", "", "-", "-a", "--all", "a-", "_x", "0", "a:b", ":", "a.b", "A", "a b", " a", "a/b", "..", "=a", "$1", "%1", "é", "a*",
   String.ofList (List.replicate 48 'x'), String.ofList (List.replicate 49 'x')]

/-- a name, whether it can be given, and the target tmux is asked for -/
def names : Rows :=
  tries.map fun n => [n, flag (nameOk n.toList), if one n.toList then "=" ++ n ++ ":" else "refused"]

/-- what is live, and the name the next claude gets -/
def freeNames : Rows :=
  let name (n : Nat) := if n = 1 then "claude" else s!"claude-{n}"
  [[], ["web"], ["claude"], ["claude-2"], ["claude", "claude-2"], ["claude-3", "claude", "claude-2"],
   ["claude", "claude-10"], ["claude-10", "claude-1"], ["xclaude"], (List.range 12).map fun i => name (i + 1)].map fun l =>
    [" ".intercalate l, name (free name l 1 l.length)]

/-- the words after the name; the folder and the command, "|" between words -/
def args : Rows :=
  [[], ["--"], ["--cwd"], ["--cwd", "D"], ["--cwd", "D", "--"], ["--cwd", "D", "ls", "-l"], ["--cwd", "D", "--", "--cwd", "x"],
   ["--", "--cwd", "x"], ["ls", "--cwd", "x"], ["ls", "--"], ["--", "--", "x"], ["-x"], ["sh", "", "a  b"]].map fun w =>
    ["|".intercalate w] ++ match newArgs w with
      | none => ["usage", "-"]
      | some (dir, command) => [dir.getD "none", "|".intercalate command]

/-- a file with 0 for its NULs, and the words read from it -/
def files : Rows :=
  ["", "0", "a0", "a", "ab0cd0", "ab0cd", "a00b0", "0a0", "a b0 0"].map fun f =>
    [f, "|".intercalate ((decode [] (f.toList.map fun c => if c = '0' then '\x00' else c)).map String.ofList)]

def said : Said → String
  | .stopped => "stopped" | .hadEnded => "had ended" | .unknown => "unknown" | .failed => "failed"

def list (l : List String) : String := " ".intercalate l

def lives : List (List Name) := [[], ["web"], ["api"], ["web", "api"], ["webs"]]
def saveds : List (List Name) := [[], ["web"], ["api"], ["api", "web"]]

/-- the runtime ends it, what it says is live ("?" when it does not say), what
is saved; what is said of `dot session stop web`, and what is still saved -/
def stops : Rows :=
  bools.flatMap fun ended => (none :: lives.map some).flatMap fun live => saveds.map fun saved =>
    let r := stop "web" ended live saved
    [flag ended, match live with | none => "?" | some l => list l, list saved, said r.1, list r.2]

/-- the name, what is live and saved, a dry run, `--yes`; what is started -/
def restores : Rows :=
  [none, some "web", some "gone"].flatMap fun only => lives.flatMap fun live => saveds.flatMap fun saved =>
    [(false, true), (true, true), (false, false)].map fun (dry, yes) =>
      [only.getD "", list live, list saved, flag dry, flag yes, match plan only live saved with
        | none => "refused"
        | some p => list (starts dry yes false p)]

end SessionsVectors
