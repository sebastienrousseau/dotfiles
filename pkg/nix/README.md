<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Nix

The Nix packaging is not a separate recipe — it is the flake in
[`nix/flake.nix`](../../nix/flake.nix), kept there because Home Manager
consumes it directly.

| Output | What |
|---|---|
| `packages.<system>.dot-utils` | The tool environment (`pkgs.buildEnv` over ~23 CLI tools) |
| `packages.<system>.default` | Alias for `dot-utils` |
| `homeConfigurations` | Home Manager activation (guarded by `nix/home.nix` existing) |
| `devShells.default` | Contributor shell |

```sh
nix build ./nix#default
nix develop ./nix
```

The **root** `flake.nix` provides `devShells.default` (the `direnv`
shell) and `packages.dot`, the `dot` CLI installed by the repository's own
`make install`:

```sh
nix build .#dot && ./result/bin/dot --version
nix profile install github:sebastienrousseau/dotfiles#dot
```

With home-manager, add this repository to your flake's inputs as `dotfiles`,
then:

```nix
{
  imports = [ dotfiles.homeManagerModules.default ];
  programs.dot.enable = true;
}
```

This installs the command. The files in your home stay chezmoi's: run
`dot config init` or the installer for those. `dot-top` is not in the flake.

The package brings the tools `dot` calls (chezmoi, git, python3 and others),
behind your own on `PATH`. `install-routes.yml` runs `nix flake check` on every
release pull request, which builds it and uses it in an empty home. Not yet in nixpkgs; see
[`../../docs/packaging.md`](../../docs/packaging.md).
