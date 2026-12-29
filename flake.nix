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
        # The tools dot itself runs; the other packages declare the same ones.
        runtimeTools = with pkgs; [
          bash
          chezmoi
          coreutils
          curl
          findutils
          gawk
          git
          gnugrep
          gnused
          jq
          python3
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
          nativeBuildInputs = with pkgs; [ bash gnumake makeWrapper python3 ];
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
            # What dot calls, after the user's own tools: a Nix system may
            # have none of them on PATH.
            rm "''${out:?}/bin/dot"
            makeWrapper "$out/lib/dotfiles/bin/dot" "$out/bin/dot" \
              --suffix PATH : "${pkgs.lib.makeBinPath runtimeTools}"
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

        # `nix flake check` uses the package as somebody with nothing else
        # installed: the version, dot doctor, the man page and a completion.
        checks.dot = pkgs.runCommand "dot-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
          dot=${self.packages.${system}.dot}
          export PATH="$dot/bin:$PATH"
          bash ${self}/tools/ci/check-installed-dot.sh nix ${self.packages.${system}.dot.version} "$dot/bin/dot"
          test -s "$dot/share/man/man1/dot.1.gz"
          test -s "$dot/share/zsh/site-functions/_dot"
          touch "$out"
        '';

        # The home-manager module without home-manager, which would be one
        # more input: evaluated beside a stand-in for the one option it sets.
        checks.home-module =
          let
            packages = settings: (pkgs.lib.evalModules {
              specialArgs = { inherit pkgs; };
              modules = [
                self.homeManagerModules.default
                {
                  options.home.packages = pkgs.lib.mkOption {
                    type = pkgs.lib.types.listOf pkgs.lib.types.package;
                    default = [ ];
                  };
                }
                settings
              ];
            }).config.home.packages;
          in
          assert packages { } == [ ];
          assert packages { programs.dot.enable = true; } == [ self.packages.${system}.dot ];
          pkgs.runCommand "dot-home-module-check" { } ''
            touch "$out"
          '';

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
    )
    // {
      # `programs.dot.enable = true;` in a home-manager configuration installs
      # the CLI. The files in the home stay chezmoi's.
      homeManagerModules.default = { config, lib, pkgs, ... }: {
        options.programs.dot = {
          enable = lib.mkEnableOption "the dot command line";
          package = lib.mkOption {
            type = lib.types.package;
            default = self.packages.${pkgs.stdenv.hostPlatform.system}.dot;
            defaultText = lib.literalExpression "dotfiles.packages.\${system}.dot";
            description = "The dot package to install.";
          };
        };
        config = lib.mkIf config.programs.dot.enable {
          home.packages = [ config.programs.dot.package ];
        };
      };
    };
}
