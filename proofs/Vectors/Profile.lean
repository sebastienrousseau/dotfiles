/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Profile
import Vectors.Shared

/-! The macOS profile, rule by rule, and what it answers. -/

namespace ProfileVectors
open Dotfiles.Profile Dotfiles.Sandbox Vectors

def path (p : Path) : String := "/" ++ "/".intercalate p

def filter : Filter → String
  | .literal p => "literal " ++ path p
  | .subpath p => "subpath " ++ path p
  | .sockets => "remote unix-socket subpath /"
  | .named k n => k ++ " " ++ n
  | .prefixed n => "sysctl-name-prefix " ++ n
  | .terminals => "regex ^/dev/ttys[0-9]+$"
  | .descriptors => "regex ^/dev/fd/[0-9]+$"
  | .other s => s

/-- One rule in a line; its filters in order, each once. -/
def line (r : Rule) : String :=
  let filters := ((r.filters.map filter).eraseDups.toArray.qsort (· < ·)).toList
  (if r.allow then "allow " else "deny ") ++ " ".intercalate r.ops ++ ": " ++ ", ".intercalate filters

structure Plan where
  net : Bool
  signIn : Bool
  write : List Path
  protect : List Path
  hide : List Path

def tmp : Path := ["t", "tmp"]

def plans : List Plan :=
  [⟨true, true, [["w"]], [], [["h", ".ssh"]]⟩,
   ⟨false, false, [["w"], ["w", ".git"]], [["w", ".git", "hooks"], ["w", ".git", "config"]], [["h", ".ssh"], ["w", "x", "key"]]⟩,
   ⟨true, false, [["h", "s", "a"], ["w"]], [["h", "s", "a", "set\"t\\ings"]], [["h", "s", "a", "in"], ["h", "s"]]⟩,
   ⟨false, true, [["w w"]], [["w w"]], [["w w", "k"]]⟩]

def list (l : List Path) : String := ":".intercalate (l.map path)
def setup (p : Plan) : List String := [flag p.net, flag p.signIn, list p.write, list p.protect, list p.hide]
def rulesOf (p : Plan) : List Rule := profile p.net p.signIn tmp p.write p.protect p.hide

/-- network, keychain, writable, protected, hidden, and one rule -/
def rules : Rows := plans.flatMap fun p => (rulesOf p).map fun r => setup p ++ [line r]

def ops : List String := ["file-read-data", "file-write-create", "file-write-unlink"]
def places : List Path :=
  [["w"], ["w", "a"], ["w", ".git"], ["w", ".git", "hooks"], ["w", ".git", "hooks", "pre-push"], ["w", ".git", "configs"],
   ["w", ".git", "index"], ["w", "x"], ["w", "x", "key"], ["w", "x", "key", "a"], ["w", "xx"], ["ww"], ["w w"], ["w w", "a"],
   ["w w", "k"], ["h"], ["h", ".ssh"], ["h", ".ssh", "id"], ["h", ".sshd"], ["h", "s"], ["h", "s", "a"],
   ["h", "s", "a", "set\"t\\ings"], ["h", "s", "a", "b"], ["t", "tmp"], ["t", "tmp", "a"], ["t"], ["etc", "hosts"],
   ["dev", "null"], ["dev", "ttys001"], ["dev", "ttysx"], ["dev", "fd", "2"], ["dev", "disk0"]]

def others : List (String × Subject × String) :=
  (["job-creation", "lsopen", "appleevent-send", "signal", "process-exec", "process-fork", "mach-register", "ipc-posix-shm",
    "nvram-set"].map fun op => (op, .nothing, "-")) ++
  (["com.apple.logd", "com.apple.trustd", "com.apple.SecurityServer", "com.apple.coreservices.launchservicesd",
    "com.apple.logd.events", "com.apple.pasteboard.1", "com.apple.TrustEvaluationAgent"].map fun n =>
      ("mach-lookup", .name n, n)) ++
  (["hw.ncpu", "kern.argmax", "kern.procargs2", "kern.proc.all", "kern.proc.pid.1"].map fun n =>
    ("sysctl-read", .name n, n)) ++
  [("network-outbound", .address, "ip:1.2.3.4:443"), ("network-bind", .address, "ip:0.0.0.0:80")] ++
  ([["private", "var", "run", "mDNSResponder"], ["private", "tmp", "tmux", "default"], ["h", ".ssh", "agent"],
    ["w", "x.sock"]].map fun p => ("network-outbound", .socket p, "unix:" ++ path p))

def questions : List (String × Subject × String) :=
  (ops.flatMap fun op => places.map fun p => (op, .path p, path p)) ++ others

/-- The same setup, an operation, its subject, and whether it is allowed. -/
def answers : Rows :=
  plans.flatMap fun p => questions.map fun (op, s, text) =>
    setup p ++ [op, text, flag (allowed (rulesOf p) op s)]

end ProfileVectors
