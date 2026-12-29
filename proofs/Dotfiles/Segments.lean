/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# The parts of a shell command

`commandSegments` of `eval.go` and `commandStarts` of `starts.go`
(`defaults/dot_local/share/dot-policy`): the AI policy looks at each part of
a command line on its own, and in each part at every word that may start a
command, so that a denied command cannot stand unseen behind an allowed one,
an `if` or a `sudo`.
-/

namespace Dotfiles.Segments

/-- The separators of one character. The code reads `&&` and `||` as one
separator and the model as two with nothing between, which is dropped. -/
def separator (c : Char) : Bool := c = ';' || c = '|' || c = '&' || c = '\n' || c = '`'

/-- With a `(` after it, what starts a command inside another. -/
def opener (c : Char) : Bool := c = '$' || c = '<' || c = '>'

/-- `segmentSplit.Split`; `acc` is the part so far, backwards. -/
def split (acc : List Char) : List Char → List (List Char)
  | [] => [acc.reverse]
  | c :: '(' :: cs =>
    if opener c then acc.reverse :: split [] cs
    else if separator c then acc.reverse :: split [] ('(' :: cs) else split (c :: acc) ('(' :: cs)
  | c :: cs => if separator c then acc.reverse :: split [] cs else split (c :: acc) cs

def blank (c : Char) : Bool := c = ' ' || c = '\t' || c = '\r' || c = '\n' || c = '\x0b' || c = '\x0c'

def dropEnd (p : Char → Bool) (l : List Char) : List Char := (l.reverse.dropWhile p).reverse
def trim (l : List Char) : List Char := dropEnd blank (l.dropWhile blank)

def letter (c : Char) : Bool := c.isAlpha || c = '_'

/-- `assignRe` taken off once: `NAME=value` and the blanks after it. -/
def dropAssign (l : List Char) : Option (List Char) :=
  let name := l.takeWhile fun c => letter c || c.isDigit
  match name, l.drop name.length with
  | c :: _, '=' :: rest =>
    if !letter c then none
    else
      let after := rest.dropWhile (!blank ·)
      if after = [] then none else some (after.dropWhile blank)
  | _, _ => none

def dropAssigns : Nat → List Char → List Char
  | 0, l => l
  | n + 1, l => match dropAssign l with
    | some l => dropAssigns n l
    | none => l

def tidy (l : List Char) : List Char :=
  let l := trim (dropEnd (· = ')') (trim l))
  dropAssigns l.length l

def partsOf (cmd : List Char) : List (List Char) := (split [] cmd).map tidy |>.filter (· ≠ [])

def parts (cmd : String) : List String := (partsOf cmd.toList).map String.ofList

/-! ## Where a command may start -/

abbrev Word := List Char

/-- `strings.Fields`; `acc` is the word so far, backwards. -/
def fields (acc : List Char) : List Char → List Word
  | [] => if acc = [] then [] else [acc.reverse]
  | c :: cs => if blank c then (if acc = [] then [] else [acc.reverse]) ++ fields [] cs else fields (c :: acc) cs

def unquote (w : Word) : Word := w.filter fun c => c ≠ '"' && c ≠ '\''

/-- A word without quotes and the brackets of a subshell before it. -/
def bare (w : Word) : Word := (unquote w).dropWhile (· = '(')

/-- `filepath.Base` -/
def base (w : Word) : Word :=
  let l := dropEnd (· = '/') w
  if l = [] then (if w = [] then ['.'] else ['/']) else (l.reverse.takeWhile (· ≠ '/')).reverse

def commandName (w : Word) : Word := base ((unquote w).dropWhile fun c => c = '(' || c = '\\')

def isOneOf (l : List String) (w : Word) : Bool := l.any (·.toList = w)

def keyword : Word → Bool := isOneOf ["if", "then", "elif", "else", "while", "until", "do", "{", "!", ""]
def wrapper : Word → Bool := isOneOf ["sudo", "doas", "env", "command", "exec", "builtin", "nice", "ionice", "nohup",
  "time", "timeout", "xargs", "setsid", "stdbuf", "eval", "sh", "bash", "dash", "ksh", "zsh", "fish"]
def findRuns : Word → Bool := isOneOf ["-exec", "-execdir", "-ok", "-okdir"]

/-- A word after which a command comes: a keyword, `f()`, `pattern)`. -/
def opens (w : Word) : Bool := keyword (bare w) || (bare w).getLast? = some ')'

