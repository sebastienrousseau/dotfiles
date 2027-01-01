/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau

  Writes what the proved models answer to `vectors/*.tsv`. The tests in
  tests/unit/proofs/ replay each file against the real functions, so a model
  and the code it stands for cannot drift apart unnoticed.
-/
import Vectors.Aliases
import Vectors.Checks
import Vectors.Cost
import Vectors.Dispatch
import Vectors.Download
import Vectors.Events
import Vectors.Flags
import Vectors.Generations
import Vectors.Listing
import Vectors.Lock
import Vectors.Log
import Vectors.Merge
import Vectors.Names
import Vectors.Policy
import Vectors.Posture
import Vectors.Prompt
import Vectors.Quote
import Vectors.Sandbox
import Vectors.Setup
import Vectors.Theme
import Vectors.Top
import Vectors.Version
import Vectors.Source
import Vectors.Profile
import Vectors.Uninstall
import Vectors.Incident
import Vectors.Consent
import Vectors.Capture
import Vectors.Modes
import Vectors.Context
import Vectors.Restore
import Vectors.Secret
import Vectors.Cert
import Vectors.Tools
import Vectors.Sessions
import Vectors.Starts
import Vectors.Fleet
import Vectors.Quiet
import Vectors.Protect
import Vectors.Machine
import Vectors.Parts
import Vectors.Config
import Vectors.Hooks
import Vectors.Modules
import Vectors.AiTools
import Vectors.Whole
import Vectors.Seal
import Vectors.Host
import Vectors.Caches
import Vectors.Fonts
import Vectors.Forms
import Vectors.DryRuns
import Vectors.Options
import Vectors.Scenes
import Vectors.Heal
import Vectors.Reads
import Vectors.Effects
import Vectors.Find

def write (name : String) (rows : Vectors.Rows) : IO Unit := do
  IO.FS.writeFile s!"vectors/{name}.tsv" (String.join (rows.map fun r => "\t".intercalate r ++ "\n"))
  IO.println s!"{name}: {rows.length}"

