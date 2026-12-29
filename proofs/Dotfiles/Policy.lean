/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Glob
import Dotfiles.Segments

/-!
# What an AI agent may do

The decision of `dot-policy` (`eval.go`, `policy.go`, `gateway.go` and
`budget.go` of `defaults/dot_local/share/dot-policy`) and of its hook
(`plugins/cli/libexec/hook-check.sh`).

Not modelled: how a shell command hides what it does, beyond what
`Segments.lean` finds. The program says of itself that it is a guardrail and
not a shell parser; and the system guard (`system.go`) is `guard` here, a yes
or no from outside.
-/

namespace Dotfiles.Policy
open Glob

structure Rules where
  tools : List String := []
  toolsDeny : List String := []
  pathsAllow : List String := []
  pathsDeny : List String := []
  hostsAllow : List String := []
  hostsDeny : List String := []
  commandsAllow : List String := []
  commandsDeny : List String := []

/-- A tool call: its name and class, the paths and hosts it names, and, of a
shell command, the whole, the parts between the separators and what each
command that a part may start reads like. -/
structure Call where
  tool : String
  kind : String
  paths : List String := []
  command : Option String := none
  parts : List String := []
  runs : List String := []
  hosts : List String := []

def any (slash : Bool) (patterns : List String) (s : String) : Bool := patterns.any (glob slash · s)

/-- Whether a list denies `s`: its deny list names it, or it has an allow
list that does not. -/
def refuses (slash : Bool) (allow deny : List String) (s : String) : Bool :=
  any slash deny s || (allow ≠ [] && !any slash allow s)

inductive Verdict
  | allow
  | toolDenied | toolNotAllowed
  | pathDenied | pathOutside
  | commandDenied | commandNotAllowed
  | system
  | hostDenied | hostNotAllowed
  | invalid
  deriving DecidableEq, Repr

def first (l : List Verdict) : Verdict := (l.find? (· ≠ .allow)).getD .allow

def decideTool (r : Rules) (c : Call) : Verdict :=
  if any true r.toolsDeny c.kind || any true r.toolsDeny c.tool then .toolDenied
  else if any true r.tools c.kind || any true r.tools c.tool then .allow
  else .toolNotAllowed

def decideOne (allow deny : List String) (denied outside : Verdict) (s : String) : Verdict :=
  if any true deny s then denied else if allow ≠ [] && !any true allow s then outside else .allow

def decideCommand (r : Rules) (c : Call) : Verdict :=
  match c.command with
  | none => .allow
  | some whole =>
    if (whole :: (c.parts ++ c.runs)).any (any false r.commandsDeny) then .commandDenied
    else if r.commandsAllow ≠ [] && c.parts.any (!any false r.commandsAllow ·) then .commandNotAllowed
    else .allow

/-- `Decide` -/
def decide_ (r : Rules) (c : Call) (guard : Bool) : Verdict :=
  first ([decideTool r c] ++ c.paths.map (decideOne r.pathsAllow r.pathsDeny .pathDenied .pathOutside) ++
    [decideCommand r c, if guard then .system else .allow] ++
    c.hosts.map (decideOne r.hostsAllow r.hostsDeny .hostDenied .hostNotAllowed))

