/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# The patterns of the AI policy

`glob.go` of `defaults/dot_local/share/dot-policy`. `slash` is true for
paths, tools and hosts, where `*` stays within one folder, and false for
commands.
-/

namespace Dotfiles.Glob

inductive Token
  | char (c : Char)
  /-- `?` -/
  | one
  /-- `*` -/
  | run
  /-- `**` -/
  | any
  /-- `/**` at the end -/
  | below
  /-- A blank in a pattern for denied commands: options may stand there. -/
  | gap
  deriving DecidableEq, Repr

/-- `globToken`, over the whole pattern. -/
def tokens : List Char → List Token
  | [] => []
  | ['/', '*', '*'] => [.below]
  | '*' :: '*' :: cs => .any :: tokens cs
  | '*' :: cs => .run :: tokens cs
  | '?' :: cs => .one :: tokens cs
  | c :: cs => .char c :: tokens cs

/-- What `*` and `?` stand for. -/
def within (slash : Bool) (c : Char) : Bool := !slash || c ≠ '/'

/-- Some rest of `s`, after characters that all pass `ok`, matches `rest`. -/
def skip (ok : Char → Bool) (rest : List Char → Bool) : List Char → Bool
  | [] => rest []
  | c :: cs => rest (c :: cs) || (ok c && skip ok rest cs)

def space (c : Char) : Bool := c = ' ' || c = '\t' || c = '\r' || c = '\n' || c = '\x0b' || c = '\x0c'

/-- `rest` after any number of options, each with or without a value of its
own; the number bounds how many. -/
def options (rest : List Char → Bool) : Nat → List Char → Bool
  | 0, s => rest s
  | n + 1, s => rest s || match s with
    | '-' :: s => match s.dropWhile (!space ·) with
      | _ :: s => options rest n s || match s with
        | c :: s => c ≠ '-' && !space c && match s.dropWhile (!space ·) with
          | _ :: s => options rest n s
          | [] => false
        | [] => false
      | [] => false
    | _ => false

/-- The regular expression a pattern becomes, matched against all of `s`. -/
def matches_ (slash : Bool) : List Token → List Char → Bool
  | [], s => s.isEmpty
  | .char c :: ts, s => match s with
    | d :: s => c = d && matches_ slash ts s
    | [] => false
  | .one :: ts, s => match s with
    | d :: s => within slash d && matches_ slash ts s
    | [] => false
  | .run :: ts, s => skip (within slash) (matches_ slash ts) s
  | .any :: ts, s => skip (fun _ => true) (matches_ slash ts) s
  | .below :: ts, s => (s.isEmpty && matches_ slash ts s) ||
      (s.head? = some '/' && skip (fun _ => true) (matches_ slash ts) (s.drop 1))
  | .gap :: ts, s => match s with
    | ' ' :: s => options (matches_ slash ts) s.length s
    | _ => false

def glob (slash : Bool) (pattern s : String) : Bool := matches_ slash (tokens pattern.toList) s.toList

/-- `foldGlobs`: a denied path is one in any letter case. -/
def globFold (pattern s : String) : Bool := glob true (pattern.map Char.toLower) (s.map Char.toLower)

/-- `denyGlobs`, for a denied command. -/
def globDeny (pattern s : String) : Bool :=
  matches_ false ((tokens pattern.toList).map fun t => if t = .char ' ' then .gap else t) s.toList

def plain (l : List Char) : Bool := l.all fun c => c ≠ '*' && c ≠ '?'

