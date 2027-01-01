# Minimal CI image for self-hosted GitHub Actions / Forgejo Actions runners.
# Jobs run directly inside this container (no Docker CLI, no docker.sock).
# Node.js is bundled because `uses:` actions (e.g. actions/checkout) run with node.

# Base images are pinned by digest (tags alone are mutable). Renovate updates
# tags + digests (docker:pinDigests for FROM lines; customManagers for the
# PYTHON_IMAGE_* matrix pins below).
#
# ARGs used by FROM must be declared before the first FROM.

# CI matrix Python bases. The build selects one with --build-arg PYTHON_IMAGE=...
# (default: 3.13). Kept as ARGs so Renovate can bump each digest independently.
# renovate: datasource=docker depName=python
ARG PYTHON_IMAGE_3_11=python:3.11-slim-trixie@sha256:460ebf263e489b10d56154d7e3f4380623a3dbbb28c1c71d49a0a9766864801d
# renovate: datasource=docker depName=python
ARG PYTHON_IMAGE_3_13=python:3.13-slim-trixie@sha256:8ecf205d1da0963036b80808e1d91b2a92c6eb305ecf9e663b5b4934e33d0f1f
# renovate: datasource=docker depName=python
ARG PYTHON_IMAGE_3_14=python:3.14-slim-trixie@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0
ARG PYTHON_IMAGE=${PYTHON_IMAGE_3_13}

# uv from Docker Hub (astral/uv): Astral publishes the same digests there as on
# ghcr.io/astral-sh/uv, but only Docker Hub exposes release dates, which Renovate
# needs to apply minimumReleaseAge to uv itself.
FROM astral/uv:0.14.0@sha256:63f073253f2826c7776cfd6072c08003422c4ada0ed87c7edc734ad2358f2c7f AS uv
FROM node:24.24.0-trixie-slim@sha256:fc3d17e5f2086c620cceb5410af6a7b1e44e6e3079865fbd991101784c896fe6 AS node
FROM ${PYTHON_IMAGE}

LABEL org.opencontainers.image.description="A minimal Docker image with Python and essential CI tools, ready for running tests, builds, and other automation tasks."

# renovate: datasource=npm depName=npm
ARG NPM_VERSION=11.21.3
# renovate: datasource=pypi depName=pip versioning=pep440
ARG PIP_VERSION=26.3.1
# Supply-chain cooldown window in days (see the RUN that writes the configs below).
ARG COOLDOWN_DAYS=7

ENV DEBIAN_FRONTEND=noninteractive \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1

# OS packages and Python build deps (bash: CI steps assume it).
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bash \
      git \
      curl \
      ca-certificates \
      build-essential \
      libffi-dev \
      libssl-dev \
      pkg-config \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

# Node.js from the official image (no external install scripts).
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
 && ln -s ../lib/node_modules/corepack/dist/corepack.js /usr/local/bin/corepack

# uv from its official image (independent of pip).
COPY --from=uv /uv /uvx /usr/local/bin/

# npm/pip must be new enough for the cooldown settings written below.
# pip uses no cache (PIP_NO_CACHE_DIR); drop the npm cache so it doesn't bloat the layer.
RUN npm install -g "npm@${NPM_VERSION}" \
 && python -m pip install --upgrade "pip==${PIP_VERSION}" \
 && npm cache clean --force \
 && rm -rf /root/.npm

# Supply-chain cooldown: ignore packages published in the last COOLDOWN_DAYS days.
# (system-level defaults; a project can still override exclude-newer for uv)
# npm reads $PREFIX/etc/npmrc (/usr/local/etc/npmrc), not /etc/npmrc.
# pip: [global] so uploaded-prior-to applies to install/wheel/download (not only [install]).
RUN mkdir -p /usr/local/etc \
 && printf 'min-release-age=%s\naudit=false\nfund=false\n' "${COOLDOWN_DAYS}" > /usr/local/etc/npmrc \
 && test "$(npm config get min-release-age)" = "${COOLDOWN_DAYS}" \
 && printf '[global]\nuploaded-prior-to = P%sD\n' "${COOLDOWN_DAYS}" > /etc/pip.conf \
 && mkdir -p /etc/uv \
 && printf 'exclude-newer = "P%sD"\n' "${COOLDOWN_DAYS}" > /etc/uv/uv.toml

RUN python --version && pip --version && git --version \
 && node --version && npm --version && uv --version

CMD ["bash"]
