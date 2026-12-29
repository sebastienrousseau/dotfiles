/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.DispatchFacts

/-!
# What help and completions list

`_dot_help_all` and `_dot_help_overview` (`lib/dot/help.sh`), and the words
`tools/docs/gen_completions.py` puts in each shell's completion script.
-/

namespace Dotfiles.Listing

open Dotfiles.Dispatch
open Dotfiles.Table (Row)

/-- The commands `dot help all` prints, in order, and how many planned ones
it says it left out. -/
def helpAll (t : Tables) : List String × Nat :=
  ((t.commands.filter (·.a ≠ "")).map (·.key), (t.commands.filter (·.a = "")).length)

/-- **Help lists each command that runs exactly once**, no planned one, and
says how many of those there are. -/
theorem help_lists_each_command_once :
    (helpAll real).1.Nodup ∧ (∀ key, key ∈ (helpAll real).1 ↔ ∃ r ∈ commands, r.key = key) ∧
      (helpAll real).1.length + (helpAll real).2 = real.commands.length := by
  refine ⟨nodup_of_distinct _ (by decide +kernel), fun key => ?_, by decide +kernel⟩
  simp only [helpAll, commands, List.mem_map]

/-- **The overview lists every domain once**, under one group. -/
theorem overview_lists_each_domain_once :
    Table.groups.flatten.Nodup ∧ ∀ d, d ∈ Table.groups.flatten ↔ d ∈ real.domains.map (·.key) :=
  have a : ∀ d ∈ Table.groups.flatten, d ∈ real.domains.map (·.key) := by decide +kernel
  have b : ∀ d ∈ real.domains.map (·.key), d ∈ Table.groups.flatten := by decide +kernel
  ⟨by decide +kernel, fun d => ⟨a d, b d⟩⟩

/-! ## Completions -/

/-- `key` without its last word, and that word. -/
def parentOf (key : String) : String × String :=
  let ws := words key
  (joined ws.dropLast, (ws.getLast?).getD "")

/-- An object is offered when its plugin takes any word after it, or when it
has a command that runs. -/
def offeredObjects (t : Tables) : List Row :=
  t.objects.filter fun o => o.b ≠ "" || t.commands.any fun r => r.a ≠ "" && starts r.key (o.key ++ " ")

/-- The spellings a completion script knows. -/
def offered (t : Tables) : List String :=
  (t.domains ++ offeredObjects t ++ t.commands.filter (·.a ≠ "")).map (·.key)

def shortcuts (t : Tables) : List String := (t.aliases.filter (·.a = "shortcut")).map (·.key)

def builtins : List String := ["help", "version"]

/-- `dot PATH <TAB>`: the words offered. -/
def children (t : Tables) (path : String) : List String :=
  (((offered t).map parentOf).filter (·.1 = path)).map (·.2) ++
    if path = "" then shortcuts t ++ builtins else []

/-- **Every word a completion offers leads somewhere**: typed, it runs its
handler or prints a listing, or it is an object whose default verb is not
built yet and more words are offered after it (`dot secret key`, `new`). -/
theorem completions_offer_only_what_answers :
    ∀ key ∈ offered real ++ shortcuts real ++ builtins,
      dispatch real noUser (words key) ≠ .refused 127 ∨ children real key ≠ [] := by
  decide +kernel

/-- **Every command that runs is offered** after the words before its last. -/
theorem completions_offer_every_command (r : Row) (h : r ∈ commands) :
    (parentOf r.key).2 ∈ children real (parentOf r.key).1 := by
  refine List.mem_append_left _ (List.mem_map.mpr ⟨parentOf r.key, List.mem_filter.mpr ⟨?_, by simp⟩, rfl⟩)
  exact List.mem_map_of_mem (List.mem_map_of_mem (List.mem_append_right _ h))

end Dotfiles.Listing