def main : IO Unit := do
  write "download" DownloadVectors.rows
  write "installer" DownloadVectors.installer
  write "quote" QuoteVectors.rows
  write "policy" PolicyVectors.rows
  write "policy-closed" PolicyVectors.closed
  write "policy-hook" PolicyVectors.hooks
  write "policy-gateway" PolicyVectors.requests
  write "policy-budget" PolicyVectors.budgets
  write "checks" ChecksVectors.rows
  write "checks-points" ChecksVectors.points
  write "log-strings" LogVectors.strings
  write "log-fields" LogVectors.fields
  write "log-levels" LogVectors.written_
  write "log-prune" LogVectors.pruned
  write "log-dated" LogVectors.dated
  write "names" NamesVectors.rows
  write "names-hooks" NamesVectors.hooks
  write "sandbox-start" SandboxVectors.starts
  write "sandbox-mounts" SandboxVectors.mounts
  write "sandbox-variables" SandboxVectors.variables
  write "sandbox-workspace" SandboxVectors.workspaces
  write "versions" VersionVectors.rows
  write "aliases" AliasesVectors.rows
  write "merge" MergeVectors.rows
  write "agent-events" EventsVectors.rows
  write "flags" FlagsVectors.rows
  write "theme-contrast" ThemeVectors.contrasts
  write "theme-rollback" ThemeVectors.undone
  write "prompt" PromptVectors.rows
  write "cost-resolve" CostVectors.rows
  write "posture-controls" PostureVectors.controls
  write "posture-read" PostureVectors.read
  write "posture-judged" PostureVectors.judged
  write "tool-export" PostureVectors.exported
  write "generations-prune" GenerationVectors.pruned
  write "generations-settle" GenerationVectors.settled
  write "rollback" RollbackVectors.rows
  write "lock" LockVectors.rows
  write "setup-wait" SetupVectors.waits
  write "setup-beside" SetupVectors.besides
  write "setup-run" SetupVectors.runs
  write "setup-state" SetupVectors.states
  write "setup-prepare" SetupVectors.prepared
  write "listing" ListingVectors.rows
  write "dispatch" DispatchVectors.rows
  write "source" SourceVectors.rows
  write "source-release" SourceVectors.release
  write "profile-rules" ProfileVectors.rules
  write "profile-answers" ProfileVectors.answers
  write "uninstall" UninstallVectors.rows
  write "uninstall-commands" UninstallVectors.commands
  write "incident-roots" IncidentVectors.roots_
  write "incident-tree" IncidentVectors.trees
  write "incident-sent" IncidentVectors.sent
  write "incident-signals" IncidentVectors.signals
  write "consent" ConsentVectors.rows
  write "capture" CaptureVectors.rows
  write "capture-lines" CaptureVectors.lines
  write "modes-start" ModesVectors.starts
  write "modes-save" ModesVectors.saved
  write "modes-keep" ModesVectors.kept
  write "context-body" ContextVectors.bodies
  write "skill-copies" ContextVectors.copies
  write "restore" RestoreVectors.rows
  write "restore-names" RestoreVectors.names
  write "secret-set" SecretVectors.rows
  write "secret-verdict" SecretVectors.verdicts
  write "cert" CertVectors.rows
  write "tools-remove" ToolsVectors.removals
  write "tools-hand" ToolsVectors.handed
  write "tools-project" ToolsVectors.projects
  write "tools-plugin" ToolsVectors.plugins
  write "session-names" SessionsVectors.names
  write "session-free" SessionsVectors.freeNames
  write "session-args" SessionsVectors.args
  write "session-files" SessionsVectors.files
  write "session-stop" SessionsVectors.stops
  write "session-restore" SessionsVectors.restores
  write "starts-bg" StartsVectors.starts
  write "starts-once" StartsVectors.onceRows
  write "fleet-apply" FleetVectors.apply
  write "fleet-push" FleetVectors.push
  write "fleet-policy" FleetVectors.policy
  write "quiet" QuietVectors.rows
  write "protect-apply" ProtectVectors.confirmed
  write "protect-tuned" ProtectVectors.tuned
  write "protect-resolver" ProtectVectors.resolvers
  write "protect-parts" ProtectVectors.parts
  write "machine-update" MachineVectors.updates
  write "machine-job" MachineVectors.jobs
  write "machine-pull" MachineVectors.pulls
  write "machine-prune" MachineVectors.prunes
  write "machine-clean" MachineVectors.cleans
  write "machine-schedule" MachineVectors.schedules
  write "machine-link" MachineVectors.links
  write "parts" PartsVectors.rows
  write "parts-commands" PartsVectors.real
  write "parts-on" PartsVectors.switches
  write "top" TopVectors.rows
  write "config-sync" ConfigVectors.syncs
  write "config-files" ConfigVectors.files
  write "config-save" ConfigVectors.saves
  write "config-init" ConfigVectors.inits
  write "config-import" ConfigVectors.imports
  write "hooks" HooksVectors.rows
  write "hooks-codex" HooksVectors.codexRows
  write "modules-remove" ModulesVectors.removals
  write "modules-update" ModulesVectors.updates
  write "modules-undo" ModulesVectors.undone
  write "modules-install" ModulesVectors.installs
  write "modules-url" ModulesVectors.urls
  write "aitools-install" AiToolsVectors.installs
  write "aitools-update" AiToolsVectors.updates
  write "aitools-kill" AiToolsVectors.kills
  write "aitools-single" AiToolsVectors.singles
  write "aitools-login" AiToolsVectors.logins
  write "aitools-pattern" AiToolsVectors.patterns
  write "whole-write" WholeVectors.writes
  write "whole-command" WholeVectors.commands
  write "whole-backup" WholeVectors.backups
  write "whole-tar" WholeVectors.tars
  write "seal-make" SealVectors.makes
  write "seal-name" SealVectors.names
  write "seal-edit" SealVectors.edits
  write "host-profile" HostVectors.profiles
  write "host-init" HostVectors.inits
  write "caches-clear" CachesVectors.rows
  write "fonts-install" FontsVectors.rows
  write "heal-report" HealVectors.rows
  write "reads" ReadsVectors.rows
  write "forms" FormsVectors.rows
  write "dry-runs" DryRunsVectors.rows
  write "options" OptionsVectors.rows
  write "scenes" ScenesVectors.rows
  write "effects" EffectsVectors.rows
  write "find" FindVectors.rows
