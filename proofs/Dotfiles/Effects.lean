/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Table

/-!
# What each feature flag turns on

`Flags.lean` says what a flag's value is. Here is what the value does: which
files a home gets, what is installed, and which AI tool is given the theme.
The list is complete for files: the replay renders the whole home and shows
each file that no line here accounts for.
-/

namespace Dotfiles.Effects

inductive System where
  | linux
  | darwin
  deriving Repr, DecidableEq

/-- Something a flag may bring. Each way is a list of flags that must all be
on; one way is enough. -/
structure Effect where
  what : String
  ways : List (List String)
  /-- there only on this system -/
  only : Option System := none
  deriving Repr, DecidableEq

def effects : List Effect :=
  [⟨".config/zellij", [["zellij"]], none⟩,
   ⟨".local/share/dot-ai", [["dot_ai"]], none⟩,
   ⟨".config/mise/conf.d/10-static-sites.toml", [["static_sites"]], none⟩,
   ⟨".config/mise/conf.d/20-runtimes.toml", [["extra_runtimes"]], none⟩,
   ⟨".config/mise/conf.d/21-go-tools.toml", [["go_dev_tools"]], none⟩,
   ⟨".config/mise/conf.d/22-standards.toml", [["maintainer"]], none⟩,
   ⟨".claude/CLAUDE.md", [["maintainer"]], none⟩,
   ⟨".codex/AGENTS.md", [["maintainer"]], none⟩,
   ⟨".perplexity", [["maintainer"]], none⟩,
   ⟨"Code", [["maintainer"]], none⟩,
   ⟨".config/zsh/rc.d/45-standards.zsh", [["maintainer"]], none⟩,
   ⟨".local/bin/corralctl-sync.sh", [["maintainer"]], none⟩,
   ⟨".config/environment.d", [["linux_desktop"]], some .linux⟩,
   ⟨".config/mako", [["linux_desktop"]], some .linux⟩,
   ⟨".config/systemd", [["linux_desktop"]], some .linux⟩,
   ⟨".config/dms", [["linux_desktop", "dms"]], some .linux⟩,
   ⟨".config/matugen", [["linux_desktop", "dms"]], some .linux⟩,
   ⟨".config/niri", [["niri"]], some .linux⟩,
   ⟨".local/bin/niri-dynamic-rules", [["niri"]], some .linux⟩,
   ⟨".local/bin/start-niri", [["niri"]], some .linux⟩,
   ⟨".local/share/wayland-sessions", [["niri"]], some .linux⟩,
   ⟨"keys for dms in niri", [["niri", "dms"]], some .linux⟩,
   ⟨"grey smoothing of text", [["linux_desktop"], ["niri"]], some .linux⟩,
   ⟨"desktop settings of kitty", [["linux_desktop"], ["niri"]], none⟩,
   ⟨"desktop settings of ghostty", [["linux_desktop"], ["niri"]], none⟩,
   ⟨".config/fuzzel", [["fuzzel"]], some .linux⟩,
   ⟨".config/foot", [["foot"]], some .linux⟩,
   ⟨".config/kanshi", [["kanshi"]], some .linux⟩,
   ⟨".config/systemd/user/corralctl.service", [["corral_gitea_mirror"]], some .linux⟩,
   ⟨".config/systemd/user/corralctl.timer", [["corral_gitea_mirror"]], some .linux⟩,
   ⟨".local/bin/corralctl-daily-run.sh", [["corral_gitea_mirror"]], some .linux⟩,
   ⟨".local/bin/corralctl-gitea-mirror.sh", [["corral_gitea_mirror"]], some .linux⟩,
   ⟨"the table of aliases", [["alias_wrapper"]], none⟩,
   ⟨"cargo-audit", [["rust_dev_tools"]], none⟩,
   ⟨"terraform", [["infra_tools"]], some .linux⟩,
   ⟨"ansible-lint", [["infra_tools"]], none⟩,
   ⟨"Brewfile.cask", [["gui_apps"]], some .darwin⟩,
   ⟨"theme of codex", [["ai_theme_sync", "ai_theme_providers.codex"]], none⟩,
   ⟨"theme of claude", [["ai_theme_sync", "ai_theme_providers.claude"]], none⟩,
   ⟨"theme of gemini", [["ai_theme_sync", "ai_theme_providers.gemini"]], none⟩,
   ⟨"theme of agy", [["ai_theme_sync", "ai_theme_providers.agy"]], none⟩,
   ⟨"theme of qwen", [["ai_theme_sync", "ai_theme_providers.qwen"]], none⟩,
   ⟨"theme of opencode", [["ai_theme_sync", "ai_theme_providers.opencode"]], none⟩]

/-- Whether a host with these flags on gets it. -/
def gets (system : System) (on : String → Bool) (e : Effect) : Bool :=
  e.ways.any (·.all on) && e.only.all (· == system)

/-- **Nothing comes from a flag that is off**: when every way needs it, the
thing is not there. -/
theorem off_brings_nothing (system : System) (on : String → Bool) (e : Effect) (flag : String)
    (needed : ∀ way ∈ e.ways, flag ∈ way) (off : on flag = false) : gets system on e = false := by
  have : e.ways.any (·.all on) = false := by
    rw [List.any_eq_false]
    intro way hw all
    have := List.all_eq_true.mp all flag (needed way hw)
    simp [off] at this
  simp [gets, this]

/-- **A flag takes nothing away**: a host that turns more on keeps all it had. -/
theorem on_takes_nothing_away (system : System) (on more : String → Bool) (e : Effect)
    (grows : ∀ f, on f = true → more f = true) (had : gets system on e = true) :
    gets system more e = true := by
  simp only [gets, Bool.and_eq_true, List.any_eq_true, List.all_eq_true] at had ⊢
  obtain ⟨⟨way, hw, all⟩, system_ok⟩ := had
  exact ⟨⟨way, hw, fun f hf => grows f (all f hf)⟩, system_ok⟩

/-- **A flag changes nothing but its own**: what no way needs it for stays. -/
theorem only_its_own (system : System) (on other : String → Bool) (e : Effect)
    (same : ∀ way ∈ e.ways, ∀ f ∈ way, on f = other f) : gets system on e = gets system other e := by
  have : e.ways.any (·.all on) = e.ways.any (·.all other) := by
    rw [Bool.eq_iff_iff]
    simp only [List.any_eq_true, List.all_eq_true]
    constructor
    · rintro ⟨way, hw, all⟩
      exact ⟨way, hw, fun f hf => same way hw f hf ▸ all f hf⟩
    · rintro ⟨way, hw, all⟩
      exact ⟨way, hw, fun f hf => (same way hw f hf).symm ▸ all f hf⟩
  simp [gets, this]

/-- **Every flag does something**: with all others on, it alone decides whether
something is there, on one system at least. -/
theorem every_flag_decides : ∀ f ∈ Table.flags, ∃ system ∈ [System.linux, .darwin], ∃ e ∈ effects,
    gets system (fun _ => true) e = true ∧ gets system (· != f.1) e = false := by
  decide +kernel

/-- No line names a flag that does not exist, or a thing that needs none. -/
theorem flags_are_known : ∀ e ∈ effects, e.ways ≠ [] ∧
    ∀ way ∈ e.ways, way ≠ [] ∧ ∀ f ∈ way, (Table.flags.lookup f).isSome := by
  decide +kernel

end Dotfiles.Effects
