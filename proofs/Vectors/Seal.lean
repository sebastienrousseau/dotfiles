/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Seal
import Vectors.Whole

/-! Which encrypted file is there after a run, and what it is called. -/

namespace SealVectors
open Dotfiles.Seal Dotfiles.Whole Vectors

/-- the command, a key and age are there, age-keygen works, the file before,
how age ends; the file after, and whether the command fails -/
def makes : Rows :=
  ["new", "key new"].flatMap fun command =>
    [(true, true), (true, false), (false, true)].flatMap fun (ready, recipient) =>
      [none, some 1].flatMap fun before => WholeVectors.runs.map fun (name, age) =>
        let r := make ready recipient before age
        [command, flag ready, flag recipient, WholeVectors.content before, name, WholeVectors.content r.1, flag r.2]

/-- a key, the file, the one with the older name; what is opened -/
def edits : Rows :=
  [true, false].flatMap fun key => [true, false].flatMap fun env => [true, false].map fun old =>
    [flag key, flag env, flag old, match edit key env old with
      | .noKey => "no key"
      | .noFile => "no file"
      | .env => "encrypted_secrets.env.age"
      | .old => "encrypted_secrets.age"]

/-- a key; its file -/
def names : Rows :=
  ["keys/id_ed25519", "keys/id_rsa", "keys/work.pem", "other/id_rsa", "keys/my key", "keys/-n"].map fun k =>
    [k, String.ofList (keyFile (k.splitOn "/"))]

end SealVectors
