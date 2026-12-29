/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Machine
import Vectors.Shared

/-! What `dot system` changes on the machine, and what it leaves. -/

namespace MachineVectors
open Dotfiles.Machine Vectors

def came : Step → String | .done => "done" | .later => "later" | .failed => "failed"
def list (l : List String) : String := " ".intercalate l

def outcomes : List Step := [.done, .later, .failed]

/-- how the phases of an update end; which ran, which failed, its status -/
def updates : Rows :=
  outcomes.flatMap fun a => outcomes.flatMap fun b => outcomes.flatMap fun c => outcomes.map fun d =>
    let r := steps [("dotfiles", a), ("mise", b), ("pins", c), ("prune", d)]
    [came a, came b, came c, came d, list r.tried, list r.failed, if r.ok then "0" else "1"]

/-- the same for the two steps of the scheduled job -/
def jobs : Rows :=
  [Step.done, .failed].flatMap fun a => [Step.done, .failed].map fun b =>
    let r := steps [("caches", a), ("logs", b)]
    [came a, came b, list r.tried, list r.failed, if r.ok then "0" else "1"]

def answer : Option Bool → String | none => "?" | some b => flag b

/-- whether something is not committed, how many commits are only here;
whether the checkout is moved -/
def pulls : Rows :=
  [none, some true, some false].flatMap fun c => [0, 1, 3].map fun n => [answer c, toString n, came (mayPull c n)]

/-- whether a tool is missing, whether dot runs from an old version, how many
are old; what the step comes to and how many go. Where dot runs from one there
is one. -/
def prunes : Rows :=
  [none, some true, some false].flatMap fun m =>
    [(some false, 0), (some false, 2), (some true, 1), (some true, 3), (none, 2)].map fun (r, n) =>
      let (s, gone) := prune m r n
      [answer m, answer r, toString n, came s, toString gone]

/-- A cache: a its folder is absent, t its tool is, f the prune fails, w it
works. -/
def cache (name : String) : Char → Cache
  | 'a' => ⟨name, false, true, true⟩
  | 't' => ⟨name, true, false, true⟩
  | 'f' => ⟨name, true, true, false⟩
  | _ => ⟨name, true, true, true⟩

/-- `--yes`, a terminal, the answer there, the caches of uv, pip and go; the
folders pruned below the root R, and the status -/
def cleans : Rows :=
  let all := "atfw".toList
  let row := fun (yes, terminal, ans) (u, p, g) =>
    let r := clean "R" yes terminal ans [cache "uv" u, cache "pip" p, cache "go" g]
    [flag yes, flag terminal, flag ans, String.ofList [u, p, g], list r.1, if r.2 then "0" else "1"]
  (all.flatMap fun u => all.flatMap fun p => all.map fun g => row (true, false, false) (u, p, g)) ++
    ([(false, false, false), (false, false, true), (false, true, false), (false, true, true), (true, true, false)].flatMap fun a =>
      [('w', 'w', 'w'), ('a', 'w', 'f'), ('a', 'a', 'a')].map (row a))

def whenText : Option When → String | none => "off" | some .weekly => "weekly" | some .daily => "daily"

/-- what was set, what is asked, whether the scheduler takes it; the job's
file, what is recorded, whether it is loaded, and the status -/
def schedules : Rows :=
  [none, some .weekly, some .daily].flatMap fun was => [none, some .weekly, some .daily].flatMap fun want => bools.map fun takes =>
    let (s, ok) := schedule (schedule ⟨none, none, false⟩ was true).1 want takes
    [whenText was, whenText want, flag takes, whenText s.job, whenText s.recorded, if ok then flag s.loaded else "-", if ok then "0" else "1"]

def sources : List (Source × String) := [(.missing, "missing"), (.link, "link"), (.other, "file"), (.folder, "folder")]
def homes : List (Home × String) :=
  [(.missing, "missing"), (.empty, "empty"), (.full, "full"), (.closed, "closed"), (.file, "file"), (.linked, "linked"),
   (.linkElsewhere, "elsewhere")]
def told : Told → String
  | .linked => "LINK" | .already => "OK" | .kept => "SKIP" | .waiting => "SKIP" | .failed => "ERR"

/-- the folder in iCloud Drive, what is in your home, whether a link can be
made; what is in your home then, what is said, and the status -/
def links : Rows :=
  sources.flatMap fun (s, sn) => homes.flatMap fun (h, hn) => bools.map fun works =>
    let (after, t) := link s h works
    [sn, hn, flag works, (homes.lookup after).getD "", told t, if t = .failed then "1" else "0"]

end MachineVectors
