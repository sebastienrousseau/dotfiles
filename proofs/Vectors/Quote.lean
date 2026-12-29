/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles
import Vectors.Shared

/-! ## Values that a careless writer breaks, in each shell's quoting -/

namespace QuoteVectors
open Dotfiles.Quote Vectors

def hexDigit (n : Nat) : Char := "0123456789abcdef".toList.getD n '0'
def hex (s : String) : String :=
  String.ofList (s.toUTF8.toList.flatMap fun b => [hexDigit (b.toNat / 16), hexDigit (b.toNat % 16)])

def ascii : List Char := (List.range 127).map fun n => Char.ofNat (n + 1)

/-- Every ASCII character alone, first, last and twice, and some whole
values. No value ends with a line break: what reads a secret drops those. -/
def values : List String :=
  ((ascii.flatMap fun c => [String.ofList [c], String.ofList [c, 'a'], String.ofList ['a', c, c, 'b'],
      String.ofList ['a', c]]) ++
    ["$(touch pwned)", "`id`", "'; touch pwned; '", "\"; touch pwned; \"", "\\'", "\\\"", "\\\\'", "a\\", "'\\''",
     "$HOME", "=ls", "=nothing", "a:~/x", "${HOME}", "!!", "é", "日本 語", "~/x", "a~", "-n", "%s%n", "a\nb'c\\d\"e", "\x1b[31mred", "#", "a #b",
     "p@ss w0rd!", "($env.HOME)", "{a: 1}", "''", "é\n'x"]).eraseDups.filter fun s => !s.endsWith "\n"

/-- In hexadecimal: the value, and how sh, fish and Nushell get it. -/
def rows : Rows := values.map fun v =>
  [hex v, hex (String.ofList (posix v.toList)), hex (String.ofList (fish v.toList)), hex (String.ofList (nu v.toList))]

end QuoteVectors
