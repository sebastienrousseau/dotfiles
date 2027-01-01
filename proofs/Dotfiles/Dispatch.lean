/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Table

/-!
# What `dot WORD...` runs

`bin/dot` and `lib/dot/names.sh`, over the real command table. A handler is
a plugin's entry (`plugins/<domain>/dot-<domain>`), a module under
`scripts/dot/commands/`, or a user command; `shown` prints and runs nothing,
`refused` exits with a status and runs nothing.

Not modelled: words that hold a `|` or a line break (the table's own
separators), and what a handler does once it has the words.
-/

namespace Dotfiles.Dispatch

open Dotfiles.Table (Row)

structure Tables where
  domains : List Row
  objects : List Row
  commands : List Row
  runs : List Row
  legacy : List Row
  aliases : List Row
  nolocks : List Row
  entries : List Row
  options : List Row
  passes : List Row
  defaults : List Row
  routes : List (String × String)
  topics : List String
  version : Nat × Nat × Nat

/-- What `bin/dot` reads. The version decides only when a deprecated name
stops working: at 0.0.0 each one still runs (`deprecated_names_still_run`). -/
def real : Tables :=
  { domains := Table.domains, objects := Table.objects, commands := Table.commands, runs := Table.runs,
    legacy := Table.legacy, aliases := Table.aliases, nolocks := Table.nolocks, entries := Table.entries,
    options := Table.options, passes := Table.passes, defaults := Table.defaults,
    routes := Table.routes, topics := Table.topics, version := (0, 0, 0) }

inductive Outcome
  | entry (domain : String) (args : List String) (lock : Option String)
  | module (file : String) (args : List String) (lock : Option String)
  | user (word : String) (args : List String)
  | shown
  | refused (status : Nat)
  deriving Repr, DecidableEq

/-- Some program other than the dispatcher starts. -/
def Outcome.runs : Outcome → Bool
  | .entry .. | .module .. | .user .. => true
  | .shown | .refused _ => false

/-! ## Words and keys -/

/-- `$text` split at its blanks. -/
def splitGo : List Char → List Char → List String
  | [], cur => if cur.isEmpty then [] else [String.ofList cur.reverse]
  | c :: cs, cur =>
    if c = ' ' then (if cur.isEmpty then [] else [String.ofList cur.reverse]) ++ splitGo cs []
    else splitGo cs (c :: cur)

def words (text : String) : List String := splitGo text.toList []

def starts (text pre : String) : Bool := pre.toList.isPrefixOf text.toList

def join (a b : String) : String := if a = "" then b else a ++ " " ++ b

def joined (ws : List String) : String := ws.foldl join ""

def lower (c : Char) : Bool := 'a' ≤ c && c ≤ 'z'

def digit (c : Char) : Bool := '0' ≤ c && c ≤ '9'

/-- `^[a-z][a-z0-9 -]*$`, what `_dot_record` looks up at all. -/
def keyOk (key : String) : Bool :=
  match key.toList with
  | [] => false
  | c :: cs => lower c && cs.all fun d => lower d || digit d || d = ' ' || d = '-'

def sameGo : List Char → List Char → Bool
  | [], [] => true
  | a :: as, b :: bs => Nat.beq a.toNat b.toNat && sameGo as bs
  | _, _ => false

/-- `a = b`, letter by letter: the kernel checks it faster. -/
def same (a b : String) : Bool := sameGo a.toList b.toList

/-- `_dot_record KIND KEY`: the first `KIND` record with that key. -/
def record (l : List Row) (key : String) : Option Row :=
  if keyOk key then l.find? fun r => same r.key key else none

/-- Some record's key is `key`, or starts with it and a blank. -/
def someKey (l : List Row) (key : String) : Bool :=
  l.any fun r => starts (r.key ++ " ") (key ++ " ")

/-! ## Resolving a spelling -/

