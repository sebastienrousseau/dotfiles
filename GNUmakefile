# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# GNUmakefile — the Unix install contract for the `dot` CLI.
#
#   make                       build products: man page + completions into build/
#   make test                  (from Makefile) run the test suite
#   make install               install under $(PREFIX), default /usr/local
#   make uninstall             remove exactly what install placed
#   make DESTDIR=/tmp/stage install
#                              stage into a packaging root (deb/rpm/AUR/brew)
#
# GNU make reads this file in preference to Makefile; the developer
# tasks (test, lint, docs, sbom, ...) are included from Makefile so
# both sets of targets are available from `make`.
#
# Layout installed (FHS, relocatable via the variables below):
#   $(BINDIR)/dot                       -> $(LIBEXECDIR)/bin/dot (symlink)
#   $(LIBEXECDIR)/                      bin/ lib/ scripts/ share/ defaults/ ...
#   $(MANDIR)/man1/dot.1, dot-<domain>.1
#   $(BASHCOMPDIR)/dot
#   $(ZSHCOMPDIR)/_dot
#   $(FISHCOMPDIR)/dot.fish
#   $(DOCDIR)/{LICENSE-APACHE,LICENSE-MIT,README.md,CHANGELOG.md}

PREFIX ?= /usr/local
DESTDIR ?=
BINDIR ?= $(PREFIX)/bin
DATADIR ?= $(PREFIX)/share
MANDIR ?= $(DATADIR)/man
DOCDIR ?= $(DATADIR)/doc/dotfiles
LIBEXECDIR ?= $(PREFIX)/lib/dotfiles
BASHCOMPDIR ?= $(DATADIR)/bash-completion/completions
ZSHCOMPDIR ?= $(DATADIR)/zsh/site-functions
FISHCOMPDIR ?= $(DATADIR)/fish/vendor_completions.d
BUILDDIR ?= build
INSTALL ?= install
INSTALL_DATA ?= $(INSTALL) -m 0644
# Relative symlink target from $(BINDIR) to $(LIBEXECDIR)/bin/dot. Relative
# so a DESTDIR-staged tree is executable in place (packagers and the
# release smoke test rely on that). Override when BINDIR/LIBEXECDIR are
# not siblings under $(PREFIX); install fails loudly if it does not resolve.
DOT_LINK ?= ../lib/dotfiles/bin/dot

.PHONY: all build-man build-completions install uninstall installcheck

all: build-man build-completions ## Build man page + completions into $(BUILDDIR)

include Makefile

build-man: $(BUILDDIR)/man/man1/dot.1
build-completions: $(BUILDDIR)/completions/_dot

$(BUILDDIR)/man/man1/dot.1: lib/dot/data/commands.txt schemas/cli/flags.json tools/docs/man/dot.1.in tools/docs/gen_manpages.py tools/docs/generate-manpage.sh defaults/.chezmoidata.toml CHANGELOG.md
	bash ./tools/docs/generate-manpage.sh --output "$@"

$(BUILDDIR)/completions/_dot: lib/dot/data/commands.txt tools/docs/gen_completions.py tools/docs/generate-completions.sh
	bash ./tools/docs/generate-completions.sh --outdir "$(BUILDDIR)/completions"

# install delegates to the release archive's own Makefile
# (tools/release/Makefile.dist) on a freshly staged tree, so a checkout
# install and an archive install place the same files
# (tests/fixtures/install-tree.txt, WP-B3.4).
DIST_VARS = PREFIX="$(PREFIX)" DESTDIR="$(DESTDIR)" BINDIR="$(BINDIR)" DATADIR="$(DATADIR)" \
  MANDIR="$(MANDIR)" DOCDIR="$(DOCDIR)" LIBEXECDIR="$(LIBEXECDIR)" BASHCOMPDIR="$(BASHCOMPDIR)" \
  ZSHCOMPDIR="$(ZSHCOMPDIR)" FISHCOMPDIR="$(FISHCOMPDIR)" INSTALL="$(INSTALL)" DOT_LINK="$(DOT_LINK)"

install: ## Install into $(DESTDIR)$(PREFIX) (FHS layout)
	rm -rf "$(BUILDDIR)/stage"
	bash ./tools/release/stage-dot.sh "$(BUILDDIR)/stage/dot"
	$(MAKE) -C "$(BUILDDIR)/stage/dot" -f Makefile install $(DIST_VARS)

uninstall: ## Remove everything `make install` placed
	rm -f "$(DESTDIR)$(BINDIR)/dot"
	rm -f "$(DESTDIR)$(MANDIR)/man1/dot.1" "$(DESTDIR)$(MANDIR)"/man1/dot-*.1
	rm -f "$(DESTDIR)$(BASHCOMPDIR)/dot" "$(DESTDIR)$(ZSHCOMPDIR)/_dot" "$(DESTDIR)$(FISHCOMPDIR)/dot.fish"
	rm -rf "$(DESTDIR)$(DOCDIR)" "$(DESTDIR)$(LIBEXECDIR)"

installcheck: ## Prove the installed tree works with no source checkout
	@set -e; \
	sandbox="$$(mktemp -d)"; \
	trap 'rm -rf "$$sandbox"' EXIT; \
	test -L "$(DESTDIR)$(BINDIR)/dot"; \
	test -f "$(DESTDIR)$(MANDIR)/man1/dot.1"; \
	test -f "$(DESTDIR)$(MANDIR)/man1/dot-system.1"; \
	test -f "$(DESTDIR)$(BASHCOMPDIR)/dot"; \
	test -f "$(DESTDIR)$(ZSHCOMPDIR)/_dot"; \
	test -f "$(DESTDIR)$(FISHCOMPDIR)/dot.fish"; \
	test -f "$(DESTDIR)$(DOCDIR)/LICENSE-MIT"; \
	HOME="$$sandbox" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 \
	  "$(DESTDIR)$(LIBEXECDIR)/bin/dot" version | grep -F "$$(grep -E '^dotfiles_version' defaults/.chezmoidata.toml | cut -d'"' -f2)"; \
	HOME="$$sandbox" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 \
	  "$(DESTDIR)$(LIBEXECDIR)/bin/dot" help >/dev/null; \
	echo "installcheck: OK ($(DESTDIR)$(PREFIX))"
