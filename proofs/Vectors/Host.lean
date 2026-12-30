/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Host
import Vectors.Shared

/-! What a run leaves in the settings of this computer. A file is written
with `;` where a line ends. -/

namespace HostVectors
open Dotfiles.Host Dotfiles.Host.Line Vectors

def text : Line → String
  | table n c => "[" ++ n ++ "]" ++ if c then " # mine" else ""
  | setting n v => n ++ " = \"" ++ v ++ "\""
  | other s => s

def file (f : List Line) : String := ";".intercalate (f.map text)

def files : List (List Line) :=
  [ [],
    [other "# mine", setting "color" "on"],
    [table "data" false, setting "email" "a", other "", table "edit" false, setting "profile" "vi"],
    [table "edit" false, setting "profile" "vi", table "data" true, setting "profile" "mine", setting "email" "a"],
    [table "data" false, setting "profile" "laptop", setting "profile" "server"],
    [setting "encryption" "gpg", other "", table "age" false, setting "identity" "old", other "# old",
      table "data" false, setting "email" "a"],
    [table "data" false, setting "email" "a", setting "encryption" "age", table "age" true,
      setting "recipient" "old"] ]

def names : List String := ["server", "mine", "laptop desktop", "nonsense", ""]

/-- the name, the settings; the settings after it, or that it is refused -/
def profiles : Rows :=
  names.flatMap fun n => files.map fun f =>
    [n, file f, ((setProfile ["laptop", "desktop", "server", "minimal"] n f).map file).getD "refused"]

/-- the key that is there, the one that age-keygen makes, whether it says for
whom that is, the settings; the key, the settings and whether it fails -/
def inits : Rows :=
  [some "old", none].flatMap fun before => [some "new", none].flatMap fun made =>
    [some "age1standin", none].flatMap fun recipient => files.map fun f =>
      let r := init "KEY" before made recipient f
      [before.getD "none", made.getD "none", flag recipient.isSome, file f, r.1.getD "none", file r.2.1, flag r.2.2]

end HostVectors
