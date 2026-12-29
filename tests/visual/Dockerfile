# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
FROM node:24-bookworm-slim@sha256:57701ab7c5e907b8a28c043c4ae5dad66156fc2016bc05602f07d688cf2c0202
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates python3 python3-pil kitty tmux xvfb xauth xdotool \
    imagemagick fonts-dejavu-core fontconfig x11-utils xterm \
    && rm -rf /var/lib/apt/lists/*
ENV LIBGL_ALWAYS_SOFTWARE=1
WORKDIR /repo
USER node
# This batch image has no network service; health means renderer prerequisites exist.
HEALTHCHECK --interval=30s --timeout=5s CMD test -x /usr/bin/kitty && test -x /usr/bin/tmux
ENTRYPOINT ["xvfb-run", "-a", "-s", "-screen 0 3000x1400x24", "python3", "tests/visual/capture_tmux.py"]