/-- `_dot_longest`: at most `fuel` more words, `key` and `i` so far. -/
def longestGo (l : List Row) :
    Nat → String → Nat → String × Nat → List String → String × Nat
  | 0, _, _, best, _ => best
  | _, _, _, best, [] => best
  | fuel + 1, key, i, best, w :: ws =>
    let key := join key w
    if someKey l key then
      let best := match record l key with
        | some r => if r.a = "" then best else (r.a, i + 1)
        | none => best
      longestGo l fuel key (i + 1) best ws
    else best

def longest (l : List Row) (ws : List String) : String × Nat :=
  longestGo l 6 "" 0 ("", 0) ws

/-- `_BEST`, `_BEST_LEN`, the command whose effect decides the lock, and
`_CMD_SPELLED` and `_CMD_LEN`, whose options are checked. -/
structure Built where
  run : String
  used : Nat
  command : Option Row
  spelled : String × Nat
  deriving DecidableEq

/-- `_dot_built`. -/
def built (t : Tables) (ws : List String) : Built :=
  let c := longest t.commands ws
  let r := longest t.runs ws
  let s := (joined (ws.take c.2), c.2)
  if r.2 < c.2 then ⟨c.1, c.2, record t.commands s.1, s⟩ else ⟨r.1, r.2, none, s⟩

/-- Word `n`, empty when there is none. -/
def word (ws : List String) (n : Nat) : String := ws.getD n ""

/-- No word there, or an option. -/
def noVerb (w : String) : Bool := w = "" || starts w "-"

def nothing : Built := ⟨"", 0, none, ("", 0)⟩

/-- `_dot_resolve`. -/
def resolve (t : Tables) (ws : List String) : Built :=
  let d := word ws 0
  let dom := record t.domains d
  let bare := (dom.map (·.b)).getD ""
  let b := built t ws
  if 0 < b.used then b
  else if noVerb (word ws 1) then
    if bare ≠ "" then ⟨bare, 1, none, ("", 0)⟩
    else
      let b := built t [d, (dom.map (·.a)).getD ""]
      if 0 < b.used then { b with used := 1 } else nothing
  else match record t.objects (join d (word ws 1)) with
    | some o =>
      if noVerb (word ws 2) then
        let b := built t [d, word ws 1, o.a]
        if 0 < b.used then { b with used := 2 } else nothing
      else nothing
    | none =>
      if bare ≠ "" && !someKey t.commands (join d (word ws 1)) then ⟨bare, 1, none, ("", 0)⟩ else nothing

/-- `_dot_lock_domain`: a write takes its domain's lock. -/
def lockOf (t : Tables) (domain : String) (b : Built) : Option String :=
  match b.command with
  | some r =>
    if (r.b = "write" || r.b = "destructive") && (record t.nolocks r.key).isNone then some domain
    else none
  | none => none

/-! ## Options (N18, `lib/dot/options.sh`) -/

/-- `_dot_flag_known`: whether `w` is an option of the command `key`, and
then whether the word after it is its value. -/
def optionKnown (t : Tables) (key w : String) : Option Bool :=
  let name := w.toList.takeWhile (· ≠ '=')
  if [['-', 'h'], ['-', '-', 'h', 'e', 'l', 'p'], ['-', 'v'], ['-', '-', 'v', 'e', 'r', 'b', 'o', 's', 'e']].contains name
  then some false
  else match t.options.find? fun r =>
      same r.key key && (name == '-' :: '-' :: r.a.toList || (r.b ≠ "" && name == '-' :: r.b.toList)) with
    | some r => some (r.c ≠ "" && !w.toList.contains '=')
    | none => if (record t.runs (key ++ " " ++ String.ofList name)).isSome then some false else none

/-- `_dot_common_option`: the options every command takes. They become
variables, and the command does not see them. -/
def common (w : String) : Bool := ["-q", "--quiet", "--plain", "--no-color", "--no-motion"].contains w

/-- `_dot_take_common`, word by word. `skip`: the next word is a value.
`pass`: the first plain word ends the command's own words. -/
def keptGo (t : Tables) (key : String) (pass : Bool) : Bool → List String → List String
  | _, [] => []
  | true, w :: ws => w :: keptGo t key pass false ws
  | false, w :: ws =>
    if w = "--" then w :: ws
    else if starts w "-" && w ≠ "-" then
      match optionKnown t key w with
      | none => if common w then keptGo t key pass false ws else w :: keptGo t key pass false ws
      | some takes => w :: keptGo t key pass takes ws
    else if pass then w :: ws
    else w :: keptGo t key pass false ws

