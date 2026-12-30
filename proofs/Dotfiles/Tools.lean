/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Tools that go, tools that come, and new projects

`_tool_prune` and `_tool_with_specs` of `plugins/tool/libexec/tool.sh`,
`dot_mise_launcher_unpinned` of `lib/dot/mise-source.sh`, the checks of
`dot tool new`, and `_check` of `plugins/cli/libexec/new.sh`.
-/

namespace Dotfiles.Tools

/-! ## dot tool remove -/

/-- What mise answers when it is asked which versions nobody uses any more. -/
inductive Unused | noAnswer | these (l : List (String × String))
  deriving DecidableEq, Repr

inductive Removal
  | usage
  | preview
  | keptForDot
  | keptUnknown
  /-- mise removes every version nobody uses. -/
  | removed
  deriving DecidableEq, Repr

def yes (a : String) : Bool := a = "--yes" || a = "-y"
def dry (a : String) : Bool := a = "--dry-run" || a = "-n"

/-- The tool `dot` itself is, when mise installed it. -/
def self : String := "github:sebastienrousseau/dotfiles"

/-- `_tool_prune`. `starts`: the release that the launcher starts. -/
def remove (args : List String) (starts : Option String) (unused : Unused) : Removal :=
  if !args.all fun a => yes a || dry a then .usage
  else if !args.any yes || args.any dry then .preview
  else match starts, unused with
    | none, _ => .removed
    | some _, .noAnswer => .keptUnknown
    | some v, .these l => if l.contains (self, v) then .keptForDot else .removed

