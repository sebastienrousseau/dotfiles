# ClusterFuzzLite build environment for sebastienrousseau/dotfiles.
#
# Reuses the same Go fuzz harnesses as the OSS-Fuzz integration
# (fuzz/). ClusterFuzzLite copies the checked-out
# repository into the image and runs .clusterfuzzlite/build.sh.

# hadolint ignore=DL3006
FROM gcr.io/oss-fuzz-base/base-builder-go@sha256:5e5fd566fafbe569462e0d325e521bd090a339eb29550e7ad33b9667a80414d1

LABEL maintainer="Sebastien Rousseau <sebastienrousseau@users.noreply.github.com>"

COPY . "$SRC/dotfiles"
WORKDIR "$SRC/dotfiles/fuzz"
COPY .clusterfuzzlite/build.sh "$SRC/build.sh"
RUN chmod +x "$SRC/build.sh"
