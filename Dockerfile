# Browser box: one persistent Chromium used through a web desktop by
# people and through Playwright MCP by AI agents. See README.md.

# Chromium on a Selkies web desktop (linuxserver.io, from their GitHub
# registry). The profile lives in /config.
FROM ghcr.io/linuxserver/chromium:latest

ARG TARGETARCH
ARG PLAYWRIGHT_MCP_VERSION=0.0.87
ARG CADDY_VERSION=2.11.9
ARG CADDY_SHA512_amd64=0e85544340290a16ce4bfb76fe7d65e9de1bf3a6e67f5ccfff30b30d27ea4c73e078077b7bf3e58ae60b6b12e44327705287059c775bca5782e8ee85ea7edd75
ARG CADDY_SHA512_arm64=9e5e76d7888542924de2c25353ae87c5f77e2a22c5b1198633cae13688922282e05383d142599205c88d8d80eee5e967d291214d7abce4835329a191b20dd6e0

# Node.js from the NodeSource repository the base image already configures,
# then Playwright MCP from npm.
RUN \
  apt-get update && \
  apt-get install -y --no-install-recommends nodejs && \
  npm install -g "@playwright/mcp@${PLAYWRIGHT_MCP_VERSION}" && \
  npm cache clean --force && \
  apt-get autoclean && \
  rm -rf /var/lib/apt/lists/* /var/tmp/* /tmp/*

# Caddy, the front door: official release, checked against a pinned checksum.
RUN \
  ARCH="${TARGETARCH:-$(dpkg --print-architecture)}" && \
  case "${ARCH}" in amd64) SUM="${CADDY_SHA512_amd64}" ;; arm64) SUM="${CADDY_SHA512_arm64}" ;; *) echo "unsupported: ${ARCH}"; exit 1 ;; esac && \
  TARBALL="caddy_${CADDY_VERSION}_linux_${ARCH}.tar.gz" && \
  curl -fsSL -o "/tmp/${TARBALL}" "https://github.com/caddyserver/caddy/releases/download/v${CADDY_VERSION}/${TARBALL}" && \
  echo "${SUM}  /tmp/${TARBALL}" | sha512sum -c - && \
  tar -xzf "/tmp/${TARBALL}" -C /usr/bin caddy && \
  rm -f "/tmp/${TARBALL}" && \
  caddy version

# Our Chromium launcher, the access switch, the cleanup script, startup
# scripts, and the Caddy, MCP, helper, and cleanup services.
COPY root/ /
RUN chmod 755 /usr/bin/wrapped-chromium /usr/bin/box-agent /usr/bin/box-clean /custom-cont-init.d/* /custom-services.d/*

# Only Caddy is exposed. It guards the web desktop and the agent endpoints,
# each with its own login. Chromium's debugging port never leaves the box.
EXPOSE 8080
