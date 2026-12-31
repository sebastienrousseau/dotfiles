# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  bash,
  chezmoi,
  coreutils,
  curl,
  findutils,
  gawk,
  git,
  gnugrep,
  gnused,
  jq,
  python3,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "dotfiles-cli";
  version = "0.0.0";

  src = fetchurl {
    url = "https://github.com/sebastienrousseau/dotfiles/releases/download/v${finalAttrs.version}/dot-${finalAttrs.version}.tar.gz";
    hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  };

  nativeBuildInputs = [
    makeWrapper
    python3
  ];

  # graphviz has bin/dot
  makeFlags = [
    "COMMAND=dot-cli"
    "PREFIX=${placeholder "out"}"
  ];

  # There is nothing to compile.
  dontBuild = true;

  postPatch = ''
    patchShebangs .
  '';

  # What the command calls, after the user's own tools.
  postInstall = ''
    rm "''${out:?}/bin/dot-cli"
    makeWrapper "$out/lib/dotfiles/bin/dot" "$out/bin/dot-cli" \
      --suffix PATH : ${
        lib.makeBinPath [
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
        ]
      }
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    HOME="$TMPDIR" "$out/bin/dot-cli" --version | grep -F "${finalAttrs.version}"
    runHook postInstallCheck
  '';

  meta = {
    description = "Declarative dotfiles CLI for macOS, Linux and WSL";
    homepage = "https://github.com/sebastienrousseau/dotfiles";
    changelog = "https://github.com/sebastienrousseau/dotfiles/blob/v${finalAttrs.version}/CHANGELOG.md";
    license = with lib.licenses; [
      asl20
      mit
    ];
    # Filled in by whoever submits it, after their entry in maintainer-list.nix.
    maintainers = [ ];
    mainProgram = "dot-cli";
    platforms = lib.platforms.unix;
  };
})
