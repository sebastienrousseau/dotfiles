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
not a shell parser; that it refuses a part with more than a hundred possible
starts; where the links on a path lead, which is a list of names here
(`Call.paths`); and the system guard (`system.go`) is `guard` here, a yes
or no from outside.
-/

namespace Dotfiles.Policy
open Glob

structure Rules where
  tools : List String := []
  toolsDeny : List String := []
  pathsAllow : List String := []
  pathsDeny : List String := []
  /-- Those of `pathsDeny` written with `{cwd}`. -/
  pathsDenyHere : List String := []
  hostsAllow : List String := []
  hostsDeny : List String := []
  commandsAllow : List String := []
  commandsDeny : List String := []

/-- One command line: the whole, the parts between the separators, and what
the line reads like tidied, at each command that a part may start and at each
setting before one. -/
structure Line where
  whole : String
  parts : List String := []
  runs : List String := []

/-- A search: each name of the folder it starts from, and whether that lies
in the session's; the path it asks for there, by each name; and whether it leaves the
session's folder by a pattern of its own. -/
structure Search where
  folders : List (String × Bool)
  asked : List String := []
  outside : Bool := false

/-- A tool call: its name and class, whether a field it is judged by is no
text, each name of each path it touches, its searches, the command lines in
it, whatever the tool, and the hosts. -/
structure Call where
  tool : String
  kind : String
  misfit : Bool := false
  paths : List (List String) := []
  searches : List Search := []
  lines : List Line := []
  hosts : List String := []

def any (slash : Bool) (patterns : List String) (s : String) : Bool := patterns.any (glob slash · s)

def anyFold (patterns : List String) (s : String) : Bool := patterns.any (globFold · s)
def anyDeny (patterns : List String) (s : String) : Bool := patterns.any (globDeny · s)

/-- Whether a list denies `s`: its deny list names it, or it has an allow
list that does not. -/
def refuses (slash : Bool) (allow deny : List String) (s : String) : Bool :=
  any slash deny s || (allow ≠ [] && !any slash allow s)

inductive Verdict
  | allow
  | toolDenied | toolNotAllowed
  | misfit
  | pathDenied | pathOutside | searchDenied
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

/-- `decidePath`: one denied name denies, in any letter case; an allow list
must have every name. -/
def decidePath (r : Rules) (names : List String) : Verdict :=
  if names.any (anyFold r.pathsDeny) then .pathDenied
  else if r.pathsAllow ≠ [] && names.any (!any true r.pathsAllow ·) then .pathOutside else .allow

/-- `above`: what the pattern names lies below the folder, name by name. A
`**` on the way, or next, says nothing of where. -/
def above (folder pattern : String) : Bool :=
  let names := (Segments.names [] folder.toList).filter (· ≠ [])
  let parts := Segments.names [] (pattern.toList.drop 1)
  pattern.toList.head? = some '/' && decide (names.length < parts.length) &&
    (parts.take (names.length + 1)).all (fun p => tokens p |>.all (· ≠ .any)) &&
    (names.zip parts).all fun (n, p) => globFold (String.ofList p) (String.ofList n)

/-- `reaches`: a pattern written with `{cwd}` stops no search in there. -/
def reaches (r : Rules) (folder : String × Bool) : Bool :=
  r.pathsDeny.any fun p => !(folder.2 && r.pathsDenyHere.contains p) && above folder.1 p

/-- `decideSearch` -/
def decideSearch (r : Rules) (s : Search) : Verdict :=
  if s.asked.any (anyFold r.pathsDeny) then .pathDenied
  else if s.outside && decidePath r (s.folders.map (·.1)) ≠ .allow then decidePath r (s.folders.map (·.1))
  else if s.folders.any (reaches r) then .searchDenied else .allow

/-- `decideCommand` -/
def decideCommand (r : Rules) (l : Line) : Verdict :=
  if (l.whole :: (l.parts ++ l.runs)).any (anyDeny r.commandsDeny) then .commandDenied
  else if r.commandsAllow ≠ [] && l.parts.any (!any false r.commandsAllow ·) then .commandNotAllowed
  else .allow

