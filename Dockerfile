# Beeper Server (headless Beeper client: Client API, MCP, WebSocket events) + bbctl (self-hosted bridges)
# + Beeper CLI, in one container. Server and bridges connect OUT to Beeper: no inbound ports, no database.
#
# Beeper Server, bbctl and the CLI are downloaded at build time and verified against pinned checksums.
# They are Beeper's software and are not redistributed by this repository.
#
# Node is here for one thing: beeper-mcp, which serves the MCP (with Beeper push events), a JSON API
# and a small web UI on port 8000 (auth: BEEPER_MCP_API_KEY, optional UI login with BEEPER_UI_PASSWORD).
# That layer is only started when the API key is set.
#
# beeper-mcp is not on npm yet, so a pre-publish build takes a local tarball:
#   mkdir -p vendor && cp beeper-mcp-0.1.0.tgz vendor/
#   docker build --build-arg BEEPER_MCP_PKG=/tmp/vendor/beeper-mcp-0.1.0.tgz -t beeper .
#
# The server, the bridges and the MCP run as an unprivileged user (uid/gid 10001). start.sh starts as
# root only to fix ownership of an existing /data volume and then re-executes itself as that user.

# https://nodejs.org/dist/index.json (beeper-mcp needs Node >= 22)
ARG NODE_VERSION=22.23.5

# --- Node 22 binaries, from the same Debian release as the runtime (glibc matches) -------------------
FROM node:${NODE_VERSION}-bookworm-slim AS node

# --- Node + npm, nothing else: beeper-mcp is the image's only Node dependency and it is installed in
# the next stage, from an exact version or a vendor/ tarball. This stage is also the build test for the
# Node runtime:
#     docker build --target node-mcp -t beeper-server:node-test .
#     docker run --rm --entrypoint sh beeper-server:node-test -c 'node -v && npm -v'
FROM debian:bookworm-slim AS node-mcp
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
# beeper-mcp's bin, installed under /opt/mcp, goes on PATH.
ENV PATH=/opt/mcp/node_modules/.bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
 && node -v && npm -v

# --- The image ---------------------------------------------------------------------------------------
FROM node-mcp

# https://api.beeper.com/desktop/update-feed.json?bundleID=com.automattic.beeper.server&platform=linux&channel=stable&arch=x64
ARG BEEPER_VERSION=4.3.352
ARG BEEPER_SHA512=2y8JaR5JlAeNhPgJNsXwNCIb+AS9T0ZaF5e0QPtVUoMApSALjHaDTGuDiwmD58XRD/XkiJlOEH3+P8a7zPlUrA==
# https://github.com/beeper/bridge-manager/releases
ARG BBCTL_VERSION=v0.15.0
ARG BBCTL_SHA256=ff3091816429d41aeb51871445f8ccd77864ebe479a57a4b4a5981fd5051a73e
# https://github.com/beeper/cli/releases (sha256 from binaries.json in the npm package beeper-cli)
ARG BEEPER_CLI_VERSION=0.6.2
ARG BEEPER_CLI_SHA256=a881e1d2bc91e31218b251716644ec5f8d161d5ccb30e7eab66cf2ba6410511d
# Published package, or a local tarball copied into vendor/ (see the note at the top).
ARG BEEPER_MCP_PKG=beeper-mcp@0.1.1

LABEL org.opencontainers.image.title="beeper-server" \
      org.opencontainers.image.description="Beeper Server + bbctl self-hosted bridges + Beeper CLI + beeper-mcp (MCP, API and web UI)" \
      org.opencontainers.image.source="https://github.com/aorizondo/beeper-server-docker" \
      org.opencontainers.image.licenses="MIT"

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl libsecret-1-0 libglib2.0-0 \
 && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL -o /tmp/server.tgz "https://beeper-desktop.download.beeper.com/builds/beeper-server-${BEEPER_VERSION}-linux-x64.tar.gz" \
 && test "$(openssl dgst -sha512 -binary /tmp/server.tgz | base64 -w0)" = "$BEEPER_SHA512" \
 && mkdir -p /opt/beeper && tar -xzf /tmp/server.tgz -C /opt/beeper --strip-components=1 && rm /tmp/server.tgz \
 && ln -s /opt/beeper/beeper-server /usr/local/bin/beeper-server

RUN curl -fsSL -o /usr/local/bin/bbctl "https://github.com/beeper/bridge-manager/releases/download/${BBCTL_VERSION}/bbctl-linux-amd64" \
 && echo "${BBCTL_SHA256}  /usr/local/bin/bbctl" | sha256sum -c - \
 && chmod 0755 /usr/local/bin/bbctl

RUN curl -fsSL -o /tmp/cli.tgz "https://github.com/beeper/cli/releases/download/v${BEEPER_CLI_VERSION}/beeper-cli-${BEEPER_CLI_VERSION}-linux-x64.tar.gz" \
 && echo "${BEEPER_CLI_SHA256}  /tmp/cli.tgz" | sha256sum -c - \
 && mkdir -p /tmp/cli && tar -xzf /tmp/cli.tgz -C /tmp/cli --no-same-owner 2>/dev/null \
 && install -m 0755 /tmp/cli/bin/beeper /usr/local/bin/beeper && rm -rf /tmp/cli /tmp/cli.tgz

# beeper-mcp: the MCP server, the JSON API and the web UI. vendor/ only holds a .gitkeep in the
# repository: put a tarball there to build before the package is published.
COPY vendor/ /tmp/vendor/
RUN npm install --prefix /opt/mcp --no-save --omit=dev --no-audit --no-fund "${BEEPER_MCP_PKG}" \
 && rm -rf /tmp/vendor \
 && npm cache clean --force \
 && test -x /opt/mcp/node_modules/.bin/beeper-mcp

COPY start.sh /app/start.sh
COPY beeper-setup.sh /usr/local/bin/beeper-setup
RUN chmod 0755 /app/start.sh /usr/local/bin/beeper-setup

# Everything runs as this user (start.sh drops to it). Fixed ids so a bind-mounted volume keeps one owner.
RUN groupadd --gid 10001 beeper \
 && useradd --uid 10001 --gid beeper --home-dir /data --no-create-home --shell /usr/sbin/nologin beeper \
 && mkdir -p /data && chown 10001:10001 /data

# All state (server database and keys, CLI login, bbctl login and bridge databases) lives in /data.
ENV HOME=/data XDG_CACHE_HOME=/data/cache BRIDGES="" BEEPER_MCP_HOST=0.0.0.0 BEEPER_MCP_PORT=8000
VOLUME /data
WORKDIR /data
EXPOSE 23373 8000

# Beeper Server always; the MCP only when its API key is set (start.sh decides, this mirrors it).
# /healthz is open (no key), so the probe needs no header.
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD sh -c 'curl -fsS "http://127.0.0.1:23373/v1/info" >/dev/null || exit 1; \
             [ -z "${BEEPER_MCP_API_KEY:-}" ] || curl -fsS "http://127.0.0.1:${BEEPER_MCP_PORT:-8000}/healthz" >/dev/null'

CMD ["/app/start.sh"]
