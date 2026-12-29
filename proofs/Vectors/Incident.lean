/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Incident
import Vectors.Shared

/-! Which agents are paused, what is paused with them, and what goes on. -/

namespace IncidentVectors
open Dotfiles.Incident Vectors

def nat (n : Nat) : String := toString n
def list (l : List Nat) : String := " ".intercalate (l.map nat)

def state (p : Proc) : String := if p.ended then "Z" else if p.stopped then "T" else "S"

/-- A process in a word: number, parent, state, agent or not. -/
def word (p : Proc) : String :=
  ":".intercalate [nat p.pid, nat p.parent, state p, if p.agent then "claude" else "-"]
def table (t : Table) : String := " ".intercalate (t.map word)

def runs (pid parent : Nat) (agent : Bool := false) : Proc := ⟨pid, parent, false, false, agent⟩

/-- Three processes, below the first of all or below each other in every way,
round and round included. -/
def three : List (List Nat) :=
  [1, 11, 12].flatMap fun a => [1, 10, 12].flatMap fun b => [1, 10, 11].map fun c => [a, b, c]
def built (parents : List Nat) (agents : List Bool) : Table :=
  ([10, 11, 12].zip (parents.zip agents)).map fun (n, p, a) => runs n p a

def agents3 : List (List Bool) := bools.flatMap fun a => bools.flatMap fun b => bools.map fun c => [a, b, c]

/-- A shell with an agent, which runs a tool, an agent of its own and this
very command; another agent beside it. -/
def busy : Table :=
  [runs 1 0, runs 20 1, runs 21 20 true, runs 22 21, runs 23 21 true, runs 24 23, runs 25 22, runs 30 20 true,
   runs 31 30, runs 32 31 true, runs 33 32]

def picked : List (Table × Nat) :=
  (three.flatMap fun p => agents3.map fun a => (built p a, 12)) ++
  ([1, 20, 21, 22, 24, 25, 33, 99].map fun me => (busy, me)) ++ [([], 1), ([runs 10 10 true], 1), ([runs 10 10 true], 10)]

/-- the processes, this command, and the agents that may be paused -/
def roots_ : Rows := picked.map fun (t, me) => [table t, nat me, list (roots t me)]

def withStates (t : Table) (ended stopped : Nat) : Table :=
  t.map fun p => { p with ended := p.pid == ended, stopped := p.pid == stopped }

/-- A chain, a wide family, and a ring of n. -/
def chain (n : Nat) : Table := (List.range n).map fun i => runs (i + 10) (if i = 0 then 1 else i + 9)
def family (n : Nat) : Table := (List.range n).map fun i => runs (i + 10) (if i = 0 then 1 else 10)
def ring (n : Nat) : Table := (List.range n).map fun i => runs (i + 10) (if i = 0 then n + 9 else i + 9)

def looked : List (Table × Nat) :=
  (three.flatMap fun p => [(0, 0), (11, 12)].map fun (e, s) => (withStates (built p [false, false, false]) e s, 10)) ++
  ([1, 20, 21, 30, 33, 99].map fun r => (busy, r)) ++ [([], 5), (chain 40, 10), (family 40, 10), (ring 40, 10)]

/-- the processes, one of them, and it with all below it: number and state -/
def trees : Rows := looked.map fun (t, r) =>
  [table t, nat r, " ".intercalate ((tree t r).map fun p => nat p.pid ++ ":" ++ state p)]

/-- What one look finds, with when each was born. -/
abbrev Look := List (Proc × String)
def births (l : List (Nat × String)) : Births := fun pid => ((l.find? (·.1 == pid)).map (·.2)).getD ""
def seen (l : Look) : Table × Births := (l.map (·.1), births (l.map fun (p, b) => (p.pid, b)))
def born (l : Look) : String := " ".intercalate (l.map fun (p, b) => word p ++ ":" ++ b)

def halted (p : Proc) : Proc := { p with stopped := true }

def agent : Proc × String := (runs 21 1 true, "a")
def tool : Proc × String := (runs 22 21, "b")
def child : Proc × String := (runs 23 22, "c")

/-- The looks of a suspend, and what runs when it is resumed. -/
def incidents : List (List Look × List (Nat × String)) :=
  let same := [(21, "a"), (22, "b"), (23, "c")]
  [([[agent], [agent]], same),
   ([[agent, tool], [agent, tool]], same),
   -- the tool starts one more before it is stopped
   ([[agent, tool], [agent, tool, child], [agent, tool, child]], same),
   -- the number of the tool is another's by the time of the resume; or gone
   ([[agent, tool], [agent, tool]], [(21, "a"), (22, "z")]),
   ([[agent, tool], [agent, tool]], [(21, "a")]),
   ([[agent, tool], [agent, tool]], []),
   -- somebody had stopped the tool
   ([[agent, (halted tool.1, "b"), child], [agent, tool, child]], same),
   ([[(halted agent.1, "a")]], same),
   -- one that ended between the list and the look at its birth
   ([[agent, (tool.1, "")], [agent]], same),
   -- the number of the tool is another's within the suspend
   ([[agent, tool], [agent, (tool.1, "z")]], same),
   ([[agent, tool], [agent, (tool.1, "z")]], [(21, "a"), (22, "z")]),
   ([[agent, tool, (runs 40 1, "x"), (runs 41 40 true, "y")], [agent, tool]], same ++ [(40, "x"), (41, "y")]),
   ([[agent, ({ tool.1 with ended := true }, "b")], [agent]], same),
   ([[]], same)]

/-- An agent that starts a new process before every look. -/
def restless (n : Nat) : List Look :=
  (List.range n).map fun i => agent :: (List.range i).map fun j => (runs (j + 30) 21, "n")

def restlessOnes : List (List Look × List (Nat × String)) :=
  let last : Look := agent :: (List.range 4).map fun j => (runs (j + 30) 21, "n")
  [(restless 5 ++ [last], [(21, "a"), (31, "n")]), (restless 12, [(21, "a"), (31, "n")])]

def signal (looks : List Look) (later : List (Nat × String)) : List String :=
  let r := pause 21 ((looks.take 10).map seen) []
  ["/".intercalate (looks.map born), " ".intercalate (later.map fun (p, b) => nat p ++ ":" ++ b),
   list r.2.1, flag r.2.2, list (wake (births later) r.1)]

/-- what each look finds, what runs at the resume, who is sent a stop, whether
suspend is content, and who goes on again -/
def signals : Rows := (incidents ++ restlessOnes).map fun (looks, later) => signal looks later

/-- a number, when it was born, when the one that has it now was, and whether
it gets the signal -/
def sent : Rows :=
  [0, 1, 2, 77].flatMap fun pid => ["", "a", "b"].flatMap fun b => ["", "a"].map fun now =>
    [nat pid, b, now, flag (reaches_ (fun _ => now) pid b)]

end IncidentVectors
