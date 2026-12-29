/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# The manifest of the installed tools

`_env_emit_manifest` and `_env_emit_render` of
`plugins/tool/libexec/env-emit.sh`: what `dot tool export` writes of what
mise says is installed.
-/

namespace Dotfiles.Export

/-- `mise ls --json`: each tool with its installed versions. -/
abbrev Installed := List (String × List String)

/-- The manifest's `tools`. -/
def tools (i : Installed) : List (String × String) := i.flatMap fun t => t.2.map (t.1, ·)

/-- **Every installed version is in the manifest, and nothing else.** -/
theorem manifest_is_what_is_installed (i : Installed) (name version : String) :
    (name, version) ∈ tools i ↔ ∃ vs, (name, vs) ∈ i ∧ version ∈ vs := by
  simp only [tools, List.mem_flatMap, List.mem_map, Prod.mk.injEq]
  constructor
  · rintro ⟨⟨n, vs⟩, h, v, hv, rfl, rfl⟩; exact ⟨vs, h, hv⟩
  · rintro ⟨vs, h, hv⟩; exact ⟨(name, vs), h, version, hv, rfl, rfl⟩

/-- **Each has one record**: as many as there are installed versions. -/
theorem one_record_each (i : Installed) : (tools i).length = (i.map (·.2.length)).sum := by
  induction i with
  | nil => rfl
  | cons t ts ih => simp only [tools, List.flatMap_cons, List.length_append, List.length_map,
      List.map_cons, List.sum_cons] at *; rw [ih]

/-- `--format ndjson`: a line about the machine, then one for each tool. -/
def lines (i : Installed) : Nat := 1 + (tools i).length

end Dotfiles.Export