/-- `Decide` -/
def decide_ (r : Rules) (c : Call) (guard : Bool) : Verdict :=
  first ([decideTool r c, if c.misfit then .misfit else .allow] ++ c.paths.map (decidePath r) ++
    c.searches.map (decideSearch r) ++ c.lines.map (decideCommand r) ++ [if guard then .system else .allow] ++
    c.hosts.map (decideOne r.hostsAllow r.hostsDeny .hostDenied .hostNotAllowed))

/-! ## The names of a path -/

/-- `procRe`, on names backwards: the root or the folder of a process. -/
def ofProcess (names : List Segments.Word) : Bool :=
  let process := fun w => w = "self".toList || w = "thread-self".toList || (w ≠ [] && w.all Char.isDigit)
  let link := fun w => w = "root".toList || w = "cwd".toList
  match names with
  | [w, p, proc] => link w && process p && proc = "proc".toList
  | [w, t, task, p, proc] =>
    link w && t ≠ [] && t.all Char.isDigit && task = "task".toList && process p && proc = "proc".toList
  | _ => false

/-- One name further, both backwards. `cwd` is given to follow a process. -/
def enter (cwd : Option (List Segments.Word)) (at_ : List Segments.Word) (w : Segments.Word) : List Segments.Word :=
  if w = [] || w = ['.'] then at_ else if w = "..".toList then at_.drop 1
  else match cwd with
    | none => w :: at_
    | some cwd => if ofProcess (w :: at_) then (if w = "root".toList then [] else cwd) else w :: at_

/-- `Env.names`, on a disk without links of its own: the path as written, as
a tool reads it, and where that leads. -/
def pathNames (home cwd written : String) : List String :=
  let parts := fun (l : List Char) => Segments.names [] l
  let from_ := fun (l : List Char) => if l.head? = some '/' then [] else ((parts cwd.toList).filter (· ≠ [])).reverse
  let text := fun (at_ : List Segments.Word) => String.ofList ('/' :: ['/'].intercalate at_.reverse)
  let read := match Segments.trim written.toList with
    | ['~'] => home.toList
    | '~' :: '/' :: l => home.toList ++ '/' :: l
    | l => l
  [text ((parts written.toList).foldl (enter none) (from_ written.toList)),
   text ((parts read).foldl (enter none) (from_ read)), text ((parts read).foldl (enter (some (from_ []))) (from_ read))]