/-- `NAME=value` -/
def assigns (w : Word) : Bool :=
  let name := (bare w).takeWhile fun c => letter c || c.isDigit
  name.head?.any letter && ((bare w).drop name.length).head? = some '='

def option (w : Word) : Bool := (bare w).head? = some '-'

/-- A number or a variable, as `timeout` takes. -/
def value (w : Word) : Bool := (bare w).head?.any fun c => c.isDigit || c = '$'

inductive Place | atCommand | afterWrapper | afterOption | inFind | inCase | inArguments
  deriving DecidableEq, Repr

open Place

/-- `place.next`: where a word leads to, and whether it may start a command. -/
def next (p : Place) (w : Word) : Place × Bool :=
  match p with
  | inArguments => (inArguments, false)
  | inFind => (if findRuns w then atCommand else inFind, false)
  | inCase => (if w.getLast? = some ')' then atCommand else inCase, false)
  | _ =>
    if opens w then (atCommand, false)
    else if assigns w then (if p = atCommand then atCommand else afterWrapper, false)
    else if p ≠ atCommand ∧ option w = true then (afterOption, false)
    else if commandName (bare w) = "case".toList then (inCase, true)
    else if commandName (bare w) = "find".toList then (inFind, true)
    else if wrapper (commandName (bare w)) = true ∨ p = afterOption ∨ (p = afterWrapper ∧ value w = true) then
      (afterWrapper, true)
    else (inArguments, true)

/-- `commandStarts`: the words from each place where a command may start. -/
def starts (p : Place) : List Word → List (List Word)
  | [] => []
  | w :: ws => (if (next p w).2 then [w :: ws] else []) ++ starts (next p w).1 ws

/-- `commandForms` of one start: as written and by its bare name. -/
def forms : List Word → List (List Word)
  | [] => []
  | w :: ws => let rest := (ws.map unquote).filter (· ≠ []); [bare w :: rest, commandName w :: rest]

/-- A backslash before a new line joins the lines. -/
def joined : List Char → List Char
  | '\\' :: '\n' :: cs => ' ' :: joined cs
  | c :: cs => c :: joined cs
  | [] => []

def runsOf (cmd : List Char) : List (List Word) :=
  (partsOf (joined cmd)).flatMap fun p => (starts atCommand (fields [] p)).flatMap forms

def text (ws : List Word) : String := String.ofList ([' '].intercalate ws)

def runs (cmd : String) : List String := (runsOf cmd.toList).map text

/-! ## What is seen -/

/-- What may stand between two commands. -/
def separators : List (List Char) :=
  [";", "\n", "|", "||", "&", "&&", "`", "$(", "<(", ">("].map String.toList

