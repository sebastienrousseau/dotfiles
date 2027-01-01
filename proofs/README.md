<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Proofs

Lean 4 proofs about the decisions `dot` and the installer make, with no
dependency beyond Lean, no `sorry` and no statement assumed.

## What this does and does not show

A theorem holds for every input, which a test cannot say. But it is about a
model of the code, not the shell, Python or Go code itself. Two things tie
them together:

- each model answers a set of inputs, committed in `vectors/`, and a test
  under `tests/unit/proofs/` replays them against the real function;
- CI builds the proofs again, runs the models again, and fails when the
  committed answers differ.

So an error in a model that no vector shows is possible.

What `apt`, Homebrew, `git`, `curl`, `chezmoi` or a model provider does
cannot be proved here. Where a theorem needs something from one of them, it
is a named assumption of that theorem. Bounds on work are counts of steps
under such assumptions; milliseconds are measured by CI, not proved.

## How much of the product

`FEATURES.tsv` has one line for each feature the product names: the domains,
objects, commands, options and old names of the command table, the rows of
[FEATURE-MATRIX.md](../docs/reference/FEATURE-MATRIX.md), the `[features]`
flags, and eighteen parts that are no single command, such as the installer
and the lock. A line gives the theorems, the vectors and the test.
`tools/ci/check-proof-coverage.py` fails when a feature has no line, or a line
names something that is not there, and asks Lean which axioms each theorem
rests on.

Every feature has a line, but the lines are not worth the same, and the
report counts them apart:

- **206 features have a theorem about a decision of their own**, such as which
  generation a rollback restores. All eighteen parts are among them.
- **90 commands have a contract** and no theorem of their own: they only
  read. `Reads` gives for each what it needs, and a test runs the real
  command where all is there, where only that is there, where each part of it
  is missing, and with an option that does not exist. It leaves every file as
  it was, and its exit status says whether it worked. That is seen in those
  runs, not proved for all; what the command prints is tested elsewhere. What
  is proved is that no reading command is without a contract.
- **541 options and rows have a form**: what an option, a word or a variable
  makes of the answer of a command that only reads. `Forms` gives for each the
  kind of answer, a phrase that is in it and each file that it writes, and a
  test gives it to the real command, and the command again without its options:
  an option that is taken and does nothing is seen. Proved is that no option of
  such a command is left out unnoticed, that `--json` prints JSON and nothing
  else, and that what is refused writes nothing. `DryRuns` does the same for
  each command that changes something and offers a dry run: the preview leaves
  nothing, and the real run does something in the same home. `Options` has the
  options that are left: what each brings about is seen with it, and is not
  there without it. `Scenes` has the lines that people type, from the feature
  matrix: each with its exit status, a phrase of what it says and a phrase of
  what it changes.
- **196 have one only about the way there**: the command is reached with its
  arguments, a wrong word is refused, an old name is explained, a flag has the
  value the host gave it.

Each command that runs must be of one of the first two kinds: a new one fails
the check until it is.

A theorem about a decision of a feature is not a proof of the whole feature.

## What is proved

