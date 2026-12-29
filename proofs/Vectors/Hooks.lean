/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Hooks
import Vectors.Shared

/-! ## Settings files of the agents, before and after -/

namespace HooksVectors
open Dotfiles.Hooks Vectors

def q (s : String) : String := "\"" ++ s ++ "\""

def showHook (h : Hook) : String :=
  "{" ++ q "type" ++ ":" ++ q "command" ++ "," ++ q "command" ++ ":" ++ q h.command ++
    (match h.name with | some n => "," ++ q "name" ++ ":" ++ q n | none => "") ++ "}"

def showEntry (e : Entry) : String :=
  "{" ++ (match e.matcher with | some m => q "matcher" ++ ":" ++ q m ++ "," | none => "") ++
    q "hooks" ++ ":[" ++ ",".intercalate (e.hooks.map showHook) ++ "]}"

def showEvents (evs : Events) : String :=
  "{" ++ ",".intercalate (evs.map fun (n, es) => q n ++ ":[" ++ ",".intercalate (es.map showEntry) ++ "]") ++ "}"

def run (a : String) : Hook := ⟨"'/d/dot' cli hook run --agent " ++ a, if a = "gemini" then some "dot-cli-hook" else none⟩
def check (a : String) : Hook := ⟨"'/d/dot' cli hook check --agent " ++ a, if a = "gemini" then some "dot-cli-hook-check" else none⟩
def old (a : String) : Hook := ⟨"'/gone/dot' cli hook run --agent " ++ a, none⟩
def mine : Hook := ⟨"my-hook", none⟩
/-- A command of the user's that only looks like dot's. -/
def alike (a : String) : Hook := ⟨"dot cli hook run --agent " ++ a ++ " | tee log", none⟩

/-- What an event may hold. -/
def held (a : String) : List (List Entry) :=
  [[], [⟨some "x", []⟩], [⟨none, [mine]⟩], [⟨none, [run a]⟩], [⟨some "Bash", [mine, run a]⟩], [⟨some "Bash", [old a, mine, check a]⟩],
   [⟨none, [old a, run a]⟩, ⟨some "y", [mine]⟩], [⟨none, [alike a]⟩], [⟨none, [run "other"]⟩], [⟨some "x", []⟩, ⟨none, [check a]⟩],
   [⟨none, [mine, mine]⟩]]

/-- The agent, what is done, the hooks before, and after. -/
def rows : Rows :=
  let one := fun (a : String) (evs : Events) =>
    [[a, "install", showEvents evs, showEvents (install a ⟨none, [run a]⟩ ⟨none, [check a]⟩ ["Stop", "Pre"] ["Pre"] evs)],
     [a, "remove", showEvents evs, showEvents (remove a evs)]]
  (one "claude" []) ++ (one "gemini" []) ++
  (held "claude").flatMap (fun h => one "claude" [("Stop", h)] ++ one "claude" [("Own", h), ("Pre", [⟨none, [mine]⟩])]) ++
  (held "gemini").flatMap (fun h => one "gemini" [("Pre", h), ("Stop", [⟨none, [old "gemini"]⟩])]) ++
  (held "claude").flatMap (fun h => (held "claude").flatMap fun g => one "claude" [("Stop", h), ("Other", g)])

def dotLine (d : String) : String := "notify = [\"" ++ d ++ "\", \"cli\", \"hook\", \"run\", \"--agent\", \"codex\"]"

def text : Line → String
  | .table t | .ours t | .theirs t | .other t => t

/-- What is done, the lines of `config.toml` before, and after. -/
def codexRows : Rows :=
  let pool : List Line := [.table "[profiles.p]", .ours (dotLine "/d/dot"), .ours (dotLine "/gone/dot"),
    .theirs "notify = [\"say\", \"done\"]", .theirs "\"notify\" = [\"say\"]", .theirs "  notify=[", .other "model = \"m\"", .other "# notify = [\"x\"]",
    .other "notify_all = 1"]
  let files := [[]] ++ pool.map (fun a => [a]) ++ (pool.flatMap fun a => pool.map fun b => [a, b]) ++
    (pool.flatMap fun b => [[.other "a = 1", b, .table "[t]", .ours (dotLine "/d/dot")], [.table "[t]", b, b], [b, b, .other "a = 1"]])
  files.flatMap fun f => [true, false].map fun i =>
    let showLines := fun (ls : List Line) => if ls.isEmpty then "-none-" else "|".intercalate (ls.map text)
    [if i then "install" else "remove", showLines f,
     match codex (.ours (dotLine "/d/dot")) i f with
     | none => "left"
     | some ls => showLines ls]

end HooksVectors