/-- What comes after a separator is split on its own, whatever is before. -/
theorem split_after (sep : List Char) (hs : sep ∈ separators) (y : List Char) : ∀ n (x acc : List Char),
    x.length ≤ n → ∃ before, split acc (x ++ (sep ++ y)) = before ++ split [] y := by
  have one : ∀ c, separator c = true → ∀ acc y, split acc (c :: y) = acc.reverse :: split [] y := by
    intro c hc acc y
    have ho : opener c = false := by
      simp only [separator, Bool.or_eq_true, decide_eq_true_eq] at hc
      rcases hc with (((rfl | rfl) | rfl) | rfl) | rfl <;> decide
    rw [split.eq_def]
    split <;> simp_all
  have here : ∀ acc, ∃ before, split acc (sep ++ y) = before ++ split [] y := by
    intro acc
    simp only [separators, List.map_cons, List.map_nil, List.mem_cons, List.not_mem_nil, or_false] at hs
    rcases hs with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    all_goals first
      | exact ⟨[acc.reverse], one _ (by decide) acc y⟩
      | exact ⟨[acc.reverse, []], by show split acc ('|' :: '|' :: y) = _; simp [one '|' (by decide)]⟩
      | exact ⟨[acc.reverse, []], by show split acc ('&' :: '&' :: y) = _; simp [one '&' (by decide)]⟩
      | exact ⟨[acc.reverse], by simp [split, opener]⟩
  obtain ⟨s, t, hst, hs0⟩ : ∃ s t, sep = s :: t ∧ s ≠ '(' := by
    simp only [separators, List.map_cons, List.map_nil, List.mem_cons, List.not_mem_nil, or_false] at hs
    rcases hs with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> exact ⟨_, _, rfl, by decide⟩
  intro n
  induction n with
  | zero =>
    intro x acc hx
    rw [List.length_eq_zero_iff.mp (Nat.le_zero.mp hx)]; exact here acc
  | succ n ih =>
    intro x acc hx
    have step : ∀ c x', x'.length ≤ n → ∃ before,
        (if separator c then acc.reverse :: split [] (x' ++ (sep ++ y)) else split (c :: acc) (x' ++ (sep ++ y))) =
          before ++ split [] y := by
      intro c x' hx'
      obtain ⟨b1, h1⟩ := ih x' [] hx'
      obtain ⟨b2, h2⟩ := ih x' (c :: acc) hx'
      split
      · exact ⟨acc.reverse :: b1, by rw [h1]; rfl⟩
      · exact ⟨b2, h2⟩
    match x with
    | [] => exact here acc
    | [c] =>
      have := step c [] (Nat.zero_le _)
      subst hst
      simp only [List.cons_append, List.nil_append] at this ⊢
      rw [split]
      · exact this
      · intro cs h; injection h with h; exact hs0 h
    | c :: d :: x =>
      simp only [List.length_cons] at hx
      have := step c (d :: x) (by simp only [List.length_cons]; omega)
      by_cases hd : d = '('
      · subst hd
        simp only [List.cons_append] at this ⊢
        rw [split]
        split
        · obtain ⟨b, hb⟩ := ih x [] (by omega)
          exact ⟨acc.reverse :: b, by rw [hb]; rfl⟩
        · exact this
      · simp only [List.cons_append] at this ⊢
        rw [split]
        · exact this
        · intro cs h; injection h with h; exact hd h

/-- No separator in it. -/
def whole (l : List Char) : Bool := l.all fun c => !separator c && !opener c

