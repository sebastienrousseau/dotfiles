/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Secret
import Vectors.Shared

/-! `dot secret set` with each step failing in turn, odd names and values. -/

namespace SecretVectors

open Dotfiles.Secret Vectors

def stores : List (String × Store) := [("plain-enc", .age), ("pass", .pass), ("macos-keychain", .keychain), ("vault", .unknown), ("none", .unknown)]

def worlds : List (String × World) :=
  [("", {}), ("identity", { identity := false }), ("program", { program := false }),
   ("keygen", { keygen := false }), ("recipient", { recipient := false }), ("wrote", { wrote := false }),
   ("list", { canList := false }), ("long", { fits := false }), ("refuses", { keychain := .refuses }),
   ("silent", { keychain := .silent }), ("halfway", { keychain := .halfway })]

/-- What fails only elsewhere is no row of a store. -/
def concerns (s w : String) : Bool :=
  if s = "macos-keychain" then w ∈ ["", "list", "long", "refuses", "silent", "halfway"]
  else w ∉ ["long", "refuses", "silent", "halfway"]

def names : List String :=
  ["DEMO", "a.b-c", "_x", "9", "D", "", " ", "a b", "-x", "--help", ".x", "..", "../DEMO", "a/b", "/a", "é", "a*", "$(x)", "DEMO ", "OTH", "OTHER.", "HER"]

def values : List String := ["new", " new ", "two\nlines", "end\n", "-n", "$(x) `y` \"z\" 'q' \\n", "é", "a=b"]

/-- A line break as `\n`, a backslash as `\\`: a row is one line. -/
def shown (v : String) : String := (v.replace "\\" "\\\\").replace "\n" "\\n"

/-- Before: the name holds `old` and is listed, or neither; OTHER is there. -/
def one (s : String × Store) (w : String × World) (name value : String) (had : Bool) : List String :=
  let b : Box :=
    { held := fun n => if n = "OTHER".toList then some "kept".toList
        else if had && n = name.toList then some "old".toList else none
      listed := "OTHER".toList :: if had then [name.toList] else [] }
  let r := set s.2 w.2 b name.toList value.toList
  let held := fun n => match r.2.held n with | some v => "=" ++ shown (String.ofList v) | none => "none"
  [s.1, w.1, name, shown value, flag had, toString r.1, held name.toList, toString (r.2.listed.count name.toList),
   held "OTHER".toList]

/-- store, what fails, name, value, was it there; status, value, times listed, the other value -/
def rows : Rows :=
  (stores.flatMap fun s => (worlds.filter (concerns s.1 ·.1)).flatMap fun w =>
    bools.map fun had => one s w "DEMO" "new" had)
  ++ ([("plain-enc", Store.age), ("pass", Store.pass), ("macos-keychain", Store.keychain)].flatMap fun s =>
    (names.map fun n => one s ("", {}) n "new" false)
    ++ values.flatMap fun v => bools.map fun had => one s ("", {}) "DEMO" v had)

/-- date before, date after, clean; verdict -/
def verdicts : Rows :=
  let dates : List (Option Nat) := [none, some 1, some 2]
  let said := fun d : Option Nat => match d with | some n => toString n | none => "none"
  dates.flatMap fun before => dates.flatMap fun after => bools.map fun clean =>
    [said before, said after, flag clean, toString (verdict before after clean)]

end SecretVectors
