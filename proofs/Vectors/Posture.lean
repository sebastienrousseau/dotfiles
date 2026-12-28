/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Export
import Dotfiles.Posture
import Vectors.Shared

/-! The controls of a machine, reports of another, and the manifest of
installed tools. -/

namespace PostureVectors

open Dotfiles.Posture Vectors

def status : Status → String
  | .pass => "pass"
  | .fail => "fail"
  | .unknown => "unknown"

/-- passed and failed checks, policy file, its check, both controls -/
def controls : Rows :=
  [none, some (0, 0), some (3, 0), some (3, 2), some (0, 1)].flatMap fun d => bools.flatMap fun f =>
    [none, some true, some false].map fun v =>
      [(d.map fun d => s!"{d.1} {d.2}").getD "-", flag f, (v.map flag).getD "-", status (health d), status (policy f v)]

def full : List (String × String) := names.map (·, "pass")

def reports : List (List (String × String)) :=
  [full, [], full ++ [("extra", "fail")], ("doctor", "fail") :: full, full ++ [("doctor", "fail")]] ++
  names.flatMap fun n => [full.filter (·.1 ≠ n)] ++
    ["fail", "unknown", "PASS", ""].map fun s => full.map fun c => if c.1 = n then (n, s) else c

/-- controls of a report, as they are read, whether all pass -/
def read : Rows :=
  reports.map fun r =>
    [String.intercalate " " (r.map fun c => s!"{c.1}={c.2}"),
     String.intercalate " " ((checked r).map fun c => s!"{c.1}={status c.2}"), flag (allPass r)]

/-- shape, signers file, matches, trusted, age in seconds with a limit of
1000, whether the report is believed -/
def judged : Rows :=
  bools.flatMap fun s => bools.flatMap fun g => bools.flatMap fun m => bools.flatMap fun t =>
    [none, some (-2000), some (-200), some 0, some 900, some 1100].map fun (a : Option Int) =>
      [flag s, flag g, flag m, flag t, (a.map toString).getD "-", flag (verified ⟨s, g, m, t, a⟩ 1000)]

/-- installed versions, the manifest's records, lines of ndjson -/
def exported : Rows :=
  let versions : List (List String) := [[], ["1.0"], ["1.0", "2.0"]]
  let installed : List Dotfiles.Export.Installed :=
    [] :: (versions.flatMap fun a => versions.flatMap fun b => [[("node", a)], [("node", a), ("go", b)]]).eraseDups
  installed.map fun i =>
    [String.intercalate " " (i.map fun t => s!"{t.1}={String.intercalate "," t.2}"),
     String.intercalate " " ((Dotfiles.Export.tools i).map fun t => s!"{t.1}@{t.2}"),
     toString (Dotfiles.Export.lines i)]

end PostureVectors
