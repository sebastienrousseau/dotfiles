/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau

  Writes what the proved models answer to `vectors/*.tsv`. The tests in
  tests/unit/proofs/ replay each file against the real functions, so a model
  and the code it stands for cannot drift apart unnoticed.
-/
import Vectors.Dispatch
import Vectors.Download
import Vectors.Generations
import Vectors.Listing
import Vectors.Lock
import Vectors.Policy
import Vectors.Quote
import Vectors.Setup

def write (name : String) (rows : Vectors.Rows) : IO Unit := do
  IO.FS.writeFile s!"vectors/{name}.tsv" (String.join (rows.map fun r => "\t".intercalate r ++ "\n"))
  IO.println s!"{name}: {rows.length}"

def main : IO Unit := do
  write "download" DownloadVectors.rows
  write "installer" DownloadVectors.installer
  write "quote" QuoteVectors.rows
  write "policy" PolicyVectors.rows
  write "policy-closed" PolicyVectors.closed
  write "policy-hook" PolicyVectors.hooks
  write "policy-gateway" PolicyVectors.requests
  write "policy-budget" PolicyVectors.budgets
  write "generations-prune" GenerationVectors.pruned
  write "generations-settle" GenerationVectors.settled
  write "rollback" RollbackVectors.rows
  write "lock" LockVectors.rows
  write "setup-wait" SetupVectors.waits
  write "setup-beside" SetupVectors.besides
  write "setup-run" SetupVectors.runs
  write "setup-state" SetupVectors.states
  write "setup-prepare" SetupVectors.prepared
  write "listing" ListingVectors.rows
  write "dispatch" DispatchVectors.rows
