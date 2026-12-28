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

/-! ## A setup's wait, its scripts and its state files -/

namespace SetupVectors
open Setup

def opt : Option Nat → String
  | some n => toString n
  | none => "never"

def flag (b : Bool) : String := if b then "yes" else "no"

/-- Deadline, start, when the other ends: when the wait ended, and how. A
turn of the loop takes one second. -/
def waits : List (List String) :=
  [0, 1, 3, 5].flatMap fun deadline => [0, 2, 5, 6].flatMap fun start =>
    ([0, 1, 2, 3, 4, 5, 6, 9].map some ++ [none]).filterMap fun ends =>
      (Setup.wait deadline ends (fun _ => 1) 20 start).map fun w : Waited =>
        [toString deadline, toString start, opt ends, toString w.at_, if w.done then "ended" else "handed over"]

def systems : List (String × System) := [("Darwin", .darwin), ("Linux", .linux), ("FreeBSD", .other)]
def bools : List Bool := [true, false]

def besides : List (List String) :=
  systems.flatMap fun (os, s) => bools.flatMap fun ready => Table.provisioning.map fun n =>
    [os, flag ready, n, " ".intercalate (beside s ready n)]

def plans : List (List String) :=
  let all := Table.provisioning
  let without := fun (ns : List String) => all.filter fun n => !(ns.any fun k => begins n (k ++ "-"))
  [all, without ["10"], without ["05", "15"], without ["10", "15", "26"], all.take 1, []]

/-- System, ready, planned scripts, the ones that fail: what the run prints
it starts, beside (+) or in front or reports (=), and what it leaves. -/
def runs : List (List String) :=
  systems.flatMap fun (os, s) => bools.flatMap fun ready =>
    if os ≠ "Linux" && !ready then [] else plans.flatMap fun plan =>
      [[], ["run_onchange_15-ai-cli-tools.sh.tmpl", "run_once_install_zsh.sh.tmpl"]].map fun failing =>
        let d := whole ⟨besideNames s ready, fun _ => 1, fun _ => 0⟩ plan 0
        let code := fun n => if failing.contains n then "7" else "0"
        let status := statusAt d.last d.events code
        let printed := d.events.flatMap fun e =>
          (if e.front then (d.pids.filter (·.2 = e.start)).map ("+" ++ short ·.1) else []) ++ ["=" ++ short e.name]
        [os, flag ready, " ".intercalate plan, " ".intercalate failing, " ".intercalate printed,
          showLeft plan status, showFailed status, toString (result status)]

def names : List String :=
  Table.provisioning ++ ["other.sh", "run_onchange_7x.sh", "run_once_12-a.sh.tmpl.sh", "run_onchange_-b.sh", "a"]

/-- A plan and a status file: what is left and what failed. -/
def states : List (List String) :=
  let some_ := names.zipIdx.map fun (n, i) => (n, ["0", "1", "skipped", "127"].getD (i % 4) "0")
  [0, 1, 2, 3, 4].flatMap fun k =>
    let plan := names.zipIdx.filterMap fun (n, i) => if (i + k) % 3 = 0 then none else some n
    [[], some_.take 5, some_.drop 9, some_].map fun status =>
      [" ".intercalate plan, " ".intercalate (status.map fun s => s.1 ++ ":" ++ s.2), showLeft plan status,
        showFailed status]

/-- `--all`, what the script holds and its last success held: planned? -/
def prepared : List (List String) :=
  bools.flatMap fun all => [some 1, none].flatMap fun hash => [some 1, some 2, none].map fun recorded =>
    [flag all, opt hash, opt recorded, flag (planned all hash recorded)]

end SetupVectors

def main : IO Unit := do
  write "setup-wait" SetupVectors.waits
  write "setup-beside" SetupVectors.besides
  write "setup-run" SetupVectors.runs
  write "setup-state" SetupVectors.states
  write "setup-prepare" SetupVectors.prepared
  write "listing" ListingVectors.rows
  write "dispatch" DispatchVectors.rows
