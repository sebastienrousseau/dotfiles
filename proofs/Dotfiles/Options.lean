/-
SPDX-License-Identifier: Apache-2.0 OR MIT
Copyright (c) 2015-2026 Sebastien Rousseau

What an option brings about. Each case is a command with its option and a
phrase that is there with the option and not without it: in what the command
says, in what it changes, or in what another program is told.
`tests/unit/proofs/test_options_model.sh` gives the real command both.
-/
import Dotfiles.Reads
import Dotfiles.DryRuns

namespace Dotfiles.Options

structure Case where
  command : String
  /-- The other words; `@` is where the option goes when that is not their end. -/
  words : List String := []
  /-- The option, with its value. -/
  option : List String
  given : List String := []
  /-- What is there with the option only; `no X` is that X is there without it only. -/
  shows : String

def cases : List Case :=
  [{ command := "agent mode run", words := ["@", "plan", "--", "true"], option := ["--sandbox"],
     given := ["a choice of no sandbox"], shows := "[sandbox]" },
   { command := "agent mode run", words := ["@", "plan", "--", "true"], option := ["--no-sandbox"],
     shows := "no [sandbox]" },
   { command := "agent mode run", words := ["--sandbox", "@", "plan", "--", "true"], option := ["--no-network"],
     shows := "[sandbox, no network]" },
   { command := "ai update", option := ["--check"], shows := "mise latest codex" },
   { command := "cli new", words := ["greet"], option := ["--lang", "cobol"],
     shows := "unsupported --lang cobol" },
   { command := "cli new", words := ["greet"], option := ["--dir", "~/own"],
     shows := "home/own is not a dotfiles checkout" },
   { command := "config check", option := ["--check"], shows := "status 1" },
   { command := "config check", option := ["--fix"], given := ["linters"], shows := "Auto-fixing with shfmt" },
   { command := "doctor status", option := ["--fix"], given := ["a lost link"], shows := "Performance ==" },
   { command := "doctor status", words := ["--fix"], option := ["--force"],
     given := ["a lost link", "DOTFILES_NONINTERACTIVE=0"], shows := "- .local/bin/gone" },
   { command := "doctor restore", option := ["--list"],
     given := ["a generation"], shows := "Available Backups" },
   { command := "doctor restore", option := ["--diff", "HEAD~1"], given := ["a repository"], shows := "+two" },
   { command := "doctor rollback", words := ["backup"], option := ["--verbose"],
     given := ["a generation"], shows := "Backing up" },
   { command := "doctor snapshot new", option := ["--baseline"], shows := "snapshots/baseline.json" },
   { command := "doctor snapshot new", words := ["--baseline"], option := ["--force"],
     given := ["a baseline"], shows := "✓ Snapshot" },
   { command := "system update", words := ["--yes"], option := ["--globals"], shows := "Language globals" },
   { command := "system clean", words := ["--yes"], option := ["--logs"], shows := "usage.jsonl" },
   { command := "config save", option := ["--provider", "codex"],
     given := ["a repository"], shows := "using codex" },
   { command := "config init", words := ["someone", "--yes"], option := ["--no-apply"],
     shows := "Apply after? no" },
   { command := "secret cert new", option := ["--ttl", "1h"], given := ["a key"], shows := "-V -1h:+1h" },
   { command := "secret cert new", option := ["--principal", "me"], given := ["a key"], shows := "-n me" },
   { command := "theme wallpaper set", words := ["rotate"], option := ["--interval", "7"],
     given := ["wallpapers", "no time"], shows := "sleep 7" },
   { command := "theme wallpaper set", words := ["rotate"], option := ["--once"],
     given := ["wallpapers", "no time"], shows := "status 0" },
   { command := "theme wallpaper set", words := ["rotate", "--once"], option := ["--light"],
     given := ["wallpapers", "a dark desktop"], shows := "applied (light)" },
   { command := "theme wallpaper set", words := ["rotate", "--once"], option := ["--dark"],
     given := ["wallpapers"], shows := "hill-dark.jpg" },
   { command := "ui run", words := ["@", "--", "false"], option := ["--label", "Knitting"],
     shows := "Knitting" },
   { command := "ai start", words := ["--bg", "@", "claude", "hello"], option := ["--role", "review"],
     shows := "-review" },
   { command := "agent policy show", option := ["--no-network"], shows := "no network open" },
   { command := "ai check", option := ["--on", "box"], given := ["a fleet"], shows := "me@box.example" },
   { command := "ai wait", words := ["one"], option := ["--timeout", "7"],
     given := ["herdr-core"], shows := "still working after 7s" },
   { command := "mcp check", option := ["--strict"],
     given := ["MCP_POLICY_CONFIG=~/none.json"], shows := "status 1" },
   { command := "mcp check", option := ["--tools"], shows := "its tools could not be read" },
   { command := "agent card check", option := ["--strict"], given := ["a faulty card"], shows := "status 1" },
   { command := "cli hook status", option := ["--costs", "~/prices.tsv"],
     given := ["prices"], shows := " COST " },
   { command := "fleet apply", option := ["--agents"], given := ["a fleet"], shows := "dot cli hook install" },
   { command := "fleet push", option := ["--agents"], given := ["a fleet"], shows := "dot cli hook install" },
   { command := "fleet apply", option := ["--host", "nowhere"],
     given := ["a fleet"], shows := "host not found: nowhere" },
   { command := "fleet push", option := ["--host", "nowhere"],
     given := ["a fleet"], shows := "host not found: nowhere" },
   { command := "fleet apply", option := ["--cmd", "uptime"],
     given := ["a fleet"], shows := "/.local/bin:$PATH\"; uptime" },
   { command := "fleet push", option := ["--cmd", "uptime"],
     given := ["a fleet"], shows := "/.local/bin:$PATH\"; uptime" },
   { command := "fleet apply", option := ["--jobs", "2"], given := ["a fleet"], shows := "Parallel 2" },
   { command := "fleet push", option := ["--jobs", "2"], given := ["a fleet"], shows := "Parallel 2" },
   { command := "fleet apply", option := ["--verify-hosts"], given := ["a fleet"], shows := "known_hosts" },
   { command := "fleet push", option := ["--verify-hosts"], given := ["a fleet"], shows := "known_hosts" }]

