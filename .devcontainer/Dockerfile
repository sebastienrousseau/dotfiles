# Dotfiles Dev Container
# Provides a full development environment with chezmoi-managed dotfiles
#
# Base image pinned by sha256 digest per Scorecard's Pinned-Dependencies
# check. Refresh with:
#   docker pull mcr.microsoft.com/devcontainers/base:ubuntu
#   docker inspect --format '{{index .RepoDigests 0}}' \
#     mcr.microsoft.com/devcontainers/base:ubuntu
FROM mcr.microsoft.com/devcontainers/base:ubuntu@sha256:e15941f70f26542ef9b0ef4bb64f88b8ecdfe8c3372e730ab6e405792805e742

ARG DEBIAN_FRONTEND=noninteractive

# apt waits 30 s for a mirror that does not answer. On 2026-12-29 its first
# update took 87 s instead of 7, and the start missed its five minutes. Give up
# after 10 s and ask again; the features' own apt calls read this too.
RUN printf 'Acquire::%s;\n' 'Retries "3"' 'http::Timeout "10"' 'https::Timeout "10"' \
    >/etc/apt/apt.conf.d/80-dot-timeouts

# The upgrades that came out after the base image was built, and the system
# dependencies for dotfiles, from one download of the package lists.
RUN apt-get update -qq && apt-get upgrade -y --no-install-recommends \
    && apt-get install -y --no-install-recommends \
    age \
    bat \
    bubblewrap \
    curl \
    fd-find \
    fzf \
    git \
    jq \
    neovim \
    python3 \
    ripgrep \
    shellcheck \
    tmux \
    unzip \
    xxd \
    zsh \
    && rm -rf /var/lib/apt/lists/*

# Install chezmoi — SHA256-verified via the same script the production
# bootstrap uses (closes R4 §8.3 P3 / mirrors R1 H6 fix in install.sh).
ARG CHEZMOI_VERSION=2.75.0
COPY tools/ci/install-chezmoi-verified.sh /tmp/install-chezmoi-verified.sh
RUN bash /tmp/install-chezmoi-verified.sh "${CHEZMOI_VERSION}" /usr/local/bin \
    && rm -f /tmp/install-chezmoi-verified.sh

# Install eza (modern ls). apt's signed-by trusts every primary key in the
# keyring, so it must hold exactly the pinned one. Fingerprint read from
# https://raw.githubusercontent.com/eza-community/eza/main/deb.asc on
# 2026-10-08 (Sandro-Alessio Gierens, aptly key).
ARG EZA_GPG_FPR=1548BC8A4B4D2688F9B0DAF7EC29E2090CE3FD43
RUN set -eu \
    && mkdir -p /etc/apt/keyrings \
    && curl -fsSL https://raw.githubusercontent.com/eza-community/eza/main/deb.asc -o /tmp/eza.asc \
    && gpg --batch --dearmor -o /etc/apt/keyrings/gierens.gpg /tmp/eza.asc \
    && keys="$(gpg --no-default-keyring --keyring /etc/apt/keyrings/gierens.gpg --list-keys --with-colons)" \
    && test "$(printf '%s\n' "$keys" | grep -c '^pub:')" = 1 \
    && test "$(printf '%s\n' "$keys" | awk -F: '/^pub:/ { p = 1; next } p && /^fpr:/ { print $10; exit }')" = "$EZA_GPG_FPR" \
    && echo "deb [signed-by=/etc/apt/keyrings/gierens.gpg] https://deb.gierens.de stable main" \
        | tee /etc/apt/sources.list.d/gierens.list >/dev/null \
    && apt-get update -qq -o Dir::Etc::sourcelist=sources.list.d/gierens.list -o Dir::Etc::sourceparts=- \
    && apt-get install -y --no-install-recommends eza \
    && rm -rf /var/lib/apt/lists/* /tmp/eza.asc

# starship, zoxide and mise: the releases and SHA-256 that the installer uses,
# for this machine's architecture.
WORKDIR /tmp/tools
COPY defaults/dot_config/dotfiles/versions.env .
RUN set -eu \
    && . ./versions.env \
    && arch="$(uname -m)" && gh=https://github.com && triple="$arch-unknown-linux-musl" \
    && if [ "$arch" = aarch64 ]; then \
         cpu=arm64 starship="$STARSHIP_SHA256_AARCH64" zoxide="$ZOXIDE_SHA256_AARCH64" mise="$MISE_SHA256_AARCH64"; \
       else \
         cpu=x64 starship="$STARSHIP_SHA256_X86_64" zoxide="$ZOXIDE_SHA256_X86_64" mise="$MISE_SHA256_X86_64"; \
       fi \
    && curl -fsSL -o starship.tar.gz "$gh/starship/starship/releases/download/$STARSHIP_TAG/starship-$triple.tar.gz" \
    && curl -fsSL -o zoxide.tar.gz "$gh/ajeetdsouza/zoxide/releases/download/v$ZOXIDE_TAG/zoxide-$ZOXIDE_TAG-$triple.tar.gz" \
    && curl -fsSL -o mise.tar.gz "$gh/jdx/mise/releases/download/$MISE_TAG/mise-$MISE_TAG-linux-$cpu.tar.gz" \
    && printf '%s  %s.tar.gz\n' "$starship" starship "$zoxide" zoxide "$mise" mise | sha256sum -c - \
    && tar -xzf starship.tar.gz && tar -xzf zoxide.tar.gz && tar -xzf mise.tar.gz \
    && install -m 0755 starship zoxide mise/bin/mise /usr/local/bin/ \
    && rm -rf /tmp/tools
WORKDIR /

# fd-find and bat are named differently on Debian/Ubuntu
RUN ln -sf /usr/bin/fdfind /usr/local/bin/fd 2>/dev/null || true
RUN ln -sf /usr/bin/batcat /usr/local/bin/bat 2>/dev/null || true

# The base image has Oh My Zsh and the user; zsh only has to be its shell.
RUN chsh -s /usr/bin/zsh vscode
