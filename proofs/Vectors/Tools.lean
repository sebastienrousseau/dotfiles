/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Tools
import Vectors.Shared

/-! ## Words for mise, and names for something new -/

namespace ToolsVectors
open Dotfiles.Tools Vectors

def showRemoval : Removal → String
  | .usage => "usage"
  | .preview => "preview"
  | .keptForDot => "kept"
  | .keptUnknown => "unknown"
  | .removed => "removed"

/-- The words, the release dot starts, and what mise says is not used. -/
def removals : Rows :=
  let argss := [[], ["--yes"], ["-y"], ["--dry-run"], ["-n"], ["--yes", "--dry-run"], ["-n", "-y"], ["--yes", "--yes"],
    ["node"], ["node", "--yes"], ["--yes", "node@22"], ["--yes", "--"], ["--", "--yes"], ["--force"], ["--Yes"],
    ["--yes x"], ["x --yes y"], [""]]
  let old := [("no-answer", Unused.noAnswer), ("", .these []), ("node 22.1.0", .these [("node", "22.1.0")]),
    (self ++ " 0.2.1", .these [(self, "0.2.1")]), (self ++ " 0.2.10", .these [(self, "0.2.10")]),
    ("node 0.2.1;" ++ self ++ " 0.2.1", .these [("node", "0.2.1"), (self, "0.2.1")])]
  let row := fun (a : List String) (s : Option String) (o : String × Unused) =>
    [if a = [] then "-none-" else "|".intercalate a, s.getD "-", o.1, showRemoval (remove a s o.2)]
  (argss.flatMap fun a => old.map (row a (some "0.2.1"))) ++ argss.map fun a => row a none ("no-answer", .noAnswer)

def words : List String :=
  ["node", "node@22", "aqua:nushell/nushell@0.114.1", "npm:@openai/codex@latest", "--global", "-g", "-", "", " ", "a b",
   "a;b", "$(a)", "a$b", "`a`", "a*", "@a", "/a", ".a", "../a", "a..b", "a'b", "a\"b", "a\\b", "a=b", "a,b", "~a", "é"]

/-- The verb, the words and `--plain`: what mise gets. -/
def handed : Rows :=
  ["install", "upgrade", "use"].flatMap fun v =>
    (([] :: words.map fun w => [w]) ++ [["node", "go"], ["node", "a b"], ["a b", "node"], ["-g", "node@22", "--pin"]]).flatMap
      fun a => bools.map fun q =>
        [v, if a = [] then "-none-" else "|".intercalate a, flag q,
         match hand v a q with
         | .usage => "usage"
         | .refused => "refused"
         | .mise w => "mise|" ++ "|".intercalate w]

def showMade : Made → String
  | .usage => "usage"
  | .badName => "bad-name"
  | .noTemplate => "no-template"
  | .taken => "taken"
  | .made => "made"

/-- The template, the name, and what is there of that name. -/
def projects : Rows :=
  let kinds := [("nothing", false), ("file", true), ("folder", true), ("link-to-nothing", true)]
  let row := fun (l n : String) (k : String × Bool) =>
    let there := fun m => m = "." || m = ".." || (m = n && k.2)
    [l, n, k.1, showMade (newProject ["python", "go"] there l n)]
  (["app", "my-app", "a.b", "a_b", "A1", "", ".", "..", "a/b", "../a", "a b", "$a", "a;b", "-a", ".hidden"].flatMap fun n =>
    kinds.map (row "python" n)) ++
  ["", "go", "cobol", "../python", "py thon", "a.b"].map fun l => row l "app" ("nothing", false)

/-- The language, the name, and what the checkout has already. -/
def plugins : Rows :=
  let c : String → String → Checkout := fun w n => match w with
    | "none" => (⟨false, [], []⟩ : Checkout)
    | "command" => ⟨true, [n], []⟩
    | "shortcut" => ⟨true, [n], []⟩
    | "old-name" => ⟨true, [n], []⟩
    | "folder" => ⟨true, [], ["plugins/" ++ n]⟩
    | "schema" => ⟨true, [], ["schemas/cli/" ++ n ++ "-status.v1.schema.json"]⟩
    | "test" => ⟨true, [], ["tests/unit/" ++ n ++ "/test_dot_" ++ n ++ ".sh"]⟩
    | "other" => ⟨true, [n ++ "x"], ["plugins/" ++ n ++ "x", "tests/unit/" ++ n ++ "/other.sh"]⟩
    | _ => ⟨true, [], []⟩
  ((["", "none", "command", "shortcut", "old-name", "folder", "schema", "test", "other"].map fun w => ("bash", "demo", w)) ++
   (["a", "ab", "abcdefgh", "abcdefghi", "", "Ab", "a1", "a-b", "../ab", "a b", "é"].map fun n => ("go", n, "")) ++
   (["go", "rust", "", "sh", "Bash"].map fun l => (l, "demo", ""))).map
    fun (l, n, w) => [l, n, w, showMade (newPlugin (c w n) l n)]

end ToolsVectors
