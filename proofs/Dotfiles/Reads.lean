/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Table

/-! The contract of each command that only reads.

It leaves your files as they were, and its exit status says whether it
worked. What a command *needs* is what it cannot answer without. The list
below says it for every one; `tests/framework/read_status.py` holds the real
commands to it: each runs where everything is there, where nothing but its
needs is there, once for each need that is missing, and with an option that
does not exist. The weight is in that replay. The theorems say that the list
leaves no reading command out, and what the status is then worth.
-/

namespace Dotfiles.Reads

/-- What a command may be unable to answer without. -/
inductive Need where
  | agentState | aliases | architect | claude | curl | dotAiProxy | dotAiTui | dotMcp | dotPolicy | dotTop
  | fcList | filesInStep | findmnt | fzf | gatewayLog | gsettings | key | lsblk
  | minisign | noFault | pass | pattern | registry | resolvectl | sandbox | signature
  | signedReport | signingKey | sshKeygen | store | systemctl | terminal | tmux | verifier
  | wasmtime
  deriving Repr, DecidableEq

/-- What the test calls it. -/
def Need.name : Need → String
  | .agentState => "agent state"
  | .aliases => "aliases"
  | .architect => "architect"
  | .claude => "claude"
  | .curl => "curl"
  | .dotAiProxy => "dot-ai-proxy"
  | .dotAiTui => "dot-ai-tui"
  | .dotMcp => "dot-mcp"
  | .dotPolicy => "dot-policy"
  | .dotTop => "dot-top"
  | .fcList => "fc-list"
  | .filesInStep => "files in step"
  | .findmnt => "findmnt"
  | .fzf => "fzf"
  | .gatewayLog => "gateway log"
  | .gsettings => "gsettings"
  | .key => "key"
  | .lsblk => "lsblk"
  | .minisign => "minisign"
  | .noFault => "no fault"
  | .pass => "pass"
  | .pattern => "pattern"
  | .registry => "registry"
  | .resolvectl => "resolvectl"
  | .sandbox => "sandbox"
  | .signature => "signature"
  | .signedReport => "signed report"
  | .signingKey => "signing key"
  | .sshKeygen => "ssh-keygen"
  | .store => "store"
  | .systemctl => "systemctl"
  | .terminal => "terminal"
  | .tmux => "tmux"
  | .verifier => "verifier"
  | .wasmtime => "wasmtime"

structure Contract where
  command : String
  /-- the words after it, for one that shows or takes something -/
  words : String := ""
  needs : List Need := []
  /-- it takes any word, as a question does: none is an unknown option -/
  anyWord : Bool := false
  /-- it never fails: its answer is what it prints, since an agent would take
  a failure of its hook for a verdict -/
  neverFails : Bool := false
  /-- it keeps the list that it fetched, in its cache -/
  keepsList : Bool := false
  deriving Repr, DecidableEq