theorem first_allow (l : List Verdict) : first l = .allow ↔ ∀ v ∈ l, v = .allow := by
  unfold first
  cases h : l.find? (· ≠ .allow) with
  | none => simpa using h
  | some v =>
    have := List.find?_some h
    have hv := List.mem_of_find?_eq_some h
    simp only [ne_eq, decide_not, Bool.not_eq_true', decide_eq_false_iff_not] at this
    exact ⟨fun e => absurd (by simpa using e) this, fun e => absurd (e v hv) this⟩

/-- **What it takes to be allowed**: the tool, every path by each of its
names, every search, every part of every command and every host, each on its
own, and no field that cannot be read. -/
theorem allowed_iff (r : Rules) (c : Call) (guard : Bool) : decide_ r c guard = .allow ↔
    decideTool r c = .allow ∧ c.misfit = false ∧ (∀ p ∈ c.paths, decidePath r p = .allow) ∧
      (∀ s ∈ c.searches, decideSearch r s = .allow) ∧ (∀ l ∈ c.lines, decideCommand r l = .allow) ∧
      guard = false ∧ ∀ h ∈ c.hosts, refuses true r.hostsAllow r.hostsDeny h = false := by
  have one : ∀ h, decideOne r.hostsAllow r.hostsDeny .hostDenied .hostNotAllowed h = .allow ↔
      refuses true r.hostsAllow r.hostsDeny h = false := by
    intro h
    unfold decideOne refuses
    cases any true r.hostsDeny h <;> cases hc : (decide (r.hostsAllow ≠ []) && !any true r.hostsAllow h) <;> simp
  rw [decide_, first_allow]
  simp only [List.mem_append, List.mem_map, List.mem_cons, List.not_mem_nil, or_false]
  constructor
  · intro h
    refine ⟨h _ (.inl (.inl (.inl (.inl (.inl (.inl rfl)))))), ?_, fun p hp => h _ (.inl (.inl (.inl (.inl (.inr ⟨p, hp, rfl⟩))))),
      fun s hs => h _ (.inl (.inl (.inl (.inr ⟨s, hs, rfl⟩)))), fun l hl => h _ (.inl (.inl (.inr ⟨l, hl, rfl⟩))), ?_,
      fun x hx => (one x).mp (h _ (.inr ⟨x, hx, rfl⟩))⟩
    · have := h _ (.inl (.inl (.inl (.inl (.inl (.inr rfl))))))
      cases hm : c.misfit
      · rfl
      · rw [hm] at this; cases this
    · have := h _ (.inl (.inr rfl))
      cases guard
      · rfl
      · cases this
  · rintro ⟨h1, h2, h3, h4, h5, h6, h7⟩ v
      (((((( rfl | rfl) | ⟨p, hp, rfl⟩) | ⟨s, hs, rfl⟩) | ⟨l, hl, rfl⟩) | rfl) | ⟨x, hx, rfl⟩)
    · exact h1
    · rw [h2]; rfl
    · exact h3 p hp
    · exact h4 s hs
    · exact h5 l hl
    · rw [h6]; rfl
    · exact (one x).mpr (h7 x hx)

/-- **Deny wins**: what one deny pattern names is refused, whatever the allow
lists say, for a tool, any name of a path, a host, a whole command, any one
part of it and any command a part may start. -/
theorem deny_wins (r : Rules) (c : Call) (guard : Bool)
    (h : any true r.toolsDeny c.kind = true ∨ any true r.toolsDeny c.tool = true ∨
      (∃ names ∈ c.paths, ∃ p ∈ names, anyFold r.pathsDeny p = true) ∨
      (∃ x ∈ c.hosts, any true r.hostsDeny x = true) ∨
      ∃ l ∈ c.lines, ∃ s ∈ l.whole :: (l.parts ++ l.runs), anyDeny r.commandsDeny s = true) :
    decide_ r c guard ≠ .allow := by
  intro ha
  obtain ⟨h1, _, h3, _, h5, _, h7⟩ := (allowed_iff r c guard).mp ha
  rcases h with h | h | ⟨names, hn, p, hp, h⟩ | ⟨x, hx, h⟩ | ⟨l, hl, s, hs, h⟩
  · simp [decideTool, h] at h1
  · simp [decideTool, h] at h1
  · have he : names.any (anyFold r.pathsDeny) = true := List.any_eq_true.mpr ⟨p, hp, h⟩
    have := h3 names hn
    simp only [decidePath, he, ite_true] at this
    cases this
  · have := h7 x hx; simp [refuses, h] at this
  · have he : (l.whole :: (l.parts ++ l.runs)).any (anyDeny r.commandsDeny) = true := List.any_eq_true.mpr ⟨s, hs, h⟩
    have := h5 l hl
    simp only [decideCommand, he, ite_true] at this
    cases this

/-- **A search that starts above a denied path is refused**, by any name of
the folder it starts from, but for a path written with `{cwd}` when it starts
in there. -/
theorem no_search_starts_above_a_denied_path (r : Rules) (c : Call) (guard : Bool) (s : Search) (hs : s ∈ c.searches)
    (folder : String × Bool) (hf : folder ∈ s.folders) (h : reaches r folder = true) : decide_ r c guard ≠ .allow := by
  intro ha
  have := ((allowed_iff r c guard).mp ha).2.2.2.1 s hs
  have he : s.folders.any (reaches r) = true := List.any_eq_true.mpr ⟨folder, hf, h⟩
  simp only [decideSearch, he, ite_true] at this
  repeat' split at this
  all_goals first | cases this | simp_all

/-- **A call with a field that is no text is refused.** -/
theorem what_cannot_be_read_is_refused (r : Rules) (c : Call) (guard : Bool) (h : c.misfit = true) :
    decide_ r c guard ≠ .allow := by
  intro ha
  have := ((allowed_iff r c guard).mp ha).2.1
  rw [h] at this; cases this

/-- **A tool that no pattern names is refused**, so a mode with no `tools`
allows nothing. -/
theorem no_tool_by_default (r : Rules) (c : Call) (guard : Bool) (h : r.tools = []) :
    decide_ r c guard ≠ .allow := by
  intro ha
  have := ((allowed_iff r c guard).mp ha).1
  simp only [decideTool, h, any, List.any_nil, Bool.or_self, Bool.false_eq_true, ite_false] at this
  split at this <;> cases this

/-- **A part that no pattern allows is refused**, when the mode lists the
commands it allows, whatever tool runs it. -/
theorem every_part_must_be_allowed (r : Rules) (c : Call) (guard : Bool) (l : Line) (s : String)
    (hw : l ∈ c.lines) (hs : s ∈ l.parts) (hl : r.commandsAllow ≠ [])
    (h : any false r.commandsAllow s = false) : decide_ r c guard ≠ .allow := by
  intro ha
  have := ((allowed_iff r c guard).mp ha).2.2.2.2.1 l hw
  have hp : l.parts.any (!any false r.commandsAllow ·) = true := List.any_eq_true.mpr ⟨s, hs, by simp [h]⟩
  simp only [decideCommand, hp, ne_eq, hl, not_false_eq_true, decide_true, Bool.and_self, ite_true] at this
  split at this <;> cases this

/-- The command line `line`, as `Decide` takes it apart. -/
def lineOf (line : String) : Line := { whole := line, parts := Segments.parts line, runs := Segments.runs line }

/-- The call of a tool with the shell command `line`. -/
def shell (tool line : String) : Call := { tool, kind := "shell", lines := [lineOf line] }

open Segments in
/-- **A denied command is refused wherever it starts, whatever tool runs it**:
in any reading of the line, after any separator, inside `$( )`, `<( )`,
backquotes, a subshell, an `if` or a loop, and behind `sudo`, `env`,
`command`, `xargs` or `bash -c` with their options, whatever else the line
does and whatever the allow lists say. -/
theorem a_denied_command_is_refused_wherever_it_starts (r : Rules) (guard : Bool) (c : Call) (line : String)
    (hc : lineOf line ∈ c.lines) (reading x sep y : List Char) (before : List Word) (cmd : Word) (args : List Word)
    (hr : reading ∈ readings line.toList) (hl : reading = x ++ (sep ++ y)) (hs : sep ∈ separators) (hw : whole y = true)
    (hy : fields [] (tidy y) = before ++ cmd :: args) (h : Before before)
    (hn : opens cmd = false) (ha : assigns cmd = false) (ho : option cmd = false)
    (hd : ∃ form ∈ forms (cmd :: args), anyDeny r.commandsDeny (text form) = true) :
    decide_ r c guard ≠ .allow := by
  obtain ⟨form, hf, hd⟩ := hd
  have := a_command_is_seen_wherever_it_starts line.toList reading sep x y before cmd args hr hl hs hw hy h hn ha ho form hf
  exact deny_wins r c guard (.inr (.inr (.inr (.inr ⟨lineOf line, hc, text form,
    List.mem_cons_of_mem _ (List.mem_append_right _ (List.mem_map_of_mem (List.mem_append_left _ this))), hd⟩))))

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
  ⟨o.tools.getD r.tools, o.toolsDeny.getD r.toolsDeny, o.pathsAllow.getD r.pathsAllow, o.pathsDeny.getD r.pathsDeny, r.pathsDenyHere,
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

/-- `DecideBudget`, in cents; `spent` is `none` when it cannot be read, and
`unpriced` how many tokens in it have no known price, so are not in it. -/
def budget (daily session : Nat) (spent : Option (Nat × Nat)) (unpriced : Nat := 0) : Prompt :=
  if daily = 0 ∧ session = 0 then .pass else
  match spent with
  | none => .block
  | some (today, now) =>
    if (0 < daily ∧ daily ≤ today) ∨ (0 < session ∧ session ≤ now) then .block
    else if (0 < daily ∧ 4 * daily ≤ 5 * today) ∨ (0 < session ∧ 4 * session ≤ 5 * now) ∨ 0 < unpriced then .warn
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

/-- **What has no price is said, and blocks nothing by itself.** -/
theorem unpriced_tokens_are_said_and_block_nothing (daily session today now unpriced : Nat)
    (hb : 0 < daily + session) (hu : 0 < unpriced) :
    budget daily session (some (today, now)) unpriced ≠ .pass ∧
      (budget daily session (some (today, now)) unpriced = .block ↔ budget daily session (some (today, now)) = .block) := by
  have h0 : ¬(daily = 0 ∧ session = 0) := by omega
  unfold budget
  rw [ite_eq_right h0, ite_eq_right h0]
  simp only
  split
  · simp
  · rw [ite_eq_left (.inr (.inr hu))]
    refine ⟨by simp, ?_⟩
    split <;> simp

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
