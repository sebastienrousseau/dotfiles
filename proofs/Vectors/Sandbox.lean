/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Sandbox
import Vectors.Shared

/-! When an agent is confined, what it can then reach, and which variables
it gets. -/

namespace SandboxVectors

open Dotfiles.Sandbox Vectors

def asked : Asked → String
  | .nothing => "-"
  | .on => "--sandbox"
  | .off => "--no-sandbox"

def start : Start → String
  | .plain => "plain"
  | .boxed true => "boxed"
  | .boxed false => "boxed without network"
  | .refused => "refused"

/-- option, network, setting, whether it works, how the agent starts -/
def starts : Rows :=
  [Asked.nothing, .on, .off].flatMap fun a => bools.flatMap fun net =>
    ["", "on", "off", "0", "yes", "no"].flatMap fun s => bools.map fun works =>
      [asked a, flag net, s, flag works, start (prepare a net (settingOn s) works)]

def path (p : Path) : String := String.intercalate "/" p

def paths : List Path := [["a"], ["a", "b"], ["a", "b", "c"], ["d"]]

def subsets : List Path → List (List Path)
  | [] => [[]]
  | p :: ps => (subsets ps).flatMap fun s => [s, p :: s]

def small (n : Nat) : List (List Path) := (subsets paths).filter (·.length ≤ n)

def access_ : Access → String
  | .write => "write"
  | .read => "read"
  | .none => "none"

/-- writable, protected, hidden, and what is left of a, a/b, a/b/c and d -/
def mounts : Rows :=
  (small 2).flatMap fun w => (small 1).flatMap fun p => (small 1).map fun h =>
    let list (l : List Path) := String.intercalate " " (l.map path)
    [list w, list p, list h, String.intercalate " " (paths.map fun q => access_ (access (plan w p h) q))]

def names : List String :=
  ["HOME", "PATH", "GITHUB_TOKEN", "TOKEN", "NPM_TOKEN_FILE", "TOKENS", "SSH_KEY", "KEYMAP", "API_KEY",
   "OPENAI_API_KEY", "MYAPIKEY2", "CLIENT_SECRET", "SECRETS", "DB_PASSWORD", "PASSWD", "GPG_PASSPHRASE",
   "CREDENTIALS_PATH", "GH_PAT", "PATH_TO", "AWS_REGION", "MY_AWS_X", "DIRENV_DIFF", "__MISE_DIFF",
   "DIRENV_DIR", "https_proxy", "HTTPS_PROXY", "SECRET_PROXY", "token", "EDITOR"]

/-- variable, whether the agent gets it: one with no key of its own, and
one whose own key is OPENAI_API_KEY -/
def variables : Rows :=
  names.map fun n => [n, flag (stays [] n), flag (stays ["OPENAI_API_KEY"] n)]

/-- home, workspace, whether it is taken -/
def workspaces : Rows :=
  [["h"], ["h", "u"], ["h", "u", "w"], ["h", "u2"], ["w"], []].map fun ws =>
    [path ws, flag (workspaceOk ["h", "u"] ws)]

end SandboxVectors