| Module | In short |
|---|---|
| `Dispatch`, `DispatchFacts` | Every command reaches its own handler with its arguments unchanged; an option it does not declare runs nothing and exits 64; an old name leads to a current one in one step; an unknown word, an unknown verb and a planned command run nothing and exit 127; help and the version only print |
| `Listing` | Help lists each built command once; completions offer every built command, and nothing that leads nowhere |
| `Setup` | A setup is ready by its deadline plus one turn of the wait, rendering, typing a password and a tail, whatever the network does; side by side is never slower than one after the other; every planned script has its turn, is started once, and starts only after what comes before it unless it is named to run beside it |
| `SetupState` | At every moment a script is finished or left; a failure is never lost; a success is not repeated until the script changes; no two setups run scripts at once |
| `Lock` | At most one command holds a lock, whatever the order of their steps; the lock of a command that died can be taken, that of a running one cannot |
| `Generations` | The list is complete, in one order, and a new generation is first; pruning keeps the newest and what an unfinished rollback needs; a rollback goes one further back each time, and its safety copy undoes it |
| `Rollback` | A rollback that reports success has put back exactly what was saved, but for a directory the apply made that is not empty; one that was killed is finished by running it again |
| `Download` | No script, release file, chezmoi or source is used unless its checksum or signature was right; only a signature check can be switched off, by name |
| `Quote` | What `dot secret export` prints is read back as the same value by POSIX shells, fish and Nushell |
| `Glob`, `Segments`, `Policy` | With a policy, an AI agent's call is allowed only when every part of it is allowed and none is denied; a denied command is found after any separator, inside `$( )` or a subshell, after `then` or `do`, and behind `sudo`, `env`, `xargs` or `bash -c`, whatever tool runs the line and in each way to read it (without backslashes, `$'…'`, redirections and quoted values); a path is judged by each of its names, and no search starts above a denied one; a policy that is broken or out of reach, a field that is no text and a missing answer deny; a spent budget blocks, and tokens without a price are said and block nothing; a denied folder covers everything below it |
| `Sandbox` | An agent never runs unconfined where the sandbox was asked for, unless `--no-sandbox` says so; `--no-network` leaves none open; hidden paths stay hidden, only planned ones are writable, and a secret reaches only its own agent |
| `Names` | An accepted name is one entry of its directory, never above it, and never read as an option |
| `Checks`, `Version` | The exit status says whether a check failed; every score is between 0 and 100, a repair never lowers it, and 100 means all passed; versions are ordered |
| `Posture`, `Export` | No answer is never a pass; only a fresh report signed by a trusted key is believed; the tool manifest has each installed version once |
| `Log` | An event is one line and reads back as given, less control characters; the value of a field named as a secret is never written; pruning drops only what is old, and keeps what is written meanwhile |
| `Merge` | Merging settings applies the whole patch and leaves every other key as it was |
| `Aliases`, `Flags` | Each alias file is read at most once, and only when its tier, ecosystem and bucket are on; a host's setting decides each flag |
| `Theme` | Text is made readable wherever white or black would be, and left alone if it is; a theme switch that is rolled back leaves every target as it was |
| `Consent` | A command that asks goes on only when it was told not to ask, or a person at a terminal said yes; no answer is never a yes and has a status of its own; a preview changes nothing |
| `Events`, `Prompt` | The last event decides an agent's state; a command always runs with the environment of its directory |
| `Source` | An update takes nothing the maintainer or GitHub did not sign, unless `DOTFILES_INSECURE=1` says so or the remote is someone else's and its owner asked for no check; no answer is a refusal; an older or unrelated commit is never an update; a refusal leaves everything as it was |
| `Profile` | The rules dot gives to macOS's `sandbox-exec`, the last that matches deciding: they grant what the Linux mounts grant; a hidden or protected path cannot be written or moved away; nothing can be started outside, and no other program's socket reached |
| `Uninstall` | A checkout is deleted exactly when all it holds is at the remote: no changed, new, ignored or hidden file, no stash, no commit that only a branch, a tag of yours, a detached HEAD or the reflog holds, in it or in a submodule at any depth; no answer from git keeps it; a command goes only when it is as dot wrote it |
| `Incident` | A suspend pauses every agent, each once, with all it started and parents first, and never the command itself; a resume wakes what dot had stopped and nothing else, never a process that got a used number |
| `Capture` | What an apply changes is saved before it runs: every path that `chezmoi status` names is in the generation as it was, or lies below a link or file that is, so a rollback that reports success undoes the whole apply; a line of the status that is not understood stops the apply |
| `Modes` | Where roles are enforced, no command starts under a profile the role may not use, whichever way it is asked for, and none under a profile that is not there; a checkpoint is the run it was made from; a new mode keeps the role and the sandbox |
| `Context` | Every line of `CLAUDE.md` that says something reaches the other agents, and after `apply`, `check` is content; another skill is replaced only with `--force`, and an install reaches every place or none |
| `Restore` | A `dot doctor restore --git` never costs a file that is only here: one git does not know, ignored ones and other checkouts too, that lies where a restored file goes, below it or above it stops the restore, and so does an edit hidden from git; changes git knows are in a stash first; no answer from git restores nothing |
| `Secret` | "Stored" is said only when the very value is there and its name listed; when a step fails the old value stays, whole; other secrets are not touched; a name never leaves the store's folder; a value of several lines is refused where the store gives back one, and one that the keychain's program cannot read whole; a keychain that keeps the old value is a failure, with or without a message |
| `Restore` | A `dot doctor restore --git` never costs a file that is only here: one git does not know, ignored ones and other checkouts too, that lies where a restored file goes, below it or above it stops the restore, on a disk that ignores case too, and so does an edit hidden from git; changes git knows are in a stash first; no answer from git restores nothing |
| `Cert` | A CA that is named is never replaced by the key in `~/.ssh`; a certificate is reported as removed only when the named CA revoked it |
| `Tools` | Old tool versions go only with `--yes`, in words that are all understood, and never the release `dot` runs from; mise gets the words as typed or nothing, each tool one plain word; a new project or plugin takes the place of nothing |
| `Top` | `dot top record` and `dot top report` run the program `dot-top` only when it knows the word; without it they say what to install, and no other word reaches it |
| `Sessions` | `dot session` and `dot ai send`: a name selects one session and never the one you are in; a command is saved word for word; a session is forgotten only when it ended; only lost ones start again, each once, and none unasked |
| `Starts` | `dot ai start` and `dot ai run`: a sandbox that was asked for is never lost, wherever the word stands; the task does not decide how the agent starts; no word of a prompt is lost; a one-shot goes only to an agent dot knows |
| `Fleet` | One bad or repeated entry in the hosts file stops the push before any machine is contacted; it is a success only when it was on every machine; no machine's name can be an option of `ssh`; a push to one machine with a word more sends nothing; a policy that could not be set is as it was |
| `Quiet` | `dot ui run` ends with the command's own status, and shows all that it printed when it fails |
| `Protect` | `dot security ... apply` changes nothing in a dry run or before you agreed; it says "set" only of what it read back, and it fails when the setting is off, or when it cannot be read and a command failed; the firewall is not switched on after a step that failed. After an apply that worked its own check passes, or it says what is left for you. `dot system settings apply` tries every setting, and says "complete" only when each was taken |
| `Machine` | `dot system update` tries every step and fails if one failed; it does not pull over work of yours, and no old tool version goes that may be the only one, nor when mise gives no answer. `clean` prunes only the caches of dot, and only when you agreed. What `schedule` says is planned is the job that is there. `icloud apply` replaces no folder that holds something |
| `Parts` | Eleven commands that report on several things end with 0 only when each was looked at and is good, or a warning; a part that failed, or that gave no answer, is never a success, whatever the others are. A part that is switched off takes no other with it, what `dot` needs is never off, and one that is switched on again is there |
| `Config` | `dot config`: `sync --check` changes nothing, and is refused beside `--pull`; `add` and `edit` hand on what was named or nothing; `save` commits only what you agreed to, never the words of an agent that failed; `init` runs nobody's repository without your word, and moves what was there aside; `import` writes only in the folders its question named |
| `Hooks` | `dot cli hook install` and `remove` change only dot's own entries in the settings of Claude, Gemini and Codex: yours stay, in their order, and so does a `notify` of your own |
| `Modules` | `dot cli install` costs you no file: what it replaces is put aside; `update` changes nothing of yours, all or nothing, and one that stops half way is undone; `remove` takes only what the module put there and no other module has or may have; `registry set` changes one line, which reads back as given |
| `AiTools` | `dot ai install` installs only what is missing, by name or after a yes; `update` moves a pin in both files or in neither, never back, and one that was killed is finished by the next; a failed installer is no success; `login` fails unless each tool you named is ready; a pattern is a file in the folder of patterns, whatever its name |
| `Whole` | A backup, a snapshot and an encrypted file are under their own name only when finished, and never over one that is there; a run that was cut short is no dead end; no backup holds the backups before it, and all else but caches and the bin is in it; a home in use can be saved |
| `Seal` | `dot secret new` and `key new` succeed only with an encrypted file there, never write over one, and leave nothing in the way when age fails; two SSH keys of different names go to two files; `dot secret edit` opens the file that `new` made |
| `Host` | `dot config profile set` sets the profile that is read afterwards and changes no other setting of this computer; a name that is neither offered nor in use is refused; `dot secret init` never replaces a key, tells chezmoi of it when it succeeds, and leaves the settings alone when it fails |
| `Caches` | `dot shell clean` removes the start-up code that shells keep from their tools and no other file, and says "cleared" only when none is left; after `dot shell update` each such file is of that run |
| `Fonts` | `dot theme font install` succeeds when every font you named is installed; one that fails stops no other and leaves the font you had; nothing is unpacked before its checksum is right; a word that is no font name stops all before anything is done |
| `Heal` | `dot doctor fix` succeeds only when each thing it found wrong is mended, declined by you or told to be yours; a fix is counted when the thing is right again; "healthy" is said when all is; a preview names what a run would try; the run after a full repair finds nothing |
| `Options` | Every option of every command that changes something is accounted for: by a case here, by a dry run, or by a theorem of its own |
| `Scenes` | A line that is refused changes nothing, and a name that is gone is answered with the one that took its place |
| `DryRuns` | Every command that offers a dry run is tried, and the preview leaves nothing but the index of modules it fetched and the log of a preview in the background |
| `Forms` | No option of a command that only reads is without a form or off the list of the open ones; `--json` prints JSON and nothing else; only fourteen commands write a file, in any form; what is refused writes nothing |
| `Reads` | Every command that only reads has a contract, and no command that changes something has one; it succeeds only when nothing that it needs is missing, and what it does not need cannot make it fail; an option that does not exist is refused by all but a question and an agent's hook |

