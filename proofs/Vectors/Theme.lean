/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

import Dotfiles.Theme
import Vectors.Shared

/-! Pairs of colours, and what a failed switch leaves. -/

namespace ThemeVectors

open Dotfiles.Theme Vectors

def channel : List Nat := [0, 40, 95, 118, 160, 200, 255]

def colours : List Rgb :=
  channel.flatMap (fun v => [(v, v, v), (v, 0, 0), (0, v, 0), (0, 0, v), (v, v, 40), (200, v, 255)]) ++
  (List.range 256).filterMap fun v => if v % 9 = 0 then some (v, v, v) else none

def text (c : Rgb) : String := s!"{c.1} {c.2.1} {c.2.2}"

/-- text, background, whether 7:1 is reached and 4.5:1 -/
def contrasts : Rows :=
  colours.flatMap fun a => [(0, 0, 0), (21, 28, 44), (90, 90, 90), (118, 118, 118), (214, 220, 240), (255, 255, 255)].map
    fun b => [text a, text b, flag (atLeast 7 (luminance a) (luminance b))]

def entry : Entry → String
  | .absent => "absent"
  | .file n => s!"file{n}"
  | .link n => s!"link{n}"

/-- targets, both files before, both after, both once undone -/
def undone : Rows :=
  let before : List Entry := [.absent, .file 1, .link 1]
  let after : List Entry := [.absent, .file 2, .link 2]
  [[], [0], [0, 1], [1, 0, 1]].flatMap fun targets =>
    before.flatMap fun a => before.flatMap fun b => after.flatMap fun c => after.map fun d =>
      let f (x y : Entry) : Files := fun p => if p = 0 then x else y
      let r := restore (f c d) (snapshot (f a b) targets)
      [String.intercalate " " (targets.map toString), s!"{entry a} {entry b}", s!"{entry c} {entry d}",
       s!"{entry (r 0)} {entry (r 1)}"]

end ThemeVectors
