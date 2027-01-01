/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What the words after `dot ai start` and `dot ai run` ask for

`plugins/ai/libexec/ai/runtime.sh`, `ai-commands.sh` and `ai.sh`: which words
are dot's, which are the agent's, and which are the task. What the sandbox
then does is in `Dotfiles.Sandbox`.
-/

namespace Dotfiles.Starts

def dash (w : String) : Bool := w.toList.head? == some '-'

/-- `_DOT_RT_ROLES`: what an agent can be started as. -/
def roles : List String :=
  ["boss", "human", "orch", "plan", "arch", "ui", "code", "edit", "test", "review", "debug", "perf", "sec", "data",
   "api", "ops", "release", "monitor", "docs", "eval", "search", "shell"]

/-- What the options ask: the sandbox on or off, or nothing; the network. -/
structure Opts where
  name : Option String := none
  role : Option String := none
  cwd : Option String := none
  box : Option Bool := none
  net : Bool := true
deriving DecidableEq, Repr

/-- `_ai_rt_start_opts`: the options before the agent, and the words from it
on; none is a usage error. -/
def opts (o : Opts) : List String → Option (Opts × List String)
  | [] => some (o, [])
  | w :: rest =>
    if w = "--bg" then opts o rest
    else if w = "--sandbox" then opts { o with box := some true } rest
    else if w = "--no-sandbox" then opts { o with box := some false } rest
    else if w = "--no-network" then opts { o with net := false } rest
    else if w = "--name" ∨ w = "--cwd" then
      match rest with
      | [] => none
      | v :: rest =>
        if dash v then none
        else opts (if w = "--name" then { o with name := some v } else { o with cwd := some v }) rest
    else if w = "--role" then
      match rest with
      | [] => none
      | v :: rest => if v ∈ roles then opts { o with role := some v } rest else none
    else if dash w then none
    else some (o, w :: rest)

/-- `cmd_ai_start_bg`: the options, the agent and its task. -/
def background (words : List String) : Option (Opts × String × List String) :=
  match opts {} words with
  | some (o, agent :: task) =>
    if (agent :: task).contains "--sandbox" || (agent :: task).contains "--no-network" then none
    else some (o, agent, task)
  | _ => none