## How much work

| What | Bound | Whatever |
|---|---|---|
| Finding a command (`Cost.resolve_is_bounded`) | 40 passes over the table; 22 is the most today | the number of commands and words |
| Drawing a prompt (`Prompt.prompt_waits_for_nothing`) | waits for no program; a command waits for one at most | the size of the repository |
| Merging settings (`Merge.merge_is_linear`) | one look for each key of the patch | the size of the user's file |
| Making a colour readable (`Theme.legible_is_bounded`) | 202 colours tried | the colour and the surface |
| Saving what an apply changes (`Capture.record_steps`) | for each line of the status, one look at each path there is, and one more | how the folders are nested |
| Being ready to work (`Setup.ready_within_300_seconds`) | 300 seconds | the network, and what is left for later |

The passes, the looks (of an apply too) and the colours are also counted in the real code, and
the counts compared. A pass reads the whole table, so a larger table still makes a pass
longer. No bound is proved for searching help, comparing files, pruning or
reading the plugin registry.

`Setup.ready_within_300_seconds` rests on three measured bounds, written as
its hypotheses: provisioning begins within 150 seconds, a turn of the wait
takes at most one, and rendering and the tail take at most 149 together. The
newcomer drill measures them. Nothing bounds how long the rest then takes in
the background.

