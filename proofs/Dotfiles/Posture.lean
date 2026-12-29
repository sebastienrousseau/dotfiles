/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# What a machine says of itself, and who believes it

`plugins/fleet/libexec/posture.sh`: the controls of `dot fleet posture
show`, and what `verify` takes from another machine. ssh-keygen says whether
a signature is right, and whose; that is taken from it.
-/

namespace Dotfiles.Posture

inductive Status
  | pass
  | fail
  | unknown
  deriving DecidableEq, Repr

/-- The control `doctor`: passed and failed checks, or no answer. -/
def health : Option (Nat × Nat) → Status
  | none => .unknown
  | some (passed, failures) =>
    if failures = 0 ∧ 0 < passed then .pass else if 0 < failures then .fail else .unknown

/-- The control `ai_policy`, where an agent is installed (with none it
passes: there is nothing to restrict): is there a policy file, and what does
`dot ai policy check` say (none when dot-policy is not built). -/
def policy (file : Bool) (valid : Option Bool) : Status :=
  if !file then .fail else match valid with
    | some true => .pass
    | some false => .fail
    | none => .unknown

/-- **No answer is never a pass.** -/
theorem silence_is_no_pass : health none = .unknown ∧ (∀ f, health (some (0, f)) ≠ .pass) ∧
    (∀ file, policy file none ≠ .pass) := by
  refine ⟨rfl, fun f => ?_, fun file => by cases file <;> decide⟩
  unfold health; by_cases h : 0 < f <;> simp [h]

/-! ## Taking another machine's word -/

def names : List String :=
  ["doctor", "drift", "commit_signing", "agent_pins", "agent_hooks", "ai_policy"]

/-- `POSTURE_CHECKED`: the six controls this version knows, whatever the
report holds. A status that is none of the three reads as unknown. -/
def checked (report : List (String × String)) : List (String × Status) :=
  names.map fun n => (n, match report.lookup n with
    | some "pass" => .pass
    | some "fail" => .fail
    | _ => .unknown)

/-- `posture_all_pass`, which is exit 0. -/
def allPass (report : List (String × String)) : Bool := (checked report).all (·.2 = .pass)

/-- **A report passes only if it says pass of every control**: leaving one
out, or adding others, does not help. -/
theorem a_control_left_out_is_no_pass (report : List (String × String))
    (h : allPass report = true) : ∀ n ∈ names, report.lookup n = some "pass" := by
  intro n hn
  simp only [allPass, checked, List.all_map, List.all_eq_true, Function.comp, decide_eq_true_eq] at h
  have := h n hn
  revert this
  split <;> simp_all

/-- What `verify` finds of a file. `age` is none without a date. -/
structure File where
  shape : Bool
  signersFile : Bool
  matches_ : Bool
  trusted : Bool
  age : Option Int
  deriving Repr

/-- `posture_judge`. -/
def verified (f : File) (maxAge : Int) : Bool :=
  f.shape && f.signersFile && f.matches_ && f.trusted &&
    match f.age with
    | none => false
    | some a => !(a < -300) && !(maxAge < a)

/-- **Only a fresh report, signed by a trusted key, is believed.** -/
theorem believed_means_signed_and_fresh (f : File) (maxAge : Int) (h : verified f maxAge = true) :
    f.signersFile = true ∧ f.matches_ = true ∧ f.trusted = true ∧
      ∃ a, f.age = some a ∧ -300 ≤ a ∧ a ≤ maxAge := by
  obtain ⟨_, _, _, _, age⟩ := f
  cases age <;> simp_all [verified]

end Dotfiles.Posture
