/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What an apply may say it has set

`plugins/security/libexec/confirm.sh` for `dot security firewall|telemetry|dns|lock|usb
apply`, and `plugins/system/libexec/tuning/linux.sh` for `dot system settings apply`. A
change of the system is a list of commands; what each one did is a hypothesis,
and so is what the machine answers when it is asked afterwards.
-/

namespace Dotfiles.Protect

/-- What `security_read` answers. -/
inductive Seen | on | off | unknown
deriving DecidableEq, Repr

inductive Says
  /-- nothing was changed: a dry run, or it was not asked for -/
  | nothing
  | set | notSet | unconfirmed
deriving DecidableEq, Repr

/-- The commands that are run: up to and with the first that fails and may
not. A command that may fail is one whose service need not be there. -/
def run : List (Bool × Bool) → List Bool
  | [] => []
  | (worked, mayFail) :: rest => if worked || mayFail then worked :: run rest else [worked]

structure Result where
  commands : List Bool
  says : Says
  ok : Bool
deriving DecidableEq, Repr

/-- `security_confirm`: what is said, by what was read back; `failed` is
whether a command failed. -/
def confirm (failed : Bool) : Seen → Says × Bool
  | .on => (.set, true)
  | .off => (.notSet, false)
  | .unknown => if failed then (.notSet, false) else (.unconfirmed, true)

/-- One apply: `agreed` is `DOTFILES_<NAME>=1`. -/
def apply (dry agreed : Bool) (commands : List (Bool × Bool)) (seen : Seen) : Result :=
  if dry then ⟨[], .nothing, true⟩
  else if !agreed then ⟨[], .nothing, false⟩
  else
    let done := run commands
    if done.length < commands.length || (commands.getLast?.any fun c => !c.1 && !c.2) then ⟨done, .notSet, false⟩
    else let (says, ok) := confirm (done.contains false) seen; ⟨done, says, ok⟩

/-- **Nothing is changed unasked:** not in a dry run, and not without the
variable that asks for it. -/
theorem nothing_is_changed_unasked (dry agreed : Bool) (commands : List (Bool × Bool)) (seen : Seen)
    (h : dry = true ∨ agreed = false) : (apply dry agreed commands seen).commands = [] := by
  unfold apply
  rcases h with h | h <;> cases dry <;> simp_all

/-- **It says "set" only of what it read back as set.** -/
theorem set_was_read_back (dry agreed : Bool) (commands : List (Bool × Bool)) (seen : Seen)
    (h : (apply dry agreed commands seen).says = .set) : seen = .on ∧ dry = false ∧ agreed = true := by
  unfold apply at h
  cases dry <;> cases agreed <;> simp at h
  split at h
  · cases h
  · cases seen <;> simp [confirm] at h ⊢
    split at h <;> cases h

/-- **It succeeds only when nothing says otherwise:** the machine did not
answer that it is off, and if it could not be asked, each command worked. -/
theorem success_is_no_guess (agreed : Bool) (commands : List (Bool × Bool)) (seen : Seen)
    (h : (apply false agreed commands seen).ok = true) :
    seen ≠ .off ∧ (seen = .unknown → false ∉ run commands) := by
  unfold apply at h
  cases agreed <;> simp at h
  split at h
  · cases h
  · cases seen <;> simp [confirm] at h ⊢
    split at h
    · cases h
    · assumption

/-- **A step is taken only when those before it worked:** the firewall is not
switched on before OpenSSH may pass, and nobody is locked out. -/
theorem no_step_on_a_failure (before : List (Bool × Bool)) (step : Bool × Bool) (after : List (Bool × Bool))
    (h : before.length < (run (before ++ step :: after)).length) : ∀ c ∈ before, c.1 = true ∨ c.2 = true := by
  induction before with
  | nil => simp
  | cons c before ih =>
    obtain ⟨worked, mayFail⟩ := c
    simp only [List.cons_append, run] at h
    split at h
    · rename_i w
      simp only [List.length_cons, Nat.add_lt_add_iff_right] at h
      intro d hd
      rcases List.mem_cons.mp hd with rfl | hd
      · simpa using w
      · exact ih h d hd
    · simp at h

/-! ## An apply can make its own check pass -/

inductive State | absent | good | bad
deriving DecidableEq, Repr

/-- Something the check reads: a service, or a line in a file. -/
structure Part where
  name : String
  state : State
  /-- dot has a command for it; for the rest it says what to do by hand -/
  dot : Bool
  /-- it is switched also when it is as the check wants it -/
  again : Bool
deriving DecidableEq, Repr