/-- **Nothing goes unless it was asked for, in words that are all understood**:
with `--yes`, without `--dry-run`, and with nothing else, such as the name of
one tool, which mise would not have heard about. -/
theorem removed_only_when_asked (args : List String) (starts : Option String) (unused : Unused)
    (h : remove args starts unused = .removed) :
    (∃ a ∈ args, yes a = true) ∧ ∀ a ∈ args, yes a = true ∧ dry a = false := by
  unfold remove at h
  split at h
  · cases h
  · next hall =>
    split at h
    · cases h
    · next hy =>
      simp only [Bool.not_eq_true', Bool.not_eq_false, List.all_eq_true, Bool.or_eq_true] at hall
      have asked : args.any yes = true := by cases hq : args.any yes <;> simp_all
      have nodry : args.any dry = false := by cases hq : args.any dry <;> simp_all
      refine ⟨List.any_eq_true.mp asked, fun a ha => ?_⟩
      have nd : dry a = false := by simpa using List.any_eq_false.mp nodry a ha
      exact ⟨(hall a ha).resolve_right (by simp [nd]), nd⟩

/-- **`dot` never removes the release it runs from**, and when mise does not
answer it does not take that for a yes. -/
theorem dot_keeps_its_release (args : List String) (v : String) (unused : Unused)
    (h : remove args (some v) unused = .removed) : ∃ l, unused = .these l ∧ (self, v) ∉ l := by
  unfold remove at h
  split at h
  · cases h
  · split at h
    · cases h
    · cases unused with
      | noAnswer => cases h
      | these l =>
        refine ⟨l, rfl, fun hm => ?_⟩
        simp only [List.contains_iff_mem.mpr hm, ite_true] at h
        cases h

/-! ## dot tool install, update and set -/

def plain (c : Char) : Bool := c.isAlphanum || "._@:/+-".toList.contains c

/-- `_validate_tool_spec`, with the letters of the C locale. -/
def spec : List Char → Bool
  | [] => false
  | c :: cs => c.isAlphanum && cs.all plain

def isOption (a : String) : Bool := a.toList.head? = some '-'

inductive Handed | usage | refused | mise (words : List String)
  deriving DecidableEq, Repr

/-- `_tool_with_specs`: `quiet` is `--plain`, with which mise may not open its
list of tools. -/
def hand (verb : String) (args : List String) (quiet : Bool) : Handed :=
  if verb = "use" && args.isEmpty && quiet then .usage
  else if args.all fun a => isOption a || spec a.toList then .mise (verb :: args)
  else .refused

/-- **mise gets what was typed, or nothing**: no word is dropped, added or
split, and one bad word stops the others too. -/
theorem mise_gets_what_was_typed (verb : String) (args : List String) (quiet : Bool) (words : List String)
    (h : hand verb args quiet = .mise words) : words = verb :: args := by
  unfold hand at h
  split at h
  · cases h
  · split at h
    · exact (Handed.mise.inj h).symm
    · cases h

/-- **A tool is one plain word**: no blank, quote, `$`, `;` or line break, and
no option in disguise. -/
theorem a_tool_is_one_plain_word (verb : String) (args : List String) (quiet : Bool) (words : List String)
    (h : hand verb args quiet = .mise words) (a : String) (ha : a ∈ args) (ho : isOption a = false) :
    a ≠ "" ∧ ∀ c ∈ a.toList, plain c = true := by
  unfold hand at h
  split at h
  · cases h
  · split at h
    · next hall =>
      have hs : spec a.toList = true := by simpa [ho] using List.all_eq_true.mp hall a ha
      cases hl : a.toList with
      | nil => simp [hl, spec] at hs
      | cons c cs =>
        simp only [hl, spec, Bool.and_eq_true, List.all_eq_true] at hs
        refine ⟨by rintro rfl; simp at hl, fun d hd => ?_⟩
        rcases List.mem_cons.mp hd with rfl | hd
        · simp [plain, hs.1]
        · exact hs.2 d hd
    · cases h

/-! ## dot tool new and dot cli new -/

inductive Made | usage | badName | noTemplate | taken | made
  deriving DecidableEq, Repr

def projectChar (c : Char) : Bool := c.isAlphanum || "_.-".toList.contains c

/-- `cmd_new`. `there`: something of that name is in the folder, a link that
leads nowhere too. -/
def newProject (templates : List String) (there : String → Bool) (lang name : String) : Made :=
  if lang = "" || name = "" then .usage
  else if !(lang.toList.all fun c => projectChar c && c ≠ '.') || !name.toList.all projectChar then .badName
  else if !templates.contains lang then .noTemplate
  else if there name then .taken
  else .made

/-- **A new project takes the place of nothing, and is where you are**: its
name is free, has no `/`, and is not the folder itself or the one above, which
are always there. -/
theorem a_new_project_replaces_nothing (templates : List String) (there : String → Bool) (lang name : String)
    (here : there "." = true) (above : there ".." = true)
    (h : newProject templates there lang name = .made) :
    there name = false ∧ '/' ∉ name.toList ∧ name ≠ "" ∧ name ≠ "." ∧ name ≠ ".." := by
  unfold newProject at h
  split at h
  · cases h
  · next h1 =>
    split at h
    · cases h
    · next h2 =>
      split at h
      · cases h
      · split at h
        · cases h
        · next h4 =>
          simp only [Bool.or_eq_true, Bool.not_eq_true', not_or, Bool.not_eq_false, List.all_eq_true] at h2
          refine ⟨by simpa using h4, fun hs => ?_, fun e => h1 (by simp [e]), ?_, ?_⟩
          · have := h2.2 _ hs
            revert this; decide
          · rintro rfl; exact h4 here
          · rintro rfl; exact h4 above

/-- A checkout, as far as a new plugin is concerned. -/
structure Checkout where
  isOne : Bool
  /-- Commands, shortcuts and old names there are. -/
  names : List String
  /-- Files there are, of those a plugin of a name would get. -/
  files : List String

/-- What `dot cli new NAME` writes, besides its line in the two tables. -/
def pluginFiles (name : String) : List String :=
  ["plugins/" ++ name, "schemas/cli/" ++ name ++ "-status.v1.schema.json",
   "tests/unit/" ++ name ++ "/test_dot_" ++ name ++ ".sh"]

def pluginName (n : String) : Bool :=
  n.toList.all (fun c => 'a' ≤ c && c ≤ 'z') && 2 ≤ n.toList.length && n.toList.length ≤ 8

/-- `_check` -/
def newPlugin (c : Checkout) (lang name : String) : Made :=
  if !pluginName name || !["bash", "go", "rust"].contains lang then .usage
  else if !c.isOne then .noTemplate
  else if c.names.contains name || (pluginFiles name).any c.files.contains then .taken
  else .made

/-- **A new plugin takes no name and no file that is there.** -/
theorem a_new_plugin_replaces_nothing (c : Checkout) (lang name : String) (h : newPlugin c lang name = .made) :
    name ∉ c.names ∧ ∀ f ∈ pluginFiles name, f ∉ c.files := by
  unfold newPlugin at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · next hn =>
        simp only [Bool.or_eq_true, not_or, List.contains_iff_mem, List.any_eq_true, not_exists, not_and] at hn
        exact ⟨hn.1, hn.2⟩

end Dotfiles.Tools
