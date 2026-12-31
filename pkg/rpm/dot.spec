# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
#
# RPM spec for the `dot` CLI from https://github.com/sebastienrousseau/dotfiles
# Build from a release tarball with:
#   rpmbuild -bb --define "pkg_version 0.2.570" --define "_sourcedir $PWD/dist" pkg/rpm/dot.spec

%{!?pkg_version: %define pkg_version 0.2.569}
# render-route.sh rpm writes dot-cli here for a distribution: Graphviz has dot.
%global command dot
# rpmbuild reads needs from the scripts' first lines. bin/dot.ps1 is there for
# whoever has PowerShell; dot does not need it.
%global __requires_exclude ^/usr/bin/pwsh

Name:           dotfiles-cli
Version:        %{pkg_version}
Release:        1%{?dist}
Summary:        Declarative dotfiles CLI for macOS, Linux, WSL, and PowerShell
License:        Apache-2.0 OR MIT
URL:            https://github.com/sebastienrousseau/dotfiles
Source0:        %{url}/releases/download/v%{version}/dot-%{version}.tar.gz
BuildArch:      noarch

BuildRequires:  make
Requires:       bash >= 3.2
Requires:       git >= 2.34
Recommends:     chezmoi
Recommends:     jq
Recommends:     zsh
Suggests:       fish
Suggests:       fzf

%description
dot is a cross-platform dotfiles control plane built on chezmoi, providing
diagnostics, security audits, themes, AI tool orchestration, and shell
configuration management.

%prep
%setup -q -n dot-%{version}

%build
# Shell framework; man pages and completions are pre-generated in the release archive.

%install
make install COMMAND=%{command} PREFIX=%{_prefix} DESTDIR=%{buildroot} DOCDIR=%{_pkgdocdir}
# %%license and %%doc below place these; drop make's copies so each ships once.
rm -rf %{buildroot}%{_pkgdocdir}

%check
DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 %{buildroot}%{_bindir}/%{command} --version | grep -F "%{version}"

%files
%license LICENSE-APACHE LICENSE-MIT
%doc README.md CHANGELOG.md
%{_bindir}/%{command}
%{_prefix}/lib/dotfiles
%{_mandir}/man1/dot*.1*
%{_datadir}/bash-completion/completions/%{command}
%{_datadir}/zsh/site-functions/_%{command}
%{_datadir}/fish/vendor_completions.d/%{command}.fish

%changelog
* Sat Dec 12 2026 Sebastien Rousseau <sebastienrousseau@users.noreply.github.com> - 0.2.569-1
- Initial native RPM spec for dotfiles-cli
