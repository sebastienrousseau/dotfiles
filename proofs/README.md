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

## What is proved

| Module | In short |
|---|---|
| `Dispatch`, `DispatchFacts` | Every command reaches its own handler with its arguments unchanged; an old name leads to a current one in one step; an unknown word, an unknown verb and a planned command run nothing and exit 127 |
| `Listing` | Help lists each built command once; completions offer every built command, and nothing that leads nowhere |
| `Setup` | A setup is ready by its deadline plus one turn of the wait, rendering, typing a password and a tail, whatever the network does; side by side is never slower than one after the other; every planned script has its turn, is started once, and starts only after what comes before it unless it is named to run beside it |
| `SetupState` | At every moment a script is finished or left; a failure is never lost; a success is not repeated until the script changes; no two setups run scripts at once |

`Setup.ready_within_300_seconds` rests on three measured bounds, written as
its hypotheses: provisioning begins within 150 seconds, a turn of the wait
takes at most one, and rendering and the tail take at most 149 together. The
newcomer drill measures them. Nothing bounds how long the rest then takes in
the background.

`Table.lean` is the real command table, generated from `lib/dot/data` by
`tools/ci/gen_proof_table.py`, so these theorems are about what `dot` reads.

## Running it

```sh
make proofs       # build the proofs, write the vectors, check they are current
make proof-check  # check the generated data; needs no Lean
```

`make proofs` needs [elan](https://github.com/leanprover/elan), which installs
the Lean version in `lean-toolchain`. To change a modelled function, change
its model too, run `make proofs`, and commit the new vectors.
