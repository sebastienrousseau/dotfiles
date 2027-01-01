# ClusterFuzzLite build environment for sebastienrousseau/dotfiles.
#
# Reuses the same Go fuzz harnesses as the OSS-Fuzz integration
# (fuzz/). ClusterFuzzLite copies the checked-out
# repository into the image and runs .clusterfuzzlite/build.sh.

# hadolint ignore=DL3006
FROM gcr.io/oss-fuzz-base/base-builder-go@sha256:6ff90cb6a48d67fd9cd0129ddf9b2e38270c22795c2d33f67fc0a703b948dc11

LABEL maintainer="Sebastien Rousseau <sebastienrousseau@users.noreply.github.com>"

COPY . "$SRC/dotfiles"
WORKDIR "$SRC/dotfiles/fuzz"
COPY .clusterfuzzlite/build.sh "$SRC/build.sh"
RUN chmod +x "$SRC/build.sh"
