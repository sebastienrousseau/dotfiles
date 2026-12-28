/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Table

/-!
# The feature flags

A flag has a default, in `defaults/.chezmoidata.toml`, and a host may set it
in its own configuration. What a flag turns on is the templates' to say.
-/

namespace Dotfiles.Flags

/-- A flag's value on a host that says `host` about it. -/
def value (host : String → Option Bool) (name : String) : Option Bool :=
  (host name).or (Table.flags.lookup name)

/-- **Every flag has one value, and the host's word is the last**: over the
real list. -/
theorem host_decides (host : String → Option Bool) :
    ∀ f ∈ Table.flags, value host f.1 = some ((host f.1).getD f.2) := by
  have known : ∀ f ∈ Table.flags, Table.flags.lookup f.1 = some f.2 := by decide +kernel
  intro f hf
  simp only [value, known f hf]
  cases host f.1 <;> rfl

end Dotfiles.Flags