`Table.lean` is the real command table, generated from `lib/dot/data` by
`tools/ci/gen_proof_table.py`, so these theorems are about what `dot` reads.

## What the models leave out

- **Lock:** a process id used again by another program; looking at a renamed
  link and taking it is one step.
- **Rollback:** full disks, directories that cannot be written and directories
  that are links. The order of the journal's writes is tested by killing the
  real program, in `test_generations_crash.sh` and
  `test_generations_crash_rollback.sh`.
- **Capture:** that `chezmoi status` names all the apply changes is chezmoi's
  word. What scripts change is not in it, nor are sockets and pipes. A name
  with a tab at an end is refused too, which is tested, not proved.
- **Policy:** the guard's own list is a yes or no from outside. A missing
  policy file allows on purpose, and only that list then applies; with no
  dot-policy either, nothing does. How a command hides itself further (a
  variable, a pattern the shell fills in, `cd` and then a bare name, a script
  file, `ssh`) is not looked into. Where links lead is a list of names from
  outside; that the program finds it is tested on a real disk, not proved. So
  is the refusal of a part with more than a hundred possible starts.
- **Sandbox:** what is asked of bubblewrap is proved; that it and the kernel
  do it is not. Of macOS it is taken that the last rule that matches decides;
  CI tries the same rows with `sandbox-exec` on a Mac. That the list of hidden
  paths names every secret is not proved, and a path that is not there yet is
  hidden or protected on macOS only.
- **Downloads:** SHA-256, `cosign` and `git` signatures are taken to be sound.
- **Source:** which commit follows which is `git`'s answer. The user's own
  commits are put on top by `git rebase`, which is tested, not modelled. That a
  remote is someone else's is read from its address.
- **Uninstall:** a remote-tracking branch, and a release tag the maintainer
  signed, are taken to be at the remote. Commits that nothing in git names any
  more, and local settings of the checkout, are not looked for. chezmoi's
  configuration, dot's caches, state and logs go by design; that the age key
  stays is tested, not proved.