theorem first_allow (l : List Verdict) : first l = .allow ↔ ∀ v ∈ l, v = .allow := by
  unfold first
  cases h : l.find? (· ≠ .allow) with
  | none => simpa using h
  | some v =>
    have := List.find?_some h
    have hv := List.mem_of_find?_eq_some h
    simp only [ne_eq, decide_not, Bool.not_eq_true', decide_eq_false_iff_not] at this
    exact ⟨fun e => absurd (by simpa using e) this, fun e => absurd (e v hv) this⟩

/-- **What it takes to be allowed**: the tool, every path, every part of a
command and every host, each on its own. -/
theorem allowed_iff (r : Rules) (c : Call) (guard : Bool) : decide_ r c guard = .allow ↔
    decideTool r c = .allow ∧ (∀ p ∈ c.paths, refuses true r.pathsAllow r.pathsDeny p = false) ∧
      decideCommand r c = .allow ∧ guard = false ∧ ∀ h ∈ c.hosts, refuses true r.hostsAllow r.hostsDeny h = false := by
  have one : ∀ allow deny (x y : Verdict) s, x ≠ .allow → y ≠ .allow →
      (decideOne allow deny x y s = .allow ↔ refuses true allow deny s = false) := by
    intro allow deny x y s hx hy
    unfold decideOne refuses
    cases any true deny s <;> cases hc : (decide (allow ≠ []) && !any true allow s) <;>
      simp only [Bool.false_eq_true, ite_false, ite_true, Bool.or_self, Bool.or_true, Bool.true_or, hx, hy, Bool.true_eq_false]
  rw [decide_, first_allow]
  simp only [List.mem_append, List.mem_map, List.mem_cons, List.not_mem_nil, or_false]
  constructor
  · intro h
    refine ⟨h _ (.inl (.inl (.inl rfl))), fun p hp => ?_, h _ (.inl (.inr (.inl rfl))), ?_, fun x hx => ?_⟩
    · exact (one _ _ _ _ _ (by decide) (by decide)).mp (h _ (.inl (.inl (.inr ⟨p, hp, rfl⟩))))
    · have := h _ (.inl (.inr (.inr rfl)))
      cases guard
      · rfl
      · cases this
    · exact (one _ _ _ _ _ (by decide) (by decide)).mp (h _ (.inr ⟨x, hx, rfl⟩))
  · rintro ⟨h1, h2, h3, h4, h5⟩ v (((rfl | ⟨p, hp, rfl⟩) | rfl | rfl) | ⟨x, hx, rfl⟩)
    · exact h1
    · exact (one _ _ _ _ _ (by decide) (by decide)).mpr (h2 p hp)
    · exact h3
    · rw [h4]; rfl
    · exact (one _ _ _ _ _ (by decide) (by decide)).mpr (h5 x hx)

/-- **Deny wins**: what one deny pattern names is refused, whatever the allow
lists say, for a tool, a path, a host, a whole command, any one part of it
and any command a part may start. -/
theorem deny_wins (r : Rules) (c : Call) (guard : Bool)
    (h : any true r.toolsDeny c.kind = true ∨ any true r.toolsDeny c.tool = true ∨
      (∃ p ∈ c.paths, any true r.pathsDeny p = true) ∨ (∃ x ∈ c.hosts, any true r.hostsDeny x = true) ∨
      ∃ whole, c.command = some whole ∧ ∃ s ∈ whole :: (c.parts ++ c.runs), any false r.commandsDeny s = true) :
    decide_ r c guard ≠ .allow := by
  intro ha
  obtain ⟨h1, h2, h3, _, h5⟩ := (allowed_iff r c guard).mp ha
  rcases h with h | h | ⟨p, hp, h⟩ | ⟨x, hx, h⟩ | ⟨whole, hw, s, hs, h⟩
  · simp [decideTool, h] at h1
  · simp [decideTool, h] at h1
  · have := h2 p hp; simp [refuses, h] at this
  · have := h5 x hx; simp [refuses, h] at this
  · have : (whole :: (c.parts ++ c.runs)).any (any false r.commandsDeny) = true := List.any_eq_true.mpr ⟨s, hs, h⟩
    simp only [decideCommand, hw, this, ite_true] at h3
    cases h3

/-- **A tool that no pattern names is refused**, so a mode with no `tools`
allows nothing. -/
theorem no_tool_by_default (r : Rules) (c : Call) (guard : Bool) (h : r.tools = []) :
    decide_ r c guard ≠ .allow := by
  intro ha
  have := ((allowed_iff r c guard).mp ha).1
  simp only [decideTool, h, any, List.any_nil, Bool.or_self, Bool.false_eq_true, ite_false] at this
  split at this <;> cases this

/-- **A part that no pattern allows is refused**, when the mode lists the
commands it allows. -/
theorem every_part_must_be_allowed (r : Rules) (c : Call) (guard : Bool) (whole s : String)
    (hw : c.command = some whole) (hs : s ∈ c.parts) (hl : r.commandsAllow ≠ [])
    (h : any false r.commandsAllow s = false) : decide_ r c guard ≠ .allow := by
  intro ha
  have := ((allowed_iff r c guard).mp ha).2.2.1
  have hp : c.parts.any (!any false r.commandsAllow ·) = true := List.any_eq_true.mpr ⟨s, hs, by simp [h]⟩
  simp only [decideCommand, hw, hp, ne_eq, hl, not_false_eq_true, decide_true, Bool.and_self, ite_true] at this
  split at this <;> cases this

/-- The shell command `line`, as `Decide` takes it apart. -/
def shell (tool line : String) : Call :=
  { tool, kind := "shell", command := some line, parts := Segments.parts line, runs := Segments.runs line }

open Segments in
/-- **A denied command is refused wherever it starts**: after any separator,
inside `$( )`, `<( )`, backquotes, a subshell, an `if` or a loop, and behind
`sudo`, `env`, `command`, `xargs` or `bash -c` with their options, whatever
else the line does and whatever the allow lists say. -/
theorem a_denied_command_is_refused_wherever_it_starts (r : Rules) (guard : Bool) (tool line : String)
    (x sep y : List Char) (before : List Word) (cmd : Word) (args : List Word)
    (hl : joined line.toList = x ++ (sep ++ y)) (hs : sep ∈ separators) (hw : whole y = true)
    (hy : fields [] (tidy y) = before ++ cmd :: args) (h : Before before)
    (hn : opens cmd = false) (ha : assigns cmd = false) (ho : option cmd = false)
    (hd : ∃ form ∈ forms (cmd :: args), any false r.commandsDeny (text form) = true) :
    decide_ r (shell tool line) guard ≠ .allow := by
  obtain ⟨form, hf, hd⟩ := hd
  have := a_command_is_seen_wherever_it_starts line.toList sep x y before cmd args hl hs hw hy h hn ha ho form hf
  exact deny_wins r _ guard (.inr (.inr (.inr (.inr ⟨line, rfl, text form,
    List.mem_cons_of_mem _ (List.mem_append_right _ (List.mem_map_of_mem this)), hd⟩))))

/-! ## Which rules apply -/

/-- One agent's own lists: each it sets replaces the mode's. -/
structure Override where
  tools : Option (List String) := none
  toolsDeny : Option (List String) := none
  pathsAllow : Option (List String) := none
  pathsDeny : Option (List String) := none
  hostsAllow : Option (List String) := none
  hostsDeny : Option (List String) := none
  commandsAllow : Option (List String) := none
  commandsDeny : Option (List String) := none

/-- `RulesFor` -/
def Rules.with (r : Rules) (o : Override) : Rules :=
  ⟨o.tools.getD r.tools, o.toolsDeny.getD r.toolsDeny, o.pathsAllow.getD r.pathsAllow, o.pathsDeny.getD r.pathsDeny,
   o.hostsAllow.getD r.hostsAllow, o.hostsDeny.getD r.hostsDeny, o.commandsAllow.getD r.commandsAllow,
   o.commandsDeny.getD r.commandsDeny⟩

/-- The policy file, as read: certainly not there, not valid or not to be
read (a link that leads nowhere, a closed folder), or its modes. -/
inductive File
  | missing
  | broken
  | valid (default_ : String) (modes : List (String × Rules)) (agents : List ((String × String) × Override))

/-- `decideCall`. `mode` is the one asked for or kept, `""` when none is, and
`none` when the file that keeps it cannot be read; `none` for `c` is a call
that could not be read. -/
def decideCall (f : File) (agent : String) (mode : Option String) (c : Option Call) (guard : Bool) : Verdict :=
  match f, mode with
  | .missing, _ => .allow
  | .broken, _ | .valid .., none => .invalid
  | .valid default_ modes agents, some mode =>
    let mode := if mode = "" then default_ else mode
    match modes.lookup mode with
    | none => .invalid
    | some r =>
      match c with
      | none => .invalid
      | some c => decide_ (r.with ((agents.lookup (agent, mode)).getD {})) c guard

/-- **It fails closed**: with a policy file there, one that is broken or out
of reach, a mode that cannot be read, a mode it does not have and a call that
cannot be read are all refused. -/
theorem fails_closed (agent mode : String) (c : Option Call) (guard : Bool) :
    (∀ m, decideCall .broken agent m c guard ≠ .allow) ∧
      (∀ d ms as, decideCall (.valid d ms as) agent none c guard ≠ .allow) ∧
      (∀ d ms as, ms.lookup (if mode = "" then d else mode) = none →
        decideCall (.valid d ms as) agent (some mode) c guard ≠ .allow) ∧
      ∀ d ms as, decideCall (.valid d ms as) agent (some mode) none guard ≠ .allow := by
  refine ⟨by simp [decideCall], by simp [decideCall], fun d ms as h => by simp [decideCall, h], fun d ms as => ?_⟩
  simp only [decideCall]
  split <;> simp

/-! ## The hook around it -/

inductive Said | allow | deny
  deriving DecidableEq, Repr

/-- What running dot-policy gives: its word, no good end, or no program. -/
inductive Answer | said (s : Said) | failed | notInstalled
  deriving DecidableEq, Repr

/-- `check_main` for a tool call. `noPolicy` is that there is certainly no
policy file (`_check_absent`); `runs` is dot-policy's answer by the policy and
`floor` its answer by the deny-only floor, used when the user has none. -/
def hook (noPolicy : Bool) (runs floor : Answer) : Said :=
  match noPolicy, runs, floor with
  | true, _, .said s | false, .said s, _ => s
  | true, _, .notInstalled => .allow
  | _, _, _ => .deny

/-- **Unless there is certainly no policy, only dot-policy's own "allow"
allows**: one that is not installed, or crashes, denies. Without a policy the
floor decides, and a dot-policy that is there and fails denies too; without
dot-policy nothing is enforced, on purpose. -/
theorem hook_fails_closed (runs floor : Answer) :
    (hook false runs floor = .allow → runs = .said .allow) ∧
      (hook true runs floor = .allow → floor = .said .allow ∨ floor = .notInstalled) := by
  cases runs <;> cases floor <;> simp [hook]

/-! ## The gateway and the budget -/

/-- `DecideRequest`; a limit of 0 is none. -/
def request (models : List String) (limit : Nat) (model : String) (tokens : Nat) : Bool :=
  (models = [] || any false models model) && (limit = 0 || tokens ≤ limit)

/-- **No request over the limit passes**, nor one for a model not listed. -/
theorem request_is_within_limits (models : List String) (limit tokens : Nat) (model : String)
    (h : request models limit model tokens = true) :
    (limit ≠ 0 → tokens ≤ limit) ∧ (models ≠ [] → any false models model = true) := by
  simp only [request, Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq] at h
  exact ⟨fun hl => h.2.resolve_left hl, fun hm => h.1.resolve_left hm⟩

inductive Prompt | pass | warn | block
  deriving DecidableEq, Repr

/-- `DecideBudget`, in cents; `spent` is `none` when it cannot be read. -/
def budget (daily session : Nat) (spent : Option (Nat × Nat)) : Prompt :=
  if daily = 0 ∧ session = 0 then .pass else
  match spent with
  | none => .block
  | some (today, now) =>
    if (0 < daily ∧ daily ≤ today) ∨ (0 < session ∧ session ≤ now) then .block
    else if (0 < daily ∧ 4 * daily ≤ 5 * today) ∨ (0 < session ∧ 4 * session ≤ 5 * now) then .warn
    else .pass

/-- **A spent budget blocks**, and so does one whose spend is not known. -/
theorem spent_budget_blocks (daily session : Nat) :
    (∀ today now, 0 < daily → daily ≤ today → budget daily session (some (today, now)) = .block) ∧
    (∀ today now, 0 < session → session ≤ now → budget daily session (some (today, now)) = .block) ∧
    (0 < daily + session → budget daily session none = .block) := by
  refine ⟨fun t n h1 h2 => ?_, fun t n h1 h2 => ?_, fun h => ?_⟩ <;> unfold budget
  · rw [ite_eq_right (by omega)]; simp [h1, h2]
  · rw [ite_eq_right (by omega)]; simp [h1, h2]
  · rw [ite_eq_right (by omega)]

/-- Spending more never turns a block into anything else. -/
theorem budget_is_monotone (daily session t n t' n' : Nat) (ht : t ≤ t') (hn : n ≤ n')
    (h : budget daily session (some (t, n)) = .block) : budget daily session (some (t', n')) = .block := by
  unfold budget at h ⊢
  split at h
  · cases h
  · next h0 =>
    simp only [h0, ite_false] at h ⊢
    split at h
    · next hb => rw [ite_eq_left (by omega)]
    · split at h <;> cases h

end Dotfiles.Policy