/-- `_dot_take_common`: `args` without the options every command takes. -/
def kept (t : Tables) (key : String) (args : List String) : List String :=
  keptGo t key (((record t.passes key).map (·.a)).getD "" = "words") false args

/-- `_dot_check_options` meets an option it must refuse: one that is not
declared, or one without its value. `skip`: the next word is a value.
`pass`: the first plain word ends the command's own words. -/
def meetsUnknown (t : Tables) (key : String) (pass : Bool) : Bool → List String → Bool
  | takes, [] => takes
  | true, _ :: ws => meetsUnknown t key pass false ws
  | false, w :: ws =>
    if w = "--" then false
    else if starts w "-" && w ≠ "-" then
      match optionKnown t key w with
      | none => true
      | some takes => meetsUnknown t key pass takes ws
    else if pass then false
    else meetsUnknown t key pass false ws

/-- `_dot_check_options`: `dot key args...` exits 64. -/
def refuses (t : Tables) (key : String) (args : List String) : Bool :=
  match record t.passes key with
  | some r => r.a ≠ "options" && meetsUnknown t key (r.a = "words") false args
  | none => meetsUnknown t key false false args

/-- `_dot_domain_command`: whose options the domain word alone takes. -/
def ownCommand (t : Tables) (d : String) : String :=
  let verb := (((record t.defaults d).orElse fun _ => record t.domains d).map (·.a)).getD ""
  if (record t.commands (d ++ " " ++ verb)).isSome then d ++ " " ++ verb else d

/-- `_dot_check_words`, first half: the words without the common options. -/
def tidy (t : Tables) (ws : List String) (b : Built) : List String :=
  let n := max 1 b.used
  let key := if b.spelled.1 ≠ "" then b.spelled.1 else ownCommand t (word ws 0)
  ws.take n ++ kept t key (ws.drop n)

/-- `_dot_check_words`, for what `_dot_resolve` chose. -/
def badOption (t : Tables) (ws : List String) (b : Built) : Bool :=
  if b.spelled.1 ≠ "" then
    refuses t b.spelled.1 (ws.drop (if b.command.isSome then b.used else b.spelled.2))
  else starts (word ws 1) "-" && refuses t (ownCommand t (word ws 0)) ws.tail

/-! ## Help -/

/-- `--help` or `-h`, before any `--`. -/
def helpFlag (ws : List String) : Bool :=
  (ws.takeWhile (· ≠ "--")).any fun w => w = "--help" || w = "-h"

/-- The words before `--` that are no options. -/
def spelledWords (ws : List String) : List String :=
  (ws.takeWhile (· ≠ "--")).filter fun w => !starts w "-"

/-- `^[a-z][a-z0-9-]*$` -/
def plainWord (w : String) : Bool :=
  match w.toList with
  | [] => false
  | c :: cs => lower c && cs.all fun d => lower d || ('0' ≤ d && d ≤ '9') || d = '-'

/-- `_dot_entry_takes`: the entry behind `key` runs words its table lacks. -/
def entryTakes (t : Tables) (key w : String) : Bool :=
  let domain := word (words key) 0
  match (record t.domains key).orElse fun _ => record t.objects key with
  | some r =>
    starts r.b "@" && match record t.entries domain with
      | some e => key = domain && (words e.a).contains w
      | none => true
  | none => false

/-- `_dot_help_verb_known`, from the longest run of words down. -/
def verbKnownGo (t : Tables) (ws : List String) : Nat → Bool
  | 0 => true
  | n + 1 =>
    let key := joined (ws.take (n + 1))
    if (record t.commands key).isSome then true
    else if (record t.objects key).isSome || (record t.domains key).isSome then
      let next := word ws (n + 1)
      ws.length ≤ n + 1 || !plainWord next || someKey t.legacy (join key next) || entryTakes t key next
    else verbKnownGo t ws n

