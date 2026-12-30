/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Protect
import Vectors.Shared

/-! What an apply runs, and what it says it has set. -/

namespace ProtectVectors
open Dotfiles.Protect Vectors

def seen : Seen → String | .on => "on" | .off => "off" | .unknown => "unknown"
def says : Says → String | .nothing => "nothing" | .set => "set" | .notSet => "not set" | .unconfirmed => "unconfirmed"

/-- For each command of an apply whether its failure may be passed over: the
firewall's four on Linux, and a fifth when its rules are not loaded, stop at
the first that fails; the others go on. -/
def applies (s : Seen) : List (String × List Bool) :=
  [("firewall", [false, false, false, false] ++ if s = .off then [false] else []), ("lock", [true, true, true]), ("usb", [true, true]),
   ("telemetry", [true, true, true, true])]

/-- which command fails, counted from 1; 0 is none, 9 all of them -/
def fails (n : Nat) (mayFail : List Bool) : List (Bool × Bool) :=
  (mayFail.zip (List.range mayFail.length)).map fun (m, i) => (n ≠ 9 && i + 1 ≠ n, m)

/-- the setting, a dry run, `DOTFILES_<NAME>=1`, which command fails, what is
read afterwards; how many commands ran, what is said, and the status -/
def confirmed : Rows :=
  [Seen.on, .off, .unknown].flatMap fun s => (applies s).flatMap fun (name, commands) =>
    [(true, true), (true, false), (false, false), (false, true)].flatMap fun (dry, agreed) =>
      (if dry || !agreed then [0] else [0, 1, 2, 9]).map fun n =>
        let r := apply dry agreed (fails n commands) s
        [name, flag dry, flag agreed, toString n, seen s, toString r.commands.length, says r.says, if r.ok then "0" else "1"]

/-- which settings cannot be set; how many are tried and how many fail, and
whether it is said to be complete -/
def tuned : Rows :=
  let keys := ["vm.swappiness", "vm.dirty_ratio", "net.ipv4.tcp_syncookies", "fs.file-max"]
  ([[], ["vm.swappiness"], ["fs.file-max"], ["net.ipv4.tcp_syncookies"], ["vm.dirty_ratio", "fs.file-max"], keys]).map fun bad =>
    let t := tune (keys.map fun k => (k, !bad.contains k))
    [" ".intercalate bad, " ".intercalate t.tried, " ".intercalate t.failed, flag t.complete]

/-- whether the resolver starts with the setting; whether the setting stays -/
def resolvers : Rows := bools.map fun s => [flag s, flag (resolver true s)]

def state : Char → State
  | 'a' => .absent
  | 'g' => .good
  | _ => .bad

/-- the setting, its parts (absent, good, bad, or enabled and not
running, which is bad too), whether the commands work;
which are switched, whether it says what to do by hand, and the status -/
def partRow (setting : String) (parts : List (String × Bool × Bool)) (states : String) (works : Bool) : List String :=
  let l := (parts.zip states.toList).map fun ((name, dot, again), c) => Part.mk name (state c) dot again
  let done := l.map (Part.after works)
  [setting, states, flag works, " ".intercalate ((l.filter Part.asked).map (·.name)), flag (byHand works l),
    if passes done then "0" else "1"]

def parts : Rows :=
  let reporters := [("whoopsie", true, true), ("apport", true, true), ("popularity-contest", true, true),
    ("participate", true, false)]
  ((["aaa", "ggg", "bbb", "baa", "aba", "aab", "agb", "eaa", "aae"].flatMap fun units => ["a", "g", "b"].flatMap fun p =>
    bools.map fun works => partRow "telemetry" reporters (units ++ p) works))
  ++ (["g", "b", "e"].flatMap fun u => bools.map fun works => partRow "firewall" [("ufw", true, false)] u works)
  ++ ["g", "b"].map fun u => partRow "dns" [("resolv.conf", false, false)] u true

end ProtectVectors
