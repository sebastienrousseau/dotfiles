/-
SPDX-License-Identifier: Apache-2.0 OR MIT
Copyright (c) 2015-2026 Sebastien Rousseau

A dry run says what would be done and does none of it. Each command that has
one is here, with the words, a home in which the real run changes something,
and what stands for a yes. `tests/unit/proofs/test_dry_runs_model.sh` gives
each to the real command twice, with and without `--dry-run`, and looks at the
files, at what other programs were told, and at the agent that would pause.
-/
import Dotfiles.Table

namespace Dotfiles.DryRuns

structure Case where
  command : String
  /-- The words, `--dry-run` among them. -/
  words : List String
  /-- What the home has, so that the real run has something to do. -/
  given : List String := []
  /-- What stands for a yes in the real run. -/
  agreed : List String := []
  /-- A phrase of the preview. -/
  shows : String
  /-- The files that even the preview leaves. -/
  leaves : List String := []

/-- The copy of the signed index of modules, which was fetched to say what it
has. -/
def index : List String :=
  ["+ .cache/dotfiles/registry/index-v2-HASH.json", "+ .cache/dotfiles/registry/index-v2-HASH.json.minisig"]

def cases : List Case :=
  [{ command := "agent suspend", words := ["PID", "--dry-run"], given := ["an agent"], shows := "claude" },
   { command := "agent resume", words := ["PID", "--dry-run"], given := ["a paused agent"], shows := "claude" },
   { command := "agent skill install", words := ["~/knit", "--dry-run"],
     given := ["a skill"], shows := "would be copied" },
   { command := "cli install", words := ["fleet", "--dry-run"],
     given := ["a part that is off"], agreed := ["--yes"], shows := "fleet" },
   { command := "cli install", words := ["own", "--dry-run"],
     given := ["a registry"], agreed := ["--yes"], shows := "own", leaves := index },
   { command := "cli update", words := ["own", "--dry-run"],
     given := ["a module"], agreed := ["--yes"], shows := "own", leaves := index },
   { command := "cli remove", words := ["fleet", "--dry-run"], agreed := ["--yes"], shows := "fleet" },
   { command := "cli remove", words := ["own", "--dry-run"],
     given := ["a module"], agreed := ["--yes"], shows := "own" },
   { command := "cli hook install", words := ["--agent", "claude", "--dry-run"], shows := "claude" },
   { command := "cli hook remove", words := ["--agent", "claude", "--dry-run"],
     given := ["a hook"], shows := "claude" },
   { command := "config update", words := ["--dry-run"], shows := "Updating dotfiles" },
   { command := "config update", words := ["--dry-run"],
     given := ["a repository"], shows := "Updating dotfiles" },
   { command := "config update", words := ["--dry-run", "--async"],
     shows := "in the background", leaves := ["+ .local/state/dot/config/update/last.log"] },
   { command := "config init", words := ["someone", "--dry-run"],
     agreed := ["--yes"], shows := "no changes made" },
   { command := "doctor check", words := ["--heal", "--dry-run"],
     given := ["a lost link"], agreed := ["--force"], shows := "Would" },
   { command := "doctor fix", words := ["--dry-run"],
     given := ["a lost link"], agreed := ["--force"], shows := "Would" },
   { command := "doctor restore", words := ["--latest", "--dry-run"],
     given := ["a generation"], shows := "Would restore: .zshrc" },
   { command := "doctor restore", words := ["--git", "HEAD~1", "--dry-run"],
     given := ["a repository"], shows := "Dry run" },
   { command := "doctor rollback", words := ["--dry-run"],
     given := ["a generation"], agreed := ["--force"], shows := "Would restore: .zshrc" },
   { command := "fleet apply", words := ["--dry-run"],
     given := ["a fleet"], shows := "no SSH connections opened" },
   { command := "fleet push", words := ["--dry-run"],
     given := ["a fleet"], shows := "no SSH connections opened" },
   { command := "security firewall apply", words := ["--dry-run"],
     given := ["DOTFILES_FIREWALL=1"], shows := "dry-run" },
   { command := "security telemetry apply", words := ["--dry-run"],
     given := ["DOTFILES_TELEMETRY=1"], shows := "dry-run" },
   { command := "security dns apply", words := ["--dry-run"], given := ["DOTFILES_DOH=1"], shows := "dry-run" },
   { command := "security lock apply", words := ["--dry-run"],
     given := ["DOTFILES_LOCK=1"], shows := "dry-run" },
   { command := "security usb apply", words := ["--dry-run"],
     given := ["DOTFILES_USB_SAFETY=1"], shows := "dry-run" },
   { command := "session restore", words := ["--dry-run"],
     given := ["a lost session"], agreed := ["--yes"], shows := "work2" },
   { command := "tool remove", words := ["--dry-run"], agreed := ["--yes"], shows := "showing what" }]

/-- The words of a command that ask for a preview. -/
def previews (key : String) : Bool := Table.options.any fun o => o.key == key && o.a == "dry-run"

/-- Every option that a case gives to its command. -/
def told (key : String) : List String :=
  (cases.filter (·.command == key)).flatMap fun c => c.words ++ c.agreed

/-- **Every command that offers a dry run is tried.** A new one breaks this
until it has a case. -/
theorem every_dry_run_is_tried : ∀ o ∈ Table.options, o.a = "dry-run" → ∃ c ∈ cases, c.command = o.key := by
  decide +kernel

/-- And each case is one of a command that offers it, and asks for it. -/
theorem each_case_is_a_dry_run : ∀ c ∈ cases, previews c.command = true ∧ "--dry-run" ∈ c.words := by decide +kernel

/-- **A dry run leaves nothing**, but for two things that are no change of
what it is about: the index of modules that it fetched, and the log of a
preview in the background, which has no other place to go. -/
theorem a_dry_run_leaves_nothing : ∀ c ∈ cases, c.leaves ≠ [] →
    (c.leaves = index ∧ c.command ∈ ["cli install", "cli update"]) ∨
    (c.leaves = ["+ .local/state/dot/config/update/last.log"] ∧ "--async" ∈ c.words) := by decide +kernel

/-- A yes beside it changes nothing of that: no case has to leave it out, and
none gives one. -/
theorem the_yes_is_for_the_real_run : ∀ c ∈ cases, ∀ w ∈ c.agreed, w ∉ c.words := by decide +kernel

end Dotfiles.DryRuns