/-- The options that a case is about, by command. -/
def told (key : String) : List String :=
  (cases.filter (·.command == key)).flatMap (·.option.take 1)

/-- The options of commands that change something, and whose effect is a
decision with a theorem of its own. -/
def elsewhere : List (String × String) :=
  [("agent run", "sandbox"), ("agent run", "no-sandbox"), ("agent run", "no-network"),
   ("agent suspend", "all"), ("agent mode set", "sandbox"), ("agent mode set", "no-sandbox"),
   ("agent skill install", "force"), ("ai install", "yes"), ("ai update", "yes"), ("ai start", "bg"),
   ("ai start", "name"), ("ai start", "cwd"), ("ai start", "sandbox"), ("ai start", "no-sandbox"),
   ("ai start", "no-network"), ("ai run", "style"), ("ai run", "sandbox"), ("ai run", "no-sandbox"),
   ("ai run", "no-network"), ("config sync", "check"), ("config sync", "pull"),
   ("config save", "edit"), ("config init", "force"), ("config uninstall", "force"),
   ("config import", "yes"), ("session new", "cwd"), ("system update", "yes"),
   ("system clean", "caches"), ("system clean", "yes")]

/-- **Every option of a command that changes something is accounted for:** it
has a case here, is one of a dry run, or has a theorem of its own. A new option
breaks this until one of them holds. -/
theorem every_option_is_accounted_for :
    ((Table.options.filter fun o => !Reads.reading.contains o.key).filter fun o =>
      !(told o.key ++ DryRuns.told o.key).contains ("--" ++ o.a)).map (fun o => (o.key, o.a)) = elsewhere := by
  decide +kernel

/-- Each case is about an option that the command has. -/
theorem each_case_has_its_option : ∀ c ∈ cases, ∃ o ∈ Table.options,
    o.key = c.command ∧ c.option.head? = some ("--" ++ o.a) := by decide +kernel

/-- The run without the option really is without it. -/
theorem the_other_run_is_without_it : ∀ c ∈ cases, ∀ o ∈ c.option.head?, o ∉ c.words := by decide +kernel

end Dotfiles.Options
