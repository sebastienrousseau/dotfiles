/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Secrets reach the shell unchanged

`dot secret export` prints assignments for a shell to run
(`plugins/secret/libexec/secrets.sh`). A value read as anything but itself is
a broken secret at best and a command at worst. Each writer is modelled with
the reading of that shell. A value holds no NUL (no variable can).
-/

namespace Dotfiles.Quote

/-! ## fish: single quotes, in which only `\\` and `\'` are escapes -/

def fishBody : List Char → List Char
  | [] => []
  | '\\' :: cs => '\\' :: '\\' :: fishBody cs
  | '\'' :: cs => '\\' :: '\'' :: fishBody cs
  | c :: cs => c :: fishBody cs

/-- `_env_print_fish`, the value of one line. -/
def fish (v : List Char) : List Char := '\'' :: fishBody v ++ ['\'']

/-- How fish reads on after an opening quote: the value and what follows. -/
def readFish : List Char → Option (List Char × List Char)
  | [] => none
  | '\'' :: rest => some ([], rest)
  | '\\' :: '\\' :: cs => (readFish cs).map fun (v, r) => ('\\' :: v, r)
  | '\\' :: '\'' :: cs => (readFish cs).map fun (v, r) => ('\'' :: v, r)
  | c :: cs => (readFish cs).map fun (v, r) => (c :: v, r)

/-- **fish reads back every value exactly**, and goes on after it: nothing in
a value ends the quotes early. -/
theorem fish_round_trip (v rest : List Char) : readFish (fishBody v ++ '\'' :: rest) = some (v, rest) := by
  induction v with
  | nil => rfl
  | cons c cs ih =>
    by_cases h1 : c = '\\'
    · subst h1; simp [fishBody, readFish, ih]
    · by_cases h2 : c = '\''
      · subst h2; simp [fishBody, readFish, ih]
      · have e : fishBody (c :: cs) = c :: fishBody cs := by
          rw [fishBody]
          · exact h1
          · exact h2
        rw [e, List.cons_append, readFish, ih]
        · rfl
        · exact h2
        · intro _ h; exact absurd h h1
        · intro _ h; exact absurd h h1

/-! ## Nushell: double quotes, in which `\\` starts an escape -/

def nuBody : List Char → List Char
  | [] => []
  | '\\' :: cs => '\\' :: '\\' :: nuBody cs
  | '"' :: cs => '\\' :: '"' :: nuBody cs
  | c :: cs => c :: nuBody cs

/-- `_env_print_nu`, the value of one line. -/
def nu (v : List Char) : List Char := '"' :: nuBody v ++ ['"']

/-- NUON after an opening quote. Of the escapes only the two that are ever
written are read; a backslash before anything else is no string here. -/
def readNu : List Char → Option (List Char × List Char)
  | [] => none
  | '"' :: rest => some ([], rest)
  | '\\' :: '\\' :: cs => (readNu cs).map fun (v, r) => ('\\' :: v, r)
  | '\\' :: '"' :: cs => (readNu cs).map fun (v, r) => ('"' :: v, r)
  | '\\' :: _ => none
  | c :: cs => (readNu cs).map fun (v, r) => (c :: v, r)

/-- **Nushell reads back every value exactly.** -/
theorem nu_round_trip (v rest : List Char) : readNu (nuBody v ++ '"' :: rest) = some (v, rest) := by
  induction v with
  | nil => rfl
  | cons c cs ih =>
    by_cases h1 : c = '\\'
    · subst h1; simp [nuBody, readNu, ih]
    · by_cases h2 : c = '"'
      · subst h2; simp [nuBody, readNu, ih]
      · have e : nuBody (c :: cs) = c :: nuBody cs := by
          rw [nuBody]
          · exact h1
          · exact h2
        rw [e, List.cons_append, readNu, ih]
        · rfl
        · exact h2
        · intro _ h; exact absurd h h1
        · intro _ h; exact absurd h h1
        · exact h1

/-! ## POSIX shells, bash and zsh: single quotes, with nothing special in them -/

def posixBody : List Char → List Char
  | [] => []
  | '\'' :: cs => '\'' :: '\\' :: '\'' :: '\'' :: posixBody cs
  | c :: cs => c :: posixBody cs

/-- `_env_print_posix`, the value of one line. -/
def posix (v : List Char) : List Char := '\'' :: posixBody v ++ ['\'']

/-- How such a shell reads a word to the end of the line, inside quotes
(`true`) or outside. Outside, only `\'` and an opening quote are ever
written; anything else is no plain text, and there is no value then. -/
def readPosix : Bool → List Char → Option (List Char)
  | false, [] => some []
  | false, '\'' :: cs => readPosix true cs
  | false, '\\' :: '\'' :: cs => (readPosix false cs).map ('\'' :: ·)
  | false, _ => none
  | true, [] => none
  | true, '\'' :: cs => readPosix false cs
  | true, c :: cs => (readPosix true cs).map (c :: ·)

/-- **sh, bash and zsh read back every value exactly**, and no character of
it is ever read outside the quotes but `'` itself. -/
theorem posix_round_trip (v : List Char) : readPosix false (posix v) = some v := by
  have inside : ∀ v, readPosix true (posixBody v ++ ['\'']) = some v := by
    intro v
    induction v with
    | nil => rfl
    | cons c cs ih =>
      by_cases h : c = '\''
      · subst h; simp [posixBody, readPosix, ih]
      · have e : posixBody (c :: cs) = c :: posixBody cs := by
          rw [posixBody]; exact h
        rw [e, List.cons_append, readPosix, ih]
        · rfl
        · exact h
  exact inside v

end Dotfiles.Quote
