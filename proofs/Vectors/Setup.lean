/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## A setup's wait, its scripts and its state files -/

namespace SetupVectors
open Dotfiles Dotfiles.Setup Vectors

/-- Deadline, start, when the other ends: when the wait ended, and how. A
turn of the loop takes one second. -/
def waits : List (List String) :=
  [0, 1, 3, 5].flatMap fun deadline => [0, 2, 5, 6].flatMap fun start =>
    ([0, 1, 2, 3, 4, 5, 6, 9].map some ++ [none]).filterMap fun ends =>
      (Setup.wait deadline ends (fun _ => 1) 20 start).map fun w : Waited =>
        [toString deadline, toString start, opt ends, toString w.at_, if w.done then "ended" else "handed over"]

def systems : List (String × System) := [("Darwin", .darwin), ("Linux", .linux), ("FreeBSD", .other)]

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