theorem opts_box (words : List String) (o o' : Opts) (rest : List String)
    (h : opts o words = some (o', rest)) (no : "--no-sandbox" ∉ words)
    (asked : o.box = some true ∨ "--sandbox" ∈ words) : o'.box = some true ∨ "--sandbox" ∈ rest := by
  have d : dash "--sandbox" = true := by decide
  have r : "--sandbox" ∉ roles := by decide
  fun_induction opts o words <;> grind

theorem opts_net (words : List String) (o o' : Opts) (rest : List String)
    (h : opts o words = some (o', rest))
    (asked : o.net = false ∨ "--no-network" ∈ words) : o'.net = false ∨ "--no-network" ∈ rest := by
  have d : dash "--no-network" = true := by decide
  have r : "--no-network" ∉ roles := by decide
  fun_induction opts o words <;> simp_all
  all_goals grind

/-- **A sandbox that was asked for is never lost:** wherever `--sandbox` or
`--no-network` stands, the agent starts with it or does not start. It is
never typed to an agent without one. -/
theorem no_sandbox_is_lost (words task : List String) (o : Opts) (agent : String)
    (h : background words = some (o, agent, task)) :
    ("--sandbox" ∈ words → "--no-sandbox" ∉ words → o.box = some true) ∧
      ("--no-network" ∈ words → o.net = false) := by
  unfold background at h
  split at h
  · rename_i o' agent' task' e
    split at h
    · cases h
    · rename_i none
      simp only [Bool.or_eq_true, List.contains_iff_mem, not_or] at none
      cases h
      exact ⟨fun s no => (opts_box _ _ _ _ e no (.inr s)).resolve_right none.1,
        fun n => (opts_net _ _ _ _ e (.inr n)).resolve_right none.2⟩
  · cases h

/-- `_ai_wants_bg`: whether it starts in a terminal of its own. -/
def wantsBg : List String → Bool
  | [] => false
  | w :: rest =>
    if !dash w then false
    else if w = "--bg" then true
    else if w = "--name" ∨ w = "--role" ∨ w = "--cwd" then
      match rest with
      | [] => false
      | _ :: rest => wantsBg rest
    else wantsBg rest

/-- **The task does not decide how the agent starts:** from the agent on, no
word is an option of dot's, whatever it says. -/
theorem the_task_is_only_text (flags : List String) (agent : String) (task other : List String)
    (known : ∀ f ∈ flags, dash f = true ∧ f ≠ "--name" ∧ f ≠ "--role" ∧ f ≠ "--cwd") (h : dash agent = false) :
    wantsBg (flags ++ agent :: task) = wantsBg (flags ++ agent :: other) := by
  induction flags with
  | nil =>
    simp only [List.nil_append]
    unfold wantsBg
    simp [h]
  | cons f flags ih =>
    have k := known f List.mem_cons_self
    have ih := ih fun g hg => known g (List.mem_cons_of_mem _ hg)
    simp only [List.cons_append]
    unfold wantsBg
    simp [k.1, k.2.1, k.2.2.1, k.2.2.2, ih]

/-! ## Once -/

structure Once where
  opts : Opts := {}
  pattern : Option String := none
  prompt : List String := []
deriving DecidableEq, Repr

/-- `_ai_bridge_args`: options may stand anywhere; every other word is the
prompt's, with a blank between them, and an empty one says nothing. -/
def once (r : Once) : List String → Option Once
  | [] => if r.prompt = [] then none else some r
  | w :: rest =>
    if w = "--style" ∨ w = "--pattern" ∨ w = "-p" then
      match rest with
      | [] => none
      | v :: rest => if dash v then none else once { r with pattern := some v } rest
    else if w = "--sandbox" then once { r with opts := { r.opts with box := some true } } rest
    else if w = "--no-sandbox" then once { r with opts := { r.opts with box := some false } } rest
    else if w = "--no-network" then once { r with opts := { r.opts with net := false } } rest
    else if w = "" then once r rest
    else once { r with prompt := r.prompt ++ [w] } rest

/-- `_ai_oneshot`: behind the sandbox options the tool, when the word there is
one, else it is claude and the word begins the prompt. -/
def oneshot (roster : List String) (r : Once) : List String → Option (String × Once)
  | [] => none
  | w :: rest =>
    if w = "--sandbox" then oneshot roster { r with opts := { r.opts with box := some true } } rest
    else if w = "--no-sandbox" then oneshot roster { r with opts := { r.opts with box := some false } } rest
    else if w = "--no-network" then oneshot roster { r with opts := { r.opts with net := false } } rest
    else if roster.contains w then (once r rest).map (w, ·)
    else (once r (w :: rest)).map ("claude", ·)

def option (w : String) : Bool :=
  ["--style", "--pattern", "-p", "--sandbox", "--no-sandbox", "--no-network"].contains w

/-- **The agent gets the whole prompt:** each word that is no option of
dot's, in its order. -/
theorem no_word_of_the_prompt_is_lost (words : List String) (r : Once) (h : ∀ w ∈ words, option w = false)
    (some_ : r.prompt ++ words.filter (· ≠ "") ≠ []) :
    once r words = some { r with prompt := r.prompt ++ words.filter (· ≠ "") } := by
  induction words generalizing r with
  | nil => simp at some_; simp [once, some_]
  | cons w words ih =>
    have o := h w List.mem_cons_self
    simp [option] at o
    have rest := fun v hv => h v (List.mem_cons_of_mem w hv)
    unfold once
    by_cases e : w = ""
    · subst e
      have := ih r rest (by simpa using some_)
      simp at this
      simp [this]
    · have := ih { r with prompt := r.prompt ++ [w] } rest (by simp)
      simp at this
      simp [o, e, this]

theorem once_keeps (words : List String) (r r' : Once) (h : once r words = some r') :
    ((r.opts.box = some true ∨ "--sandbox" ∈ words) → "--no-sandbox" ∉ words → r'.opts.box = some true) ∧
      ((r.opts.net = false ∨ "--no-network" ∈ words) → r'.opts.net = false) := by
  have d : dash "--sandbox" = true := by decide
  have e : dash "--no-network" = true := by decide
  fun_induction once r words <;> simp_all
  all_goals grind

/-- **A sandbox option counts wherever it stands** in the words of a one-shot:
before the agent's name, behind it, and behind the prompt. -/
theorem a_one_shot_keeps_the_sandbox (roster words : List String) (r r' : Once) (agent : String)
    (h : oneshot roster r words = some (agent, r')) :
    ((r.opts.box = some true ∨ "--sandbox" ∈ words) → "--no-sandbox" ∉ words → r'.opts.box = some true) ∧
      ((r.opts.net = false ∨ "--no-network" ∈ words) → r'.opts.net = false) := by
  fun_induction oneshot roster r words
  case case1 => cases h
  case case2 ih => simpa using ih h
  case case3 ih =>
    have := ih h
    exact ⟨fun _ no => absurd List.mem_cons_self no, fun n => this.2 (by simpa using n)⟩
  case case4 ih => simpa using ih h
  case case5 =>
    simp only [Option.map_eq_some_iff] at h
    obtain ⟨o, ho, e⟩ := h
    cases e
    have := once_keeps _ _ _ ho
    grind
  case case6 =>
    simp only [Option.map_eq_some_iff] at h
    obtain ⟨o, ho, e⟩ := h
    cases e
    exact once_keeps _ _ _ ho

/-- **Only an agent dot knows is started:** a first word that is none is part
of the prompt. -/
theorem only_a_known_agent (roster words : List String) (r r' : Once) (agent : String) (c : "claude" ∈ roster)
    (h : oneshot roster r words = some (agent, r')) : agent ∈ roster := by
  fun_induction oneshot roster r words
  case case1 => cases h
  case case2 ih => exact ih h
  case case3 ih => exact ih h
  case case4 ih => exact ih h
  case case5 m =>
    simp only [Option.map_eq_some_iff] at h
    obtain ⟨_, _, e⟩ := h
    cases e
    simpa using m
  case case6 =>
    simp only [Option.map_eq_some_iff] at h
    obtain ⟨_, _, e⟩ := h
    cases e
    exact c

end Dotfiles.Starts