def verbKnown (t : Tables) (ws : List String) : Bool := verbKnownGo t ws ws.length

/-- The shortcut `w`, as the words it stands for. -/
def shortcut (t : Tables) (w : String) : Option (List String) :=
  match record t.aliases w with
  | some r => if r.a = "shortcut" then some (words r.b) else none
  | none => none

/-- `_dot_help_spelling`: some leading run of words is a spelling. -/
def helpSpelling (t : Tables) (ws : List String) : Bool :=
  let ws := match shortcut t (word ws 0) with
    | some target => target ++ ws.tail
    | none => ws
  (List.range ws.length).any fun n =>
    let key := joined (ws.take (n + 1))
    [t.commands, t.objects, t.domains].any fun l => (record l key).isSome

def infixOf (p : List Char) : List Char → Bool
  | [] => p.isEmpty
  | c :: cs => p.isPrefixOf (c :: cs) || infixOf p cs

/-- `[[ "$text" == *"$term"* ]]` with nocasematch, on ASCII. -/
def mentions (text term : String) : Bool :=
  infixOf (term.toList.map Char.toLower) (text.toList.map Char.toLower)

/-- `_dot_help_search`. -/
def searchFinds (t : Tables) (term : String) : Bool :=
  (t.commands.any fun r => mentions (r.key ++ " " ++ r.c) term) || t.aliases.any fun r => mentions r.key term

/-- `show_help`. -/
def showHelp (t : Tables) (args : List String) : Outcome :=
  let topic := word args 0
  if ["", "all", "--all", "--json"].contains topic then .shown
  else if t.topics.contains (if topic = "version" || topic = "-V" then "--version" else topic) then .shown
  else if searchFinds t topic then .shown
  else .refused 64

/-! ## The whole command line -/

/-- `_dot_version_ge` -/
def versionGe (a b : Nat × Nat × Nat) : Bool :=
  b.1 < a.1 || (a.1 = b.1 && (b.2.1 < a.2.1 || (a.2.1 = b.2.1 && b.2.2 ≤ a.2.2)))

def number (cs : List Char) : Nat := cs.foldl (fun n c => n * 10 + (c.toNat - '0'.toNat)) 0

def dots : List Char → List Char → List Nat
  | [], cur => [number cur.reverse]
  | c :: cs, cur => if c = '.' then number cur.reverse :: dots cs [] else dots cs (c :: cur)

def version (text : String) : Nat × Nat × Nat :=
  let ns := dots text.toList []
  (ns.getD 0 0, ns.getD 1 0, ns.getD 2 0)

/-- `dot help TERM...` for a spelling: shown, or 127 for an unknown verb;
`none` when it is a search term. Its own `--help` is the overview. -/
def helpTerm (t : Tables) (ws : List String) : Option Outcome :=
  let first := word ws 0
  if first = "--help" || first = "-h" then some .shown
  else if (record t.domains first).isSome || (shortcut t first).isSome then
    if !verbKnown t ws then some (.refused 127)
    else if helpSpelling t ws then some .shown else none
  else none

/-- `_dot_run` and `_dot_unknown`: no plugin entry, so the route table, a
user command, or nothing. -/
def runRoute (t : Tables) (user : String → Bool) (isDom : Bool) (cmd : String) (args : List String)
    (lock : Option String) : Outcome :=
  match (t.routes.find? (·.1 = cmd)).map (·.2) with
  | some "help" => showHelp t args
  | some "version" => .shown
  | some m => if m = "manual" then .module m args lock else .module m (cmd :: args) lock
  | none =>
    if user cmd && !isDom then .user cmd args
    else if isDom && noVerb (word args 0) then .shown
    else .refused 127

