/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# The log

`lib/dot/log.sh`: how an event becomes one line of JSON, which events are
written, and which records `dot_log_prune` drops.
-/

namespace Dotfiles.Log

/-! ## One event, one line -/

/-- The characters no string of the log holds, but for the three below. -/
def control (c : Char) : Bool := c.toNat < 32 || c.toNat = 127

/-- What `_dot_json_str` writes for one character. -/
def escape : Char → List Char
  | '\\' => ['\\', '\\']
  | '"' => ['\\', '"']
  | '\n' => ['\\', 'n']
  | '\r' => ['\\', 'r']
  | '\t' => ['\\', 't']
  | c => if control c then [] else [c]

/-- `_dot_json_str`. -/
def jsonString (s : List Char) : List Char := '"' :: s.flatMap escape ++ ['"']

/-- What is left of a text: all but the other control characters. -/
def written (s : List Char) : List Char :=
  s.filter fun c => !control c || ['\n', '\r', '\t'].contains c

/-- A JSON reader, in a string: the text, and what follows it. An unescaped
control character is no JSON. -/
def readString : List Char → Option (List Char × List Char)
  | '"' :: cs => some ([], cs)
  | '\\' :: 'n' :: cs => (readString cs).map fun r => ('\n' :: r.1, r.2)
  | '\\' :: 'r' :: cs => (readString cs).map fun r => ('\r' :: r.1, r.2)
  | '\\' :: 't' :: cs => (readString cs).map fun r => ('\t' :: r.1, r.2)
  | '\\' :: '\\' :: cs => (readString cs).map fun r => ('\\' :: r.1, r.2)
  | '\\' :: '"' :: cs => (readString cs).map fun r => ('"' :: r.1, r.2)
  | '\\' :: _ => none
  | c :: cs => if control c then none else (readString cs).map fun r => (c :: r.1, r.2)
  | [] => none

/-- **A JSON reader finds the text in the log as it was given**, less
control characters, and what comes after it, whatever the text holds: no
text can end its string early or start a field of its own. -/
theorem log_reads_back (s after : List Char) :
    readString (s.flatMap escape ++ '"' :: after) = some (written s, after) := by
  induction s with
  | nil => rfl
  | cons c cs ih =>
    rw [List.flatMap_cons, List.append_assoc]
    by_cases h1 : c = '\\'
    · subst h1; simp only [escape, List.cons_append, List.nil_append, readString, ih]; rfl
    by_cases h2 : c = '"'
    · subst h2; simp only [escape, List.cons_append, List.nil_append, readString, ih]; rfl
    by_cases h3 : c = '\n'
    · subst h3; simp only [escape, List.cons_append, List.nil_append, readString, ih]; rfl
    by_cases h4 : c = '\r'
    · subst h4; simp only [escape, List.cons_append, List.nil_append, readString, ih]; rfl
    by_cases h5 : c = '\t'
    · subst h5; simp only [escape, List.cons_append, List.nil_append, readString, ih]; rfl
    have e : escape c = if control c then [] else [c] := by
      rw [escape] <;> assumption
    rw [e]
    by_cases k : control c = true
    · simp [k, ih, written, h3, h4, h5]
    · simp only [k, Bool.false_eq_true, ite_false, List.cons_append, List.nil_append]
      rw [readString]
      · simp [k, ih, written]
      all_goals (intros; simp_all)

/-- **An event is one line**: no text puts a line break in it. -/
theorem event_is_one_line (s : List Char) : '\n' ∉ jsonString s := by
  have h : ∀ c, '\n' ∉ escape c := by
    intro c g
    unfold escape at g
    split at g <;> try (revert g; decide)
    rename_i n _ _
    split at g
    · cases g
    · exact n (List.mem_singleton.mp g).symm
  simp only [jsonString, List.cons_append, List.mem_cons, List.mem_append, List.mem_flatMap,
    not_or, not_exists, not_and]
  exact ⟨by decide, fun c _ => h c, by decide, by decide⟩

/-! ## No secret in it -/

