/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# The agent sandbox

`lib/dot/agent-sandbox.sh`: when an agent runs in it, what the mounts of
the Linux one leave it, and which variables it does not get. bubblewrap and
the kernel do the hiding; what is proved is what they are asked for.
-/

namespace Dotfiles.Sandbox

/-! ## Whether there is one -/

inductive Asked
  | nothing
  | on
  | off
  deriving DecidableEq, Repr

/-- `DOT_AGENT_SANDBOX`, or what `dot agent mode set` kept; empty when neither
says anything. -/
def settingOn (value : String) : Bool := !["off", "0"].contains value

/-- **The sandbox is on unless somebody turned it off.** -/
theorem on_unless_turned_off (value : String) (h : settingOn value = false) :
    value = "off" ∨ value = "0" := by
  simp [settingOn] at h
  by_cases a : value = "off"
  · exact .inl a
  · exact .inr (h a)

inductive Start
  /-- the agent runs with no sandbox -/
  | plain
  /-- it runs in one; `true` with the network -/
  | boxed (net : Bool)
  /-- it does not run -/
  | refused
  deriving DecidableEq, Repr

/-- `dot_sandbox_prepare`. `net` is off with `--no-network`; `works` says
whether the sandbox starts here. -/
def prepare (asked : Asked) (net setting works : Bool) : Start :=
  let want := match asked with
    | .on => true
    | .off => false
    | .nothing => !net || setting
  if want then (if works then .boxed net else .refused)
  else if net then .plain else .refused

/-- **An agent runs unconfined only when nothing asked for the sandbox**:
not an option, not the setting; or when `--no-sandbox` said so. A sandbox
that does not work is no reason. -/
theorem never_silently_unconfined (asked : Asked) (net setting works : Bool)
    (h : prepare asked net setting works = .plain) :
    net = true ∧ (asked = .off ∨ asked = .nothing ∧ setting = false) := by
  revert h; cases asked <;> cases net <;> cases setting <;> cases works <;> decide

/-- **`--no-network` never leaves the network open.** -/
theorem no_network_means_none (asked : Asked) (setting works : Bool) :
    prepare asked false setting works = .boxed false ∨
    prepare asked false setting works = .refused := by
  cases asked <;> cases setting <;> cases works <;> decide

/-! ## What the mounts leave -/

abbrev Path := List String

inductive Access
  | write
  | read
  | none
  deriving DecidableEq, Repr

abbrev Mount := Path × Access

/-- A mount covers its path and all below; the last that does decides. -/
def access (mounts : List Mount) (p : Path) : Access :=
  mounts.foldl (fun a m => if m.1.isPrefixOf p then m.2 else a) .read

def covers (paths : List Path) (p : Path) : Bool := paths.any fun q => q.isPrefixOf p

theorem covers_iff (paths : List Path) (p : Path) :
    covers paths p = true ↔ ∃ q ∈ paths, q <+: p := by
  simp [covers]

/-- `_sbx_bwrap_paths`: what may be written, then what is protected, then
what is hidden. Everything else is mounted read-only first. -/
def plan (write protect hide : List Path) : List Mount :=
  write.map (·, .write) ++ protect.map (·, .read) ++ hide.map (·, .none)

theorem fold_same (paths : List Path) (a start : Access) (p : Path) :
    (paths.map (·, a)).foldl (fun a m => if m.1.isPrefixOf p then m.2 else a) start =
      if covers paths p then a else start := by
  induction paths generalizing start with
  | nil => rfl
  | cons q qs ih =>
    have e : covers (q :: qs) p = (q.isPrefixOf p || covers qs p) := rfl
    simp only [List.map_cons, List.foldl_cons, ih, e]
    by_cases h : q.isPrefixOf p = true <;> by_cases g : covers qs p = true <;> simp [h, g]

/-- The three lists, in one line. -/
theorem access_plan (write protect hide : List Path) (p : Path) :
    access (plan write protect hide) p =
      if covers hide p then .none
      else if covers protect p then .read
      else if covers write p then .write else .read := by
  simp only [access, plan, List.foldl_append, fold_same]

/-- **A hidden path is hidden**, with all below it, whatever else is said. -/
theorem hidden_is_hidden (write protect hide : List Path) (q p : Path)
    (h : q ∈ hide) (b : q <+: p) : access (plan write protect hide) p = .none := by
  rw [access_plan, (covers_iff hide p).mpr ⟨q, h, b⟩]; rfl

/-- **A protected path is never writable**, though its folder is. -/
theorem protected_is_not_writable (write protect hide : List Path) (q p : Path)
    (h : q ∈ protect) (b : q <+: p) : access (plan write protect hide) p ≠ .write := by
  rw [access_plan, (covers_iff protect p).mpr ⟨q, h, b⟩]
  cases covers hide p <;> simp

/-- **Nothing outside the plan's folders can be written.** -/
theorem only_the_plan_is_writable (write protect hide : List Path) (p : Path)
    (h : access (plan write protect hide) p = .write) : ∃ q ∈ write, q <+: p := by
  rw [access_plan] at h
  apply (covers_iff write p).mp
  cases w : covers write p
  · rw [w] at h; revert h; cases covers hide p <;> cases covers protect p <;> simp
  · rfl

/-- `_sbx_workspace`: whether the agent may write to the folder it starts in. -/
def workspaceOk (home ws : Path) : Bool := !ws.isPrefixOf home

/-- **The workspace never makes the home directory writable.** -/
theorem workspace_never_opens_home (home ws : Path) (h : workspaceOk home ws = true) :
    access (plan [ws] [] []) home = .read := by
  rw [access_plan]; simp [workspaceOk] at h; simp [covers, h]

/-! ## Which variables the agent does not get -/

def holds (word : List Char) : List Char → Bool
  | [] => word.isEmpty
  | c :: cs => word.isPrefixOf (c :: cs) || holds word cs

/-- `_sbx_secret`, by the name alone. -/
def secretName (name : String) : Bool :=
  let n := name.toList
  let ends (w : String) := w.toList.isSuffixOf n
  !(ends "_proxy" || ends "_PROXY") &&
  (ends "TOKEN" || ends "_KEY" || ends "_PAT" || "AWS_".toList.isPrefixOf n ||
    ["_TOKEN_", "SECRET", "PASSW", "PASSPHRASE", "CREDENTIAL", "APIKEY"].any (fun w => holds w.toList n) ||
    ["DIRENV_DIFF", "__MISE_DIFF"].contains name)

/-- `_sbx_env`: which variables stay. `own` are the agent's own keys. -/
def stays (own : List String) (name : String) : Bool := own.contains name || !secretName name

/-- **A variable named as a secret reaches only the agent it belongs to.** -/
theorem secret_reaches_only_its_agent (own : List String) (name : String)
    (h : secretName name = true) (s : stays own name = true) : name ∈ own := by
  simpa [stays, h] using s

end Dotfiles.Sandbox