/-- Every reading command, in the order of the command table. -/
def contracts : List Contract :=
  [{ command := "agent status" },
   { command := "agent check" },
   { command := "agent export" },
   { command := "agent mode list" },
   { command := "agent mode show", words := "ask" },
   { command := "agent context show" },
   { command := "agent card show" },
   { command := "agent log show" },
   { command := "agent checkpoint list" },
   { command := "agent policy show", needs := [.sandbox] },
   { command := "agent budget show", needs := [.dotPolicy] },
   { command := "agent skill list" },
   { command := "agent skill check" },
   { command := "agent delegate list" },
   { command := "agent context check" },
   { command := "agent card check" },
   { command := "ai open" },
   { command := "ai list" },
   { command := "ai gateway serve", needs := [.dotAiProxy] },
   { command := "ai check", needs := [.sandbox] },
   { command := "ai ask", words := "hello", needs := [.architect, .claude, .sandbox], anyWord := true },
   { command := "ai pattern list" },
   { command := "ai cost show", needs := [.dotAiTui] },
   { command := "ai gateway show", needs := [.key, .curl] },
   { command := "ai gateway export", needs := [.gatewayLog] },
   { command := "ai inventory show" },
   { command := "ai pattern show", words := "review", needs := [.pattern] },
   { command := "ai policy show", needs := [.dotPolicy] },
   { command := "ai policy check", needs := [.dotPolicy] },
   { command := "ai pattern export", words := "--hc review", needs := [.pattern] },
   { command := "ai status" },
   { command := "ai wait", words := "work --timeout 1", needs := [.tmux, .agentState] },
   { command := "attest show" },
   { command := "attest export" },
   { command := "attest verify", needs := [.wasmtime, .verifier] },
   { command := "cli list" },
   { command := "cli show", words := "config", needs := [.minisign, .registry, .curl, .signature], keepsList := true },
   { command := "cli verify" },
   { command := "cli completion show", words := "zsh" },
   { command := "cli registry show" },
   { command := "cli hook status" },
   { command := "cli hook check", neverFails := true },
   { command := "config status" },
   { command := "config diff" },
   { command := "config check" },
   { command := "config export" },
   { command := "config path show" },
   { command := "config profile show" },
   { command := "doctor status" },
   { command := "doctor check", needs := [.noFault] },
   { command := "doctor score show", words := "--json" },
   { command := "doctor snapshot list" },
   { command := "doctor perf show" },
   { command := "doctor perf measure" },
   { command := "doctor drift show", needs := [.filesInStep] },
   { command := "doctor conflict list" },
   { command := "doctor metric list" },
   { command := "doctor report show" },
   { command := "fleet status" },
   { command := "fleet drift show" },
   { command := "fleet namespace list" },
   { command := "fleet log show" },
   { command := "fleet policy show" },
   { command := "fleet posture show", needs := [.noFault] },
   { command := "fleet posture export", needs := [.signingKey, .sshKeygen] },
   { command := "fleet posture verify", words := "missing.json", needs := [.signedReport] },
   { command := "mcp list" },
   { command := "mcp check" },
   { command := "mcp serve", needs := [.dotMcp] },
   { command := "secret status", needs := [.pass, .store] },
   { command := "secret list" },
   { command := "secret show", words := "A_NAME", needs := [.pass] },
   { command := "secret check" },
   { command := "secret key list" },
   { command := "secret cert list" },
   { command := "secret provider show" },
   { command := "security status", needs := [.systemctl, .gsettings, .resolvectl, .findmnt, .lsblk] },
   { command := "security policy show" },
   { command := "security disk show", needs := [.findmnt, .lsblk] },
   { command := "security score show" },
   { command := "security firewall show", needs := [.systemctl] },
   { command := "security telemetry show", needs := [.systemctl] },
   { command := "security dns show", needs := [.resolvectl] },
   { command := "security lock show", needs := [.gsettings] },
   { command := "security usb show", needs := [.gsettings] },
   { command := "session select", words := "work", needs := [.tmux] },
   { command := "session list", needs := [.tmux] },
   { command := "session open", words := "work", needs := [.tmux] },
   { command := "shell status" },
   { command := "shell history list" },
   { command := "shell alias list" },
   { command := "shell alias check", needs := [.aliases] },
   { command := "shell alias show", words := "ll" },
   { command := "shell alias status" },
   { command := "shell alias export", words := "--output -" },
   { command := "system status" },
   { command := "system show" },
   { command := "system schedule list" },
   { command := "system settings show" },
   { command := "system icloud status" },
   { command := "theme show" },
   { command := "theme list" },
   { command := "theme font list", needs := [.fcList] },
   { command := "tool list" },
   { command := "tool export" },
   { command := "top record show", needs := [.dotTop] },
   { command := "top report show", needs := [.dotTop] },
   { command := "ui show" },
   { command := "ui select", needs := [.terminal, .fzf] },
   { command := "ui table show" }]

/-- The reading commands in the table that the product runs from. -/
def reading : List String :=
  (Table.commands.filter fun c => c.b == "read" && c.a != "").map (·.key)

/-- `dot secret export` prints secrets, so no test runs it with this list:
`Quote` proves what it prints. -/
def elsewhere : List String := ["secret export"]

/-- **No reading command is without a contract, and nothing that changes
something has one.** A command that is added, removed or turned into one that
writes breaks this. -/
theorem every_reading_command_has_its_contract :
    contracts.map (·.command) = reading.filter fun c => !elsewhere.contains c := by decide +kernel

/-- Whether COMMAND succeeds, in a `world` that has some needs, called with
words that it knows or not. -/
def succeeds (c : Contract) (world : Need → Bool) (known : Bool) : Bool :=
  c.neverFails || ((known || c.anyWord) && c.needs.all world)

/-- **Success means that nothing it needed was missing:** an empty answer with
status 0 is an answer, not a tool that was not there. -/
theorem success_means_nothing_was_missing (c : Contract) (world : Need → Bool) (known : Bool)
    (fails : c.neverFails = false) (h : succeeds c world known = true) : ∀ n ∈ c.needs, world n = true := by
  simp [succeeds, fails] at h
  exact h.2

/-- **What it does not need cannot make it fail:** two machines that agree on
its needs get the same status. -/
theorem only_its_needs_decide (c : Contract) (here there : Need → Bool) (known : Bool)
    (same : ∀ n ∈ c.needs, here n = there n) : succeeds c here known = succeeds c there known := by
  have : c.needs.all here = c.needs.all there := by
    rw [Bool.eq_iff_iff]
    simp only [List.all_eq_true]
    exact ⟨fun h n m => same n m ▸ h n m, fun h n m => (same n m).symm ▸ h n m⟩
  simp [succeeds, this]

/-- **One command alone never fails and one alone takes any word:** the hook
of an agent, and a question. Every other refuses an option it does not know. -/
theorem an_unknown_option_is_refused (world : Need → Bool) : ∀ c ∈ contracts,
    c.command ≠ "cli hook check" → c.command ≠ "ai ask" → succeeds c world false = false := by
  have h : ∀ c ∈ contracts, c.command ≠ "cli hook check" → c.command ≠ "ai ask" →
      c.neverFails = false ∧ c.anyWord = false := by decide +kernel
  intro c m a b
  simp [succeeds, h c m a b]

end Dotfiles.Reads