/-- After the names are resolved: `argv` starts with `@domain` or a route.
`again` is `exec dot help NAME`. -/
def finish (t : Tables) (user : String → Bool) (again : List String → Outcome) (isDom : Bool)
    (argv : List String) (lock : Option String) : Outcome :=
  let cmd := word argv 0
  let args := argv.tail
  if starts cmd "@" then
    let domain := String.ofList (cmd.toList.drop 1)
    if helpFlag args then again ["help", domain] else .entry domain args lock
  else
    let route := (t.routes.find? (·.1 = cmd)).map (·.2)
    if route.isSome && route ≠ some "help" && helpFlag args then again ["help", cmd]
    else runRoute t user isDom cmd args (if helpFlag args then none else lock)

/-- `_dot_stop_unbuilt`: a planned command, or a word that is no verb of its
object. -/
def stops (t : Tables) (isDom : Bool) (ws : List String) : Bool :=
  let k2 := join (word ws 0) (word ws 1)
  (isDom && word ws 1 ≠ "" &&
      ((record t.commands (k2 ++ " " ++ word ws 2)).isSome || (record t.commands k2).isSome)) ||
    (!noVerb (word ws 2) && !someKey t.legacy k2 &&
      match record t.objects k2 with
      | some o => !starts o.b "@"
      | none => false)

/-- `_dot_spelled` for the words of a domain. -/
def domain (t : Tables) (user : String → Bool) (again : List String → Outcome) (ws : List String) :
    Outcome :=
  let d := word ws 0
  if helpFlag ws && !verbKnown t (spelledWords ws) then .refused 127
  else if helpFlag ws && helpSpelling t (spelledWords ws) then .shown
  else
    let b := resolve t ws
    let tidied := tidy t ws b
    if b.run ≠ "" then
      if badOption t tidied b then .refused 64
      else finish t user again true (words b.run ++ tidied.drop b.used) (lockOf t d b)
    else if stops t true ws then .refused 127
    else if badOption t tidied b then .refused 64
    else
      let bare := ((record t.domains d).map (·.b)).getD ""
      finish t user again true (if starts bare "@" then bare :: tidied.tail else tidied) none

/-- `_dot_spelled` for `dot help TERM...`. -/
def help (t : Tables) (user : String → Bool) (again : List String → Outcome) (ws : List String) :
    Outcome :=
  let b := resolve t ws
  if b.run ≠ "" then finish t user again false (words b.run ++ ws.drop b.used) none
  else if stops t false ws then .refused 127
  else (helpTerm t ws.tail).getD (finish t user again false ws none)

/-- `_dot_old_used` for a word of a domain (`dot ai dashboard`): an old one
stops when it is removed, or from its release on. -/
def oldWordStops (t : Tables) (ws : List String) : Bool :=
  !noVerb (word ws 1) &&
    match record t.aliases (word ws 0 ++ " " ++ word ws 1) with
    | some r => r.a = "removed" || versionGe t.version (version r.c)
    | none => false

/-- One start of `bin/dot`, after `-v` is taken off. -/
def start (t : Tables) (user : String → Bool) (again : List String → Outcome) (ws : List String) :
    Outcome :=
  let first := word ws 0
  let own := if first = "help" || first = "version" then first :: kept t first ws.tail else ws
  let plain := if first = "help" && 1 < own.length then help t user again own
    else finish t user again false own none
  if first = "" then .shown
  else if starts first "@" then .refused 127
  else if (record t.domains first).isSome then
    if oldWordStops t ws then .refused 127 else domain t user again ws
  else match record t.aliases first with
    | some r =>
      if r.a = "shortcut" then domain t user again (words r.b ++ ws.tail)
      else if r.a = "removed" || versionGe t.version (version r.c) then .refused 127
      else plain
    | none => plain

def step (t : Tables) (user : String → Bool) (again : List String → Outcome) (ws : List String) :
    Outcome :=
  let first := word ws 0
  if first = "-V" || first = "--version" then .shown
  else start t user again (if first = "-v" then ws.tail else ws)

/-- `dot WORD...`. It starts itself again at most once, for `dot help NAME`,
which starts nothing. -/
def dispatch (t : Tables) (user : String → Bool) (ws : List String) : Outcome :=
  step t user (step t user fun _ => .refused 70) ws

def noUser : String → Bool := fun _ => false

end Dotfiles.Dispatch
