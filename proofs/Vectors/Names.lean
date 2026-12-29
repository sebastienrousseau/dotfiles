/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Names
import Vectors.Shared

/-! Names, plain and not, and whether each pattern takes them. -/

namespace NamesVectors

open Dotfiles.Names Vectors

def none_ : Letters := ⟨fun _ => false, by simp⟩

def kind : Kind → String
  | .domain => "domain"
  | .host => "host"
  | .target => "target"
  | .secret => "secret"
  | .variable => "variable"
  | .theme => "theme"
  | .module => "module"
  | .operation => "operation"
  | .sdk => "sdk"

def names : List String :=
  ["a", "abc", "A", "Abc", "a1", "1a", "0", "a-b", "a_b", "a.b", "-a", "-", "_a", "_", ".", "..",
   ".a", "a.", "a..b", "../a", "a/b", "/", "/a", "a/", "a b", " a", "a ", "a;b", "$a", "a$(b)", "`a`",
   "a'b", "a\"b", "a\\b", "a*", "a?", "~", "~/a", "a|b", "a&b", "a>b", "a@b", "me@host.local:22",
   "me@[::1]", "-oProxyCommand=x", "a+b", "é", "aé", "A_KEY", "a=b", "a,b", "a%b",
   String.ofList (List.replicate 32 'a'), String.ofList (List.replicate 33 'a'),
   String.ofList (List.replicate 128 'a'), String.ofList (List.replicate 129 'a')]

def rows : Rows :=
  all.flatMap fun k => names.map fun n => [kind k, n, flag (accepts none_ k n.toList)]

/-- What follows `libexec/`. -/
def hooks : Rows :=
  (names ++ names.map (· ++ ".sh") ++ ["a/../b.sh", "../b.sh", "a/b/c-d.sh", "a.b.sh", ".sh", "a//b.sh", "a.shx"]).map
    fun n => [n, flag (hookScript none_ n.toList)]

end NamesVectors