theorem split_whole (l : List Char) (h : whole l = true) : ∀ acc, split acc l = [acc.reverse ++ l] := by
  induction l with
  | nil => intro acc; simp [split]
  | cons c cs ih =>
    intro acc
    simp only [whole, List.all_cons, Bool.and_eq_true, Bool.not_eq_true'] at h
    have ih := ih (by simpa [whole] using h.2)
    rw [split.eq_def]
    split <;> simp_all

/-- **No command hides behind another**: whatever stands before a `;`, a new
line, a pipe, `||`, `&&`, `&`, a backquote, `$(`, `<(` or `>(`, the command
after it is one of the parts the policy looks at. -/
theorem what_follows_is_seen (sep : List Char) (hs : sep ∈ separators) (x y : List Char) (hw : whole y = true)
    (hn : tidy y ≠ []) : tidy y ∈ partsOf (x ++ (sep ++ y)) := by
  obtain ⟨b, hb⟩ := split_after sep hs y _ x [] (Nat.le_refl _)
  rw [partsOf, hb, split_whole y hw]
  refine List.mem_filter.mpr ⟨?_, by simpa using hn⟩
  simp

/-- A place where the next word may start a command. -/
def ready (p : Place) : Bool := p = atCommand || p = afterWrapper || p = afterOption

/-- Where words lead to. -/
def walk (p : Place) (ws : List Word) : Place := ws.foldl (fun p w => (next p w).1) p

theorem starts_after (ws : List Word) : ∀ (before : List Word) p, ∃ front,
    starts p (before ++ ws) = front ++ starts (walk p before) ws := by
  intro before
  induction before with
  | nil => intro p; exact ⟨[], rfl⟩
  | cons w before ih =>
    intro p
    obtain ⟨front, h⟩ := ih (next p w).1
    exact ⟨_, by rw [List.cons_append, starts, h, ← List.append_assoc]; rfl⟩

/-- The options of a wrapper: flags, a flag with its value, `NAME=value`, and
numbers. -/
inductive Options : List Word → Prop
  | none : Options []
  | flag (w : Word) (hw : option w = true) (hn : opens w = false) {ws} (h : Options ws) : Options (w :: ws)
  | flagAndValue (w v : Word) (hw : option w = true) (hn : opens w = false) (hv : opens v = false)
      (hf : commandName (bare v) ≠ "find".toList) (hc : commandName (bare v) ≠ "case".toList) {ws} (h : Options ws) :
      Options (w :: v :: ws)
  | assignment (w : Word) (hw : assigns w = true) (hn : opens w = false) {ws} (h : Options ws) : Options (w :: ws)
  | number (w : Word) (hw : value w = true) (hn : opens w = false) (hf : commandName (bare w) ≠ "find".toList)
      (hc : commandName (bare w) ≠ "case".toList) {ws} (h : Options ws) : Options (w :: ws)

/-- What may stand before a command that is run all the same: `if`, `then`,
`do`, `(`, `{`, `NAME=value`, and `sudo`, `env`, `command`, `xargs`,
`bash -c` and the like with their options, in any order and number. -/
inductive Before : List Word → Prop
  | nothing : Before []
  | opener (w : Word) (hw : opens w = true) {ws} (h : Before ws) : Before (w :: ws)
  | assignment (w : Word) (hw : assigns w = true) {ws} (h : Before ws) : Before (w :: ws)
  | wrapped (w : Word) (hw : wrapper (commandName (bare w)) = true) (hn : opens w = false) (ha : assigns w = false)
      {os ws} (ho : Options os) (h : Before ws) : Before (w :: (os ++ ws))

/-- After a wrapper, or an option of it. -/
def wrapping (p : Place) : Bool := p = afterWrapper || p = afterOption

theorem assigns_begins (w : Word) (h : assigns w = true) : ∃ c, (bare w).head? = some c ∧ letter c = true := by
  simp only [assigns, Bool.and_eq_true] at h
  cases hb : bare w with
  | nil => rw [hb] at h; simp at h
  | cons c cs =>
    refine ⟨c, rfl, ?_⟩
    have := h.1
    rw [hb, List.takeWhile_cons] at this
    split at this <;> simp_all

/-- An option is no assignment. -/
theorem option_assigns_nothing (w : Word) (h : option w = true) : assigns w = false := by
  cases ha : assigns w with
  | false => rfl
  | true =>
    obtain ⟨c, hc, hl⟩ := assigns_begins w ha
    simp only [option, hc, decide_eq_true_eq, Option.some.injEq] at h
    subst h; exact absurd hl (by decide)

theorem after_option (p : Place) (hp : wrapping p = true) (w : Word) (hw : option w = true) (hn : opens w = false) :
    (next p w).1 = afterOption := by
  have := option_assigns_nothing w hw
  cases p <;> first | exact absurd hp (by decide) | simp [next, hn, hw, this]

theorem after_assignment (p : Place) (hp : wrapping p = true) (w : Word) (hw : assigns w = true)
    (hn : opens w = false) : (next p w).1 = afterWrapper := by
  cases p <;> first | exact absurd hp (by decide) | simp [next, hn, hw]

theorem after_value (p : Place) (w : Word) (hw : p = afterOption ∨ p = afterWrapper ∧ value w = true)
    (hn : opens w = false) (hf : commandName (bare w) ≠ "find".toList) (hc : commandName (bare w) ≠ "case".toList) :
    wrapping (next p w).1 = true := by
  rcases hw with rfl | ⟨rfl, hv⟩ <;> cases ha : assigns w <;> cases ho : option w <;>
    simp_all [next, wrapping]

theorem options_stay {os : List Word} (h : Options os) : ∀ p, wrapping p = true → wrapping (walk p os) = true := by
  induction h with
  | none => intro p hp; exact hp
  | flag w hw hn _ ih =>
    intro p hp
    refine ih (next p w).1 ?_
    rw [after_option p hp w hw hn]; rfl
  | flagAndValue w v hw hn hv hf hc _ ih =>
    intro p hp
    refine ih (next (next p w).1 v).1 ?_
    rw [after_option p hp w hw hn]
    exact after_value _ v (.inl rfl) hv hf hc
  | assignment w hw hn _ ih =>
    intro p hp
    refine ih (next p w).1 ?_
    rw [after_assignment p hp w hw hn]; rfl
  | number w hw hn hf hc _ ih =>
    intro p hp
    refine ih (next p w).1 (after_value p w ?_ hn hf hc)
    cases p <;> first | exact absurd hp (by decide) | simp [hw]

theorem before_stays {ws : List Word} (h : Before ws) : ∀ p, ready p = true → ready (walk p ws) = true := by
  have wide : ∀ p, wrapping p = true → ready p = true := by intro p; cases p <;> decide
  induction h with
  | nothing => intro p hp; exact hp
  | opener w hw _ ih =>
    intro p hp
    refine ih (next p w).1 ?_
    cases p <;> first | exact absurd hp (by decide) | simp [next, hw, ready]
  | assignment w hw _ ih =>
    intro p hp
    refine ih (next p w).1 ?_
    cases ho : opens w <;> cases p <;> first | exact absurd hp (by decide) | simp [next, ho, hw, ready]
  | wrapped w hw hn ha ho _ ih =>
    intro p hp
    have h1 : wrapping (next p w).1 = true := by
      have hf : commandName (bare w) ≠ "find".toList := by intro e; rw [e] at hw; exact absurd hw (by decide)
      have hc : commandName (bare w) ≠ "case".toList := by intro e; rw [e] at hw; exact absurd hw (by decide)
      cases hd : option w <;> cases p <;> first | exact absurd hp (by decide) | simp_all [next, wrapping]
    show ready (List.foldl _ (next p w).1 (_ ++ _)) = true
    rw [List.foldl_append]
    exact ih _ (wide _ (options_stay ho _ h1))

/-- **A command is seen behind what only leads to it**: after any number of
`then`, `(`, `{`, assignments, and `sudo`, `env`, `command`, `xargs` or
`bash -c` with their options, the command is one of those looked at. -/
theorem what_is_wrapped_is_seen (before : List Word) (h : Before before) (cmd : Word) (args : List Word)
    (hn : opens cmd = false) (ha : assigns cmd = false) (ho : option cmd = false) :
    (cmd :: args) ∈ starts atCommand (before ++ cmd :: args) := by
  obtain ⟨front, hf⟩ := starts_after (cmd :: args) before atCommand
  have hr := before_stays h atCommand rfl
  rw [hf, List.mem_append]
  refine .inr ?_
  have : (next (walk atCommand before) cmd).2 = true := by
    generalize walk atCommand before = p at hr
    cases p <;> first
      | exact absurd hr (by decide)
      | (simp only [next, hn, ha, ho]; repeat' (first | rfl | split)) <;> simp_all
  rw [starts, this]; simp

/-- Both together, for a whole command line: whatever stands before the
separator and before the command in its part, the command is looked at
without its quotes, by the name it is written with and by its bare name. -/
theorem a_command_is_seen_wherever_it_starts (line sep x y : List Char) (before : List Word) (cmd : Word)
    (args : List Word) (hl : joined line = x ++ (sep ++ y)) (hs : sep ∈ separators) (hw : whole y = true)
    (hy : fields [] (tidy y) = before ++ cmd :: args) (h : Before before)
    (hn : opens cmd = false) (ha : assigns cmd = false) (ho : option cmd = false) :
    ∀ form ∈ forms (cmd :: args), form ∈ runsOf line := by
  intro form hf
  have hne : tidy y ≠ [] := by
    intro e; rw [e] at hy; simp [fields] at hy
  refine List.mem_flatMap.mpr ⟨tidy y, by rw [hl]; exact what_follows_is_seen sep hs x y hw hne, ?_⟩
  exact List.mem_flatMap.mpr ⟨cmd :: args, by rw [hy]; exact what_is_wrapped_is_seen before h cmd args hn ha ho, hf⟩

/-- **The work is bounded**: one pass over the words, and at most one start
for each, whatever wraps what. -/
theorem starts_are_bounded (ws : List Word) : ∀ p, (starts p ws).length ≤ ws.length := by
  induction ws with
  | nil => intro p; exact Nat.le_refl _
  | cons w ws ih =>
    intro p
    have := ih (next p w).1
    rw [starts, List.length_append, List.length_cons]
    split <;> simp only [List.length_cons, List.length_nil] <;> omega

/-- The words of `sudo -u root env A=1 timeout 5 rm x`, up to `rm`. -/
example : Before (["sudo", "-u", "root", "env", "A=1", "timeout", "5"].map String.toList) :=
  .wrapped _ (by decide) (by decide) (by decide) (.flagAndValue _ _ (by decide) (by decide) (by decide) (by decide)
    (by decide) .none) (.wrapped _ (by decide) (by decide) (by decide) (.assignment _ (by decide) (by decide) .none)
    (.wrapped _ (by decide) (by decide) (by decide) (.number _ (by decide) (by decide) (by decide) (by decide) .none)
      .nothing))

end Dotfiles.Segments
