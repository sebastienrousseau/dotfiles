/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Caches
import Vectors.Shared

/-! Which files of the shells' cache folders are cleared. -/

namespace CachesVectors
open Dotfiles.Caches Vectors

def names : List (Shell × String × List String) :=
  [(.zsh, "zsh", ["starship-init.zsh", "carapace.zsh", "mise-init.zsh.bin", "mise-init.zsh.zwc", "zcompdump", "my notes.zsh", "zsh",
      ".hidden.zsh", "x.bash", "fzf-init.zsh.old"]),
   (.bash, "bash", ["starship-init.bash", "thefuck-alias.bash", "mise-init.bash.bin", "history", "x.zsh"]),
   (.fish, "fish", ["starship-init.fish", "starship-init.bin", "mine.fish", "mine.bin"]),
   (.nushell, "nushell", ["starship.nu", "bash-aliases.nu", "history.txt"])]

/-- the command, the shell, a name in its folder, what it is, whether
removing is refused there; whether it stays, whether the command succeeds and
whether new caches were written -/
def rows : Rows :=
  bools.flatMap fun new => names.flatMap fun (shell, folder, l) => l.flatMap fun n =>
    [(Kind.file, "file"), (.folder, "folder"), (.brokenLink, "link")].flatMap fun (kind, k) => bools.map fun refuses =>
      let e : Entry := ⟨shell, n.toList, kind, false⟩
      let made : Entry := ⟨.zsh, "made-init.zsh".toList, .file, true⟩
      let r := if new then update (fun _ => refuses) [made] [e] else clean (fun _ => refuses) [e]
      [if new then "update" else "clean", folder, n, k, flag refuses, flag (r.1.contains e), flag r.2, flag (r.1.contains made)]

end CachesVectors