/-- `stop_reporter`, `stop_participating` and `load_rules`: whether its command is run. What is
not on this machine is left out, so that its failure cannot count. -/
def Part.asked (p : Part) : Bool :=
  p.dot && match p.state with
    | .absent => false
    | .good => p.again
    | .bad => true

/-- The part after the apply; `works` is whether the commands work. -/
def Part.after (works : Bool) (p : Part) : Part :=
  if p.asked && works then { p with state := .good } else p

/-- What `security_read` makes of the parts. -/
def passes (parts : List Part) : Bool := parts.all (·.state != .bad)

/-- Whether it says what is left to do by hand. -/
def byHand (works : Bool) (parts : List Part) : Bool :=
  (parts.map (Part.after works)).any fun p => !p.dot && p.state == .bad

/-- **An apply is no dead end:** when its commands work, its check passes, or
it says what is left for you. -/
theorem no_dead_end (parts : List Part) :
    passes (parts.map (Part.after true)) = true ∨ byHand true parts = true := by
  by_cases h : byHand true parts = true
  · exact .inr h
  · left
    simp only [byHand, passes, List.any_map, List.any_eq_true, List.all_map, List.all_eq_true, not_exists] at h ⊢
    intro p hp
    have := h p
    obtain ⟨name, state, dot, again⟩ := p
    cases state <;> cases dot <;> cases again <;> simp_all [Part.after, Part.asked]

/-- **What dot can do, it does:** when it has a command for each part, as for
the reporters and the firewall, and they work, the check passes, and there is
nothing left for you. -/
theorem dot_does_what_it_can (parts : List Part) (h : ∀ p ∈ parts, p.dot = true) :
    passes (parts.map (Part.after true)) = true := by
  rcases no_dead_end parts with pass | hand
  · exact pass
  · simp only [byHand, List.any_map, List.any_eq_true] at hand
    obtain ⟨p, hp, bad⟩ := hand
    have := h p hp
    obtain ⟨name, state, dot, again⟩ := p
    cases state <;> cases again <;> simp_all [Part.after, Part.asked]

/-- **It sends you to do something only when that is what is missing.** -/
theorem by_hand_is_needed (works : Bool) (parts : List Part) (h : byHand works parts = true) :
    passes (parts.map (Part.after works)) = false := by
  simp only [byHand, List.any_eq_true] at h
  obtain ⟨p, hp, bad⟩ := h
  rw [Bool.eq_false_iff]
  intro all
  simp only [passes, List.all_eq_true] at all
  have := all p hp
  simp_all

/-- **What is not here is not asked for,** so it cannot fail. -/
theorem the_absent_is_left_out (p : Part) (h : p.state = .absent) : p.asked = false := by
  simp [Part.asked, h]

/-! ## The resolver -/

/-- The file with the setting after `dot security dns apply`: systemd-resolved
is started again with it, and when it does not start the file goes. -/
def resolver (written started : Bool) : Bool := written && started

/-- **The machine is not left without names:** a setting stays only when the
resolver started with it. -/
theorem no_setting_that_does_not_start (written started : Bool) (h : resolver written started = true) :
    started = true := by
  simp only [resolver, Bool.and_eq_true] at h
  exact h.2

/-! ## Settings of the system -/

/-- `apply_settings`: each key and whether it could be set. -/
structure Tuned where
  tried : List String
  failed : List String
deriving DecidableEq, Repr

def tune : List (String × Bool) → Tuned
  | [] => ⟨[], []⟩
  | (key, worked) :: rest =>
    let t := tune rest
    ⟨key :: t.tried, if worked then t.failed else key :: t.failed⟩

def Tuned.complete (t : Tuned) : Bool := t.failed.isEmpty

/-- **Each setting is tried, also after one that failed,** and the failed ones
are named, no more and no less. -/
theorem every_setting_is_tried (settings : List (String × Bool)) :
    (tune settings).tried = settings.map (·.1) ∧
      (tune settings).failed = (settings.filter (!·.2)).map (·.1) := by
  induction settings with
  | nil => simp [tune]
  | cons s rest ih =>
    obtain ⟨key, worked⟩ := s
    cases worked <;> simp [tune, ih.1, ih.2]

/-- **"Complete" means all of them.** -/
theorem complete_is_all (settings : List (String × Bool)) :
    (tune settings).complete = true ↔ ∀ s ∈ settings, s.2 = true := by
  rw [Tuned.complete, (every_setting_is_tried settings).2]
  simp [List.isEmpty_iff, List.filter_eq_nil_iff]

end Dotfiles.Protect