/-- `_dot_log_secret_key`: the key holds one of these, in any case. -/
def secretWords : List String :=
  ["token", "secret", "passw", "apikey", "api_key", "credential", "auth"]

def holds (word : List Char) : List Char → Bool
  | [] => word.isEmpty
  | c :: cs => word.isPrefixOf (c :: cs) || holds word cs

def secretKey (key : List Char) : Bool :=
  secretWords.any fun w => holds w.toList (key.map Char.toLower)

def field (key value : List Char) : List Char :=
  jsonString key ++ ':' :: jsonString (if secretKey key then "***".toList else value)

/-- **The value under a secret's name is never written**: the line is the
same whatever it is. -/
theorem secret_is_never_written (key : List Char) (h : secretKey key = true)
    (v w : List Char) : field key v = field key w := by
  simp [field, h]

/-! ## Which events are written -/

inductive Level
  | debug
  | info
  | warn
  | error
  deriving DecidableEq, Repr

def rank : Level → Nat
  | .debug => 0
  | .info => 1
  | .warn => 2
  | .error => 3

/-- `_dot_log_wanted`. `limit` is DOT_LOG_LEVEL, `verbose` DOT_VERBOSE. -/
def wanted (limit : Option Level) (verbose : Bool) (l : Level) : Bool :=
  rank (limit.getD (if verbose then .debug else .info)) ≤ rank l

/-- **A warning or an error is always written**, unless DOT_LOG_LEVEL asks
for less. -/
theorem warnings_are_written (verbose : Bool) :
    wanted none verbose .warn = true ∧ wanted none verbose .error = true := by
  cases verbose <;> decide

/-! ## Retention

A record is its day, if it has one, and the rest. ISO dates of one form
compare as text as the days do. -/

abbrev Record := Option Nat × Nat

/-- `_dot_log_keep`: from the cutoff on; a line without a time stays. -/
def keep (cutoff : Nat) (log : List Record) : List Record :=
  log.filter fun r => r.1.all (cutoff ≤ ·)

/-- `_dot_log_keep_dated`, for the logs in plain text: a line without a date
goes with the line above it. `on` is whether that one stayed. -/
def keepDated (cutoff : Nat) : Bool → List Record → List Record
  | _, [] => []
  | on, r :: rs =>
    let now : Bool := (r.1.map fun day => decide (cutoff ≤ day)).getD on
    if now then r :: keepDated cutoff now rs else keepDated cutoff now rs

/-- `_dot_log_prune_file`: the log is moved away and its records filtered.
`late` came to the moved file since, `new` to the one in its place. -/
def prune (cutoff : Nat) (log late new : List Record) : List Record :=
  keep cutoff log ++ late ++ new

/-- **Exactly the old records go.** -/
theorem prune_drops_only_the_old (cutoff : Nat) (log : List Record) (r : Record) :
    r ∈ prune cutoff log [] [] ↔ r ∈ log ∧ ∀ day, r.1 = some day → cutoff ≤ day := by
  cases r with | mk d n => cases d <;> simp [prune, keep]

/-- **What is written while the log is pruned is kept**, and after what was
there. -/
theorem prune_keeps_what_is_written_meanwhile (cutoff : Nat) (log late new : List Record) :
    prune cutoff log late new = keep cutoff log ++ (late ++ new) := by
  simp [prune]

/-- **Pruning again changes nothing.** -/
theorem prune_twice_is_once (cutoff : Nat) (log : List Record) :
    keep cutoff (keep cutoff log) = keep cutoff log := by
  simp [keep, List.filter_filter]

/-- **No recent line of a plain log is dropped.** -/
theorem dated_keeps_the_recent (cutoff day n : Nat) (h : cutoff ≤ day) (log : List Record)
    (on : Bool) (m : (some day, n) ∈ log) : (some day, n) ∈ keepDated cutoff on log := by
  induction log generalizing on with
  | nil => cases m
  | cons r rs ih =>
    unfold keepDated
    rcases List.mem_cons.mp m with e | m
    · subst e; simp [h]
    · dsimp only
      split
      · exact List.mem_cons_of_mem _ (ih _ m)
      · exact ih _ m

end Dotfiles.Log
