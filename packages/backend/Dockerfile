# Multi-stage build for the Platform Portal backend (it also serves the frontend).
# Build from the repo root:
#   docker build -f packages/backend/Dockerfile -t platform-portal .
#
# Node 24 matches devbox.json and CI. Native modules (better-sqlite3) must be
# built with the same Node version that runs them.

# Stage 1: copy only the package.json files, so the install layer caches well.
FROM node:24-bookworm-slim AS packages

WORKDIR /app
COPY backstage.json package.json yarn.lock ./
COPY .yarn ./.yarn
COPY .yarnrc.yml ./

COPY packages packages
# plugins/ holds only a README for now; keep it, or this COPY fails.
COPY plugins plugins

RUN find packages \! -name "package.json" -mindepth 2 -maxdepth 2 -exec rm -rf {} \+

# Stage 2: build the frontend and backend.
FROM node:24-bookworm-slim AS build

ENV PYTHON=/usr/bin/python3

# Tools that node-gyp needs for native modules.
RUN apt-get update && \
    apt-get install -y --no-install-recommends python3 g++ build-essential && \
    rm -rf /var/lib/apt/lists/*

# Create /app as node, so this also works without BuildKit.
RUN mkdir -p /app && chown node:node /app
USER node
WORKDIR /app

COPY --from=packages --chown=node:node /app .
COPY --chown=node:node .yarn ./.yarn
COPY --chown=node:node .yarnrc.yml ./

RUN yarn install --immutable

COPY --chown=node:node . .

RUN yarn tsc
RUN yarn --cwd packages/backend build
# Produces packages/backend/dist/skeleton.tar.gz and bundle.tar.gz

# Stage 3: the runtime image.
FROM node:24-bookworm-slim

ENV PYTHON=/usr/bin/python3

# python3 + g++ + build-essential: build better-sqlite3 in the production install.
# libsqlite3-dev: runtime library for better-sqlite3.
# python3-pip, python3-venv: mkdocs and the TechDocs core plugin, for techdocs.generator.runIn: local.
RUN apt-get update && \
    apt-get install -y --no-install-recommends python3 python3-pip python3-venv g++ build-essential libsqlite3-dev && \
    rm -rf /var/lib/apt/lists/*

# A virtual env, because Debian blocks a system-wide pip install.
ENV VIRTUAL_ENV=/opt/techdocs-venv
RUN python3 -m venv $VIRTUAL_ENV && \
    $VIRTUAL_ENV/bin/pip install --no-cache-dir mkdocs-techdocs-core
ENV PATH="$VIRTUAL_ENV/bin:$PATH"

# Run as the non-root user. The Helm chart runs `node packages/backend` in /app.
# Create /app as node, so this also works without BuildKit.
RUN mkdir -p /app && chown node:node /app
USER node
WORKDIR /app

COPY --from=build --chown=node:node /app/.yarn ./.yarn
COPY --from=build --chown=node:node /app/.yarnrc.yml ./
COPY --from=build --chown=node:node /app/backstage.json ./

# Switches many Node.js dependencies to production mode.
ENV NODE_ENV=production

COPY --from=build --chown=node:node /app/yarn.lock /app/package.json /app/packages/backend/dist/skeleton.tar.gz ./
RUN tar xzf skeleton.tar.gz && rm skeleton.tar.gz

RUN yarn workspaces focus --all --production && rm -rf "$(yarn cache clean)"

COPY --from=build --chown=node:node /app/packages/backend/dist/bundle.tar.gz /app/app-config*.yaml ./
RUN tar xzf bundle.tar.gz && rm bundle.tar.gz

# The local example catalog (app-config.yaml points at it for `yarn start`).
COPY --chown=node:node examples ./examples

# The Helm chart overrides the command and passes its own --config files.
# This default works for `docker run` with the bundled config.
ENV NODE_OPTIONS=--no-node-snapshot
EXPOSE 7007
CMD ["node", "packages/backend", "--config", "app-config.yaml", "--config", "app-config.production.yaml"]