- **Log:** an event written between the last read and the rename of a prune.
- **Theme:** the walk through lighter and darker colours is a list from
  outside, and luminance is rounded to twelve places.
- **Dispatch:** words holding `|` or a line break.
- **Consent:** what a command does after a yes, and that `gum` answers 0 only
  for a yes. `dot doctor fix` takes `DOTFILES_NONINTERACTIVE=1` as `--force`,
  as its help says.
- **Aliases, Flags:** what a flag turns on is up to the template that reads it.
- **Prompt:** starship and mise are taken to answer for the directory they
  were asked about.
- **Incident:** `ps` is taken to tell the truth, and a process number to be
  one process at a time. On a Mac a birth is known to the second. A process
  can still end between the look at its birth and the signal.
- **Modes:** how a profiles file is written is up to `jq`. What a profile
  limits is told to the agent; the sandbox holds it, not the profile.
- **Context:** what counts as a comment, title or `---` is decided by the
  test's lines, and a skill copy that fails half way is tested, not proved.
- **Restore:** on a disk that takes `A` and `a` for one name, two names that
  differ only so are not seen as a clash. The time it takes is not bounded
  here. What git puts in the stash is git's word.
- **Secret:** that an item of the macOS keychain gets a new date when, and only
  when, its value changes; `test_secrets_keychain_real.sh` tries it with a real
  keychain on GitHub's Macs, and the rows here use a stand-in. That `pass`
  keeps the old value when it fails is `pass`'s own doing.
- **Restore:** whether the disk takes `A` and `a` for one name is what git found
  when it made the checkout (`core.ignorecase`). There, a name with more than
  plain ASCII in it could be any name, so it can stop a restore that would have
  cost nothing. The time it takes is not bounded here. What git puts in the
  stash is git's word.
- **Cert:** what `step` and `ssh-keygen` do; they are taken at their word.
- **Tools:** which versions nobody uses, and what is done with a tool, is up to
  mise. What `dot cli new` writes in the command tables is tested, not
  modelled.
- `Sessions.lean` takes from tmux and herdr-core that `=NAME:` is that session,
  and what they answer when they are asked what is live. The test plays both;
  no real terminal is started or stopped by it.
- `Starts.lean` ends where the agent starts. A plain `dot ai start PROGRAM`
  also starts a program that is not in the list of agents, in the sandbox.
- **Fleet:** what `ssh` and the machine at the other end do, and how many are
  asked at once; ssh's own status is taken at its word. The rows ask one
  machine after the other.
- **Protect:** what the setting reads as is the word of `ufw`, `gsettings`,
  `resolvectl` or macOS, played by the test; no real Mac was asked. A setting
  that only root can read is called "not confirmed", never "set". Without
  `sudo`, `dot system settings apply` on Linux changes nothing, says so and
  ends well.
- **Machine:** what `git`, `mise`, `systemctl` and `launchctl` answer is taken
  at their word, and the test plays them; no real Mac was asked. A branch with
  no upstream counts as one with nothing to push. What a step of the update
  does once it runs is tested, not proved.
- **Parts:** the other `check`, `verify` and `status` commands: their exit
  status is tested, not compared with the model. That each of the eleven looks
  at all it should is up to its tests too.
- **Config:** what `chezmoi`, the editor and the agent do. That a path is
  absolute and plainly spelled is looked at, not where a link in it leads.
- **Hooks:** that the settings are valid JSON; a file that is not is left alone,
  which is tested, not proved. Codex's file is read line by line, so a `notify`
  over several lines is not seen as dot's.
- **Modules:** full disks. That chezmoi writes the files of the module and no
  other is chezmoi's word, played by the test: fetching and signatures are
  `Download`'s and the registry tests' part.
- **AiTools:** what an installer, mise or a login does. When a failed update
  cannot write the old pin back (a full disk), it says so; that is not modelled.
- **Whole:** what tar and age write. A disk that loses what it was given is
  not modelled, nor a file somebody else gives the same name in the instant
  between the check and the move on a disk without hard links.
- **Seal:** that age encrypts well, and whether the encrypted file that is
  there already holds the key you name: only its name is compared, and the
  command says so.
- **Caches:** whether a tool gives start-up code: one that fails is named, its
  shell asks it again at the next start, and the command still succeeds. A
  cache folder you cannot list looks empty, and so "cleared".
