/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Log
import Vectors.Shared

/-! Texts as the log writes them, keys with a secret's name, levels, and
logs before and after they are pruned. -/

namespace LogVectors

open Dotfiles.Log Vectors

def hexDigit (n : Nat) : Char := "0123456789abcdef".toList.getD n '0'

def hex (s : List Char) : String :=
  String.ofList ((String.ofList s).toUTF8.toList.flatMap fun b =>
    [hexDigit (b.toNat / 16), hexDigit (b.toNat % 16)])

def texts : List (List Char) :=
  ((List.range 128).filter (0 < ·)).map (fun n => [Char.ofNat n]) ++
  ["plain", "a\"b", "a\\b", "\\", "\\\"", "\\n", "a\nb\nc", "\t\r\n", "\",\"level\":\"error", "é ü 漢 🎉",
   "}\n{", "a\x01b\x1b[31mc", "\\u0041", "'", "''"].map String.toList

/-- text and JSON string, in hexadecimal -/
def strings : Rows := texts.map fun t => [hex t, hex (jsonString t)]

def keys : List String :=
  ["token", "TOKEN", "github_token", "Secret", "my_secrets", "password", "passwd", "PASS", "pass", "api_key",
   "apikey", "API_KEY", "api-key", "key", "credential", "credentials", "auth", "author", "oauth", "name",
   "path", "to_ken", "status", "count", "a", "Authorization"]

/-- key, what is written under it when `v` is given -/
def fields : Rows := keys.map fun k => [k, String.ofList (field k.toList ['v'])]

def level : Level → String
  | .debug => "debug"
  | .info => "info"
  | .warn => "warn"
  | .error => "error"

def levels : List Level := [.debug, .info, .warn, .error]

/-- DOT_LOG_LEVEL, DOT_VERBOSE, the event's level, whether it is written -/
def written_ : Rows :=
  (none :: levels.map some).flatMap fun limit => bools.flatMap fun v => levels.map fun l =>
    [(limit.map level).getD "-", flag v, level l, flag (wanted limit v l)]

def record (r : Record) : String := s!"{(r.1.map toString).getD "-"}:{r.2}"

/-- Numbered, so that every record is another. -/
def logs (n : Nat) : List (List Record) :=
  (upTo [none, some 1, some 5, some 9] n).eraseDups.map fun ds => ds.zip (List.range n)

def show_ (l : List Record) : String := String.intercalate " " (l.map record)

/-- the log, what a writer adds to the file being pruned, and to the new
one, and what is left with a cutoff of day 5 -/
def pruned : Rows :=
  (logs 3).flatMap fun l => [([], []), ([(some 1, 7)], []), ([], [(some 9, 8)]), ([(none, 7)], [(some 1, 8)])].map
    fun (late, new) => [show_ l, show_ late, show_ new, show_ (prune 5 l late new)]

/-- the same for a log in plain text -/
def dated : Rows := (logs 4).map fun l => [show_ l, show_ (keepDated 5 true l)]

end LogVectors
