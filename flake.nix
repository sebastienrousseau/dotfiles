# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
{
  description = "Universal Dotfiles Reproducible Environment";
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, flake-utils, sops-nix, ... }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };
        commonBuildInputs = with pkgs; [
          # Core Shells
          zsh
          fish
          nushell

          # Prompt & Navigation
          starship
          zoxide

          # Modern CLI Replacements
          eza
          bat
          fd
          ripgrep
          fzf
          yazi
          zellij

          # Dev tools
          neovim
          tmux
          git
          gh
          lazygit
          sops
          age

          # Neovim LSP & IDE Tooling
          lua-language-server
          nil # Nix LSP
          marksman # Markdown LSP
          taplo # Markdown linter
          stylua
          shellcheck
          shfmt
          nodePackages.typescript-language-server
          nodePackages.prettier

          # Configuration management
          chezmoi
          mise
          direnv
          nix-direnv

          # Advanced tools
          pueue
          wasmtime

          # Modern Terminal UI & AI (Charmbracelet + Productivity)
          gum
          glow
          mods
          pay-respects
          carapace
        ];
        linuxOnlyBuildInputs = with pkgs; [
          wl-clipboard
          xclip
        ];
      in
      {
        # The dot CLI, installed by the repository's own `make install`
        # (the release archive's Makefile), as Homebrew does. install-routes.yml
        # builds it and checks `dot --version` (WP-B3.6).
        packages.dot = pkgs.stdenv.mkDerivation {
          pname = "dot";
          version = (builtins.fromTOML (builtins.readFile ./defaults/.chezmoidata.toml)).dotfiles_version;
          src = self;
          nativeBuildInputs = with pkgs; [ bash gnumake python3 ];
          dontConfigure = true;
          dontBuild = true;
          # The build sandbox has no /usr/bin/env, and `make install` runs
          # bin/dot to stage the tree: point every script at the store's
          # interpreters first.
          postPatch = ''
            patchShebangs .
          '';
          installPhase = ''
            runHook preInstall
            make install PREFIX="$out"
            runHook postInstall
          '';
          meta = {
            description = "Declarative dotfiles CLI for macOS, Linux and WSL";
            homepage = "https://github.com/sebastienrousseau/dotfiles";
            changelog = "https://github.com/sebastienrousseau/dotfiles/blob/main/CHANGELOG.md";
            license = with pkgs.lib.licenses; [ asl20 mit ];
            mainProgram = "dot";
            platforms = pkgs.lib.platforms.unix;
          };
        };

        devShells.default = pkgs.mkShell {
          buildInputs =
            commonBuildInputs
            ++ pkgs.lib.optionals pkgs.stdenv.isLinux linuxOnlyBuildInputs;

          shellHook = ''
            if [ "''${DOTFILES_NIX_SHELL_BANNER:-0}" = "1" ]; then
              echo "🔮 Welcome to the declarative dotfiles shell!"
              echo "   Packages are provided strictly via Nix Flakes."
            fi
            # Only start starship if inside supported shell
            if [ -n "$ZSH_VERSION" ]; then
              eval "$(starship init zsh)"
            elif [ -n "$FISH_VERSION" ]; then
              starship init fish | source
            elif [ -n "$BASH_VERSION" ]; then
              eval "$(starship init bash)"
            fi
          '';
        };
      }
    );
}