theorem tokens_plain (l rest : List Char) (h : plain l = true) (hr : rest = [] ∨ rest = "/**".toList) :
    tokens (l ++ rest) = l.map .char ++ tokens rest := by
  induction l with
  | nil => rfl
  | cons c cs ih =>
    simp only [plain, List.all_cons, Bool.and_eq_true, decide_eq_true_eq] at h
    have ih := ih (by simpa [plain] using h.2)
    have hc1 : c ≠ '*' := by simpa using h.1.1
    have hc2 : c ≠ '?' := by simpa using h.1.2
    simp only [List.cons_append, List.map_cons]
    rw [tokens]
    · rw [ih]
    · intro h1 h2
      -- A plain text and `/**` do not add up to `**`.
      cases cs with
      | nil => rcases hr with rfl | rfl <;> simp at h2
      | cons d ds =>
        simp only [List.cons_append, List.cons.injEq] at h2
        have := h.2
        simp [h2.1] at this
    · intro _ h1 _; exact hc1 h1
    · exact hc1
    · exact hc2

theorem matches_chars (slash : Bool) (l : List Char) (ts : List Token) (s : List Char) :
    matches_ slash (l.map .char ++ ts) s = true ↔ ∃ t, s = l ++ t ∧ matches_ slash ts t = true := by
  induction l generalizing s with
  | nil => simp
  | cons c cs ih =>
    cases s with
    | nil => simp [matches_]
    | cons d s =>
      simp only [List.map_cons, List.cons_append, matches_, Bool.and_eq_true, decide_eq_true_eq, ih, List.cons.injEq]
      constructor
      · rintro ⟨rfl, t, rfl, h⟩; exact ⟨t, ⟨rfl, rfl⟩, h⟩
      · rintro ⟨t, ⟨rfl, rfl⟩, h⟩; exact ⟨rfl, t, rfl, h⟩

theorem skip_all (rest : List Char → Bool) (h : rest [] = true) : ∀ s, skip (fun _ => true) rest s = true
  | [] => h
  | c :: cs => by simp [skip, skip_all rest h cs]

/-- **`folder/**` covers the folder and everything in it, and nothing else**,
at any depth and whatever the names hold. -/
theorem folder_covers_all_below (folder s : List Char) (h : plain folder = true) :
    matches_ true (tokens (folder ++ "/**".toList)) s = true ↔ s = folder ∨ ∃ t, s = folder ++ '/' :: t := by
  rw [tokens_plain folder _ h (.inr rfl), show tokens "/**".toList = [Token.below] by decide, matches_chars]
  constructor
  · rintro ⟨t, rfl, ht⟩
    cases t with
    | nil => exact .inl (List.append_nil _)
    | cons c t =>
      simp only [matches_, List.isEmpty_cons, Bool.false_and, List.head?_cons, Bool.false_or, Bool.and_eq_true,
        decide_eq_true_eq, Option.some.injEq] at ht
      exact .inr ⟨t, by rw [ht.1]⟩
  · rintro (rfl | ⟨t, rfl⟩)
    · exact ⟨[], (List.append_nil _).symm, by decide⟩
    · refine ⟨'/' :: t, rfl, ?_⟩
      simpa [matches_] using skip_all (·.isEmpty) rfl t

/-- A pattern without `*` or `?` covers itself only. -/
theorem plain_covers_itself (slash : Bool) (l s : List Char) (h : plain l = true) :
    matches_ slash (tokens l) s = true ↔ s = l := by
  have := tokens_plain l [] h (.inl rfl)
  rw [List.append_nil] at this
  rw [this, show tokens [] = [] from rfl, matches_chars]
  constructor
  · rintro ⟨t, rfl, ht⟩
    cases t with
    | nil => simp
    | cons => simp [matches_] at ht
  · rintro rfl; exact ⟨[], by simp, rfl⟩

/-- `*` stays within one folder. -/
theorem star_stays_in_its_folder (s : List Char) : matches_ true [.run] s = true ↔ '/' ∉ s := by
  induction s with
  | nil => simp [matches_, skip]
  | cons c cs ih =>
    simp only [matches_] at ih ⊢
    simp only [skip, List.isEmpty_cons, Bool.false_or, Bool.and_eq_true, ih, within, Bool.not_true, decide_eq_true_eq,
      List.mem_cons, not_or]
    exact ⟨fun h => ⟨fun e => h.1 e.symm, h.2⟩, fun h => ⟨fun e => h.1 e.symm, h.2⟩⟩

end Dotfiles.Glob
