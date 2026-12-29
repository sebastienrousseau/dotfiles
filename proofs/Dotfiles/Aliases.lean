/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Which aliases a shell gets

`90-ux-aliases.sh.tmpl` holds the core aliases, read when the shell starts,
and `91-ux-aliases-lazy.sh.tmpl` the others, read after it. Each category is
a folder of `.chezmoitemplates/aliases`.
-/

namespace Dotfiles.Aliases

inductive Category
  | archives | cd | clear | configuration | default | diagnostics | diskUsage | editor | git
  | interactive | installer | mkdir | modern | rsync | sudo | system | compliance
  | python | npm | pnpm | yarn | rust | dig | security | subversion | vagrant
  | docker | kubernetes | terraform | gcloud | ai | benchmarks
  | chmod | find | fonts | go | heroku | legal | lua | make | permission | tmux | uuid | wget
  | macOS
  deriving DecidableEq, Repr

open Category

def all : List Category :=
  [archives, cd, clear, configuration, default, diagnostics, diskUsage, editor, git,
   interactive, installer, mkdir, modern, rsync, sudo, system, compliance,
   python, npm, pnpm, yarn, rust, dig, security, subversion, vagrant,
   docker, kubernetes, terraform, gcloud, ai, benchmarks,
   chmod, find, fonts, go, heroku, legal, lua, make, permission, tmux, uuid, wget, macOS]

theorem all_has_each (c : Category) : c ∈ all := by cases c <;> decide

def core : List Category :=
  [archives, cd, clear, configuration, default, diagnostics, diskUsage, editor, git,
   interactive, installer, mkdir, modern, rsync, sudo, system, compliance]

inductive Ecosystem
  | python | node | rust | network | legacy
  deriving DecidableEq, Repr

def ecosystem : Category → Option Ecosystem
  | .python => some .python
  | npm | pnpm | yarn => some .node
  | .rust => some .rust
  | dig | security => some .network
  | subversion | vagrant => some .legacy
  | _ => none

/-- What a host chooses. `ecosystems` is none for `all`. -/
structure Choice where
  minimal : Bool
  ecosystems : Option (List Ecosystem)
  system : Bool
  svn : Bool
  deriving Repr

/-- With nothing set. -/
def standard : Choice := ⟨false, none, true, true⟩

def bucket (h : Choice) : Category → Bool
  | .system => h.system
  | .subversion => h.svn
  | _ => true

/-- The core template. The archives come last in it, whatever is chosen. -/
def eager (h : Choice) (c : Category) : Bool :=
  c = archives ||
  (core.contains c && !(h.minimal && [interactive, sudo].contains c) && bucket h c)

/-- The other one. -/
def lazy (h : Choice) (c : Category) : Bool :=
  !core.contains c && c ≠ macOS &&
  !(h.minimal && [security, docker, kubernetes, terraform, gcloud, ai, benchmarks].contains c) &&
  (match h.ecosystems, ecosystem c with
    | some chosen, some e => chosen.contains e
    | _, _ => true) && bucket h c

/-- **No category is read twice.** -/
theorem read_at_most_once (h : Choice) (c : Category) : (eager h c && lazy h c) = false := by
  cases c <;> simp [eager, lazy, core]

/-- **With nothing set, every category is read** but macOS's, which has a
file of its own. -/
theorem standard_reads_everything (c : Category) (h : c ≠ macOS) :
    (eager standard c || lazy standard c) = true := by
  cases c <;> first | exact absurd rfl h | decide

/-- **An ecosystem that is not chosen is not read.** -/
theorem unchosen_ecosystem_is_not_read (h : Choice) (chosen : List Ecosystem) (c : Category)
    (e : Ecosystem) (hc : h.ecosystems = some chosen) (he : ecosystem c = some e)
    (n : e ∉ chosen) : (eager h c || lazy h c) = false := by
  cases c <;> simp [ecosystem] at he <;> subst he <;> simp [eager, lazy, core, hc, ecosystem, n]

/-- **A bucket that is off is not read.** -/
theorem bucket_that_is_off_is_not_read (h : Choice) :
    (h.system = false → (eager h .system || lazy h .system) = false) ∧
    (h.svn = false → (eager h .subversion || lazy h .subversion) = false) := by
  constructor <;> intro off <;> simp [eager, lazy, core, bucket, off]

/-- **`minimal` only takes away.** -/
theorem minimal_is_less (h : Choice) (c : Category) :
    ((eager { h with minimal := true } c → eager { h with minimal := false } c)) ∧
    ((lazy { h with minimal := true } c → lazy { h with minimal := false } c)) := by
  constructor <;> simp only [eager, lazy, bucket, Bool.or_eq_true, Bool.and_eq_true] <;> grind

end Dotfiles.Aliases
