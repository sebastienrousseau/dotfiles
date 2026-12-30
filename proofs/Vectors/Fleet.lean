/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Fleet
import Vectors.Shared

/-! Lists of machines, single targets and policy files, plain and odd. -/

namespace FleetVectors

open Dotfiles.Fleet Vectors

def host (n t : String) (works : Bool := true) : Host := ⟨n.toList, t.toList, works⟩

def names : List String :=
  ["lap", "a.b", "a_b-c", "-x", "9", ".x", "..", "a b", "a/b", "../x", "a;b", "$(x)", "a'b", "é"]
def targets : List String :=
  ["me@lap", "lap", "me@10.0.0.1:22", "-oProxyCommand=x", "--", "me@lap x", "me@lap;x", "$(x)@lap", "me'@lap", "", "é@lap", "me@-lap"]

def lists : List (List Host) :=
  (names.map fun n => [host n "me@one"]) ++ (targets.map fun t => [host "lap" t])
  ++ (bools.flatMap fun a => bools.flatMap fun b => bools.map fun c =>
      [host "a" "me@one" a, host "b" "me@two" b, host "c" "me@three" c])
  ++ [[host "a" "me@one", host "a" "me@two"], [host "a" "me@one" false, host "a" "me@two"],
      [host "Lap" "me@one" false, host "lap" "me@two"], [host "a" "me@one", host "b" "me@one"],
      [host "a" "me@one", host ".b" "me@two"], [host "a" "-x", host "b" "me@two"],
      [host "a" "me@one", host "b" "me@two", host "c" "me@x y"]]

def said (h : Host) : String :=
  String.ofList h.name ++ "=" ++ String.ofList h.target ++ (if h.works then "" else "=fails")

/-- name=target of each machine; the machines contacted, in order; success -/
def apply : Rows :=
  lists.map fun l => ["|".intercalate (l.map said), "|".intercalate ((contacted l).map String.ofList), flag (applied l)]

def pushes : List String :=
  ["me@lap", "me@10.0.0.1", "_a@b", "a.b-c@d.e-f", "lap@", "@lap", "me@-lap", "-me@lap", ".me@lap", "me@.lap",
   "me@@lap", "a@b@c", "me@lap:22", "me@lap;x", "me@lap x", "$(x)@lap", "é@lap"]

/-- target, whether another word follows, whether anything is sent -/
def push : Rows :=
  pushes.flatMap fun t => [[t, "no", flag (pushed t.toList 0)], [t, "yes", flag (pushed t.toList 1)]]

def policies : List Policy := [.gone, .broken, .says "advisory".toList, .says "strict".toList]

def shown : Policy → String
  | .gone => "gone"
  | .broken => "broken"
  | .says m => "says:" ++ String.ofList m

/-- room on the disk, the file, the mode; success, the file afterwards -/
def policy : Rows :=
  bools.flatMap fun room => policies.flatMap fun p =>
    ["advisory", "strict", "Strict", "off", "", "strict ", "-x", "\"strict\""].map fun m =>
      let r := setMode room p m.toList
      [flag room, shown p, m, flag r.1, shown r.2]

end FleetVectors