- **Fonts:** what Homebrew does, and a power cut while the files of one font
  are moved: each file is whole, but some may be the older ones.
- **Heal:** whether a tool that its installer says is there runs, which
  broken links you still want (each is asked about, and the log keeps where it
  led), and files that chezmoi still lists as different after an apply that
  succeeded: those are named and do not fail the command.
- **Forms:** that the whole answer is right: one phrase of it is looked for.
  For an option, `Options` has one phrase that is there with it and not
  without it, which is not all that the option does.
- **Reads:** whether what a command prints is right. The home of the test has
  stand-ins for `tmux`, `curl`, `systemctl` and the like. A machine without one
  fault and a signed posture report are not among them, so `dot doctor check`,
  `dot fleet posture show` and `dot fleet posture verify` are seen only to
  fail there. The gateway's key comes from the environment, not from its
  file, `dot secret export` is left to `Quote`, and the lock file that
  `dot config export` keeps in the runtime folder where `flock` is
  installed is not in the runs. `dot cli show` keeps the module list that it
  fetched, in the cache.

## The Rust programs

The theorems above are about models. The decisions of the two terminal
programs are proved from the code itself: Google's
[Anneal](https://github.com/google/anneal) takes the MIR that the Rust
compiler makes of the real `decide.rs`, and Lean checks the proofs against
that. No model lies between, so no vectors are needed.

Every `pub const fn` of both files is proved, 44 in all. `anneal/units.tsv`
says which file each unit reads, and `Spec.lean` in the unit's folder says in
Lean what must hold:

| Unit | In short |
|---|---|
| `ai-decisions` | Nothing passes unasked but with full access, or a read or an edit inside the project where edits are allowed; a file on disk never gives full access; "this time" never becomes "from now on"; no letter allows anything before 700 ms in sight and 300 ms of quiet; what a click may do, which message goes next and which state is shown |
| `ai-layout` | Pinned threads stand first and settled ones last of their kind; the panel, the head and the foot take no more room than there is; of two screens that change one thread, neither loses the change of the other |
| `ai-numbers` | Every size, share and position of `dot ai` is between its limits, whatever the window and the list; a limit is reached exactly when as much was used |
| `ui` | The same for the lists and bars of `dot-ui`: the cursor stays in the list and in sight, a bar is full only at the end, and a hidden state is not shown |

Each function returns for every argument: none panics or runs for ever. The
proofs use no `sorry` and no axiom beyond Lean's own three.

What this leaves open:

- **Only `decide.rs`.** What the programs hand to these functions, and what
  they do with the answer, is tested, not proved.
- **64 bits.** The code is taken for x86-64 Linux, where a `usize` has 64
  bits, and compiled without overflow checks, as in a release.
- **Large numbers.** `percent` (`dot ai`) and `filled` (`dot-ui`) are exact
  while a hundred times, or 24 times, the number fits in 64 bits; above that
  they may be one too large, and stay within their limits. That
  `kept_in_place` keeps the lines in place is claimed only where the sum fits
  in 64 bits. That `first_shown` of `dot-ui` keeps the cursor in sight is
  claimed for a list of at least one row and a cursor below the largest
  number.
- **Trust.** Anneal is alpha software. Its account of what MIR means, the
  compiler and Lean's kernel are taken as right.

`tools/ci/anneal.sh` proves all of it, and says so when the one version it
knows is not installed. `--wrong` puts the faults of each `wrong.tsv` into the
code and expects every proof to notice; `--fast` is a quick check and no
proof. The workflow `anneal.yml` reports and blocks nothing. A test that does
block needs no Anneal: a `pub const fn` that has neither a theorem nor a
reason in `anneal/not-proved.tsv` fails it.

## Running it

```sh
make proofs       # build the proofs, check their coverage and the vectors
make proof-check  # the checks that need no Lean
bash tools/ci/anneal.sh  # prove the Rust programs, with Anneal
```

`make proofs` needs [elan](https://github.com/leanprover/elan), which installs
the Lean version in `lean-toolchain`. To change a modelled function, change
its model too, run `make proofs`, and commit the new vectors.

A new command, option, flag or row of the feature matrix needs a line in
`FEATURES.tsv`. `python3 tools/ci/check-proof-coverage.py --add` writes the
routing lines; name a theorem of its own where the feature decides something.
