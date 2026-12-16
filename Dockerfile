# NKCC browser box: one persistent Chromium used through a web desktop by
# people and through Playwright MCP by Claude. See README.md.

# Chromium on a Selkies web desktop (linuxserver.io). Profile lives in /config.
FROM docker.io/linuxserver/chromium:latest

ARG PLAYWRIGHT_MCP_VERSION=0.0.87

# Node.js comes from the NodeSource repository the base image already
# configures; Playwright MCP is installed from npm.
RUN \
  apt-get update && \
  apt-get install -y --no-install-recommends nodejs && \
  npm install -g "@playwright/mcp@${PLAYWRIGHT_MCP_VERSION}" && \
  npm cache clean --force && \
  apt-get autoclean && \
  rm -rf /var/lib/apt/lists/* /var/tmp/* /tmp/*

# Caddy, the front door, from its official image.
COPY --from=docker.io/library/caddy:2 /usr/bin/caddy /usr/bin/caddy

# Our Chromium launcher, startup identity log, and the Caddy + MCP services.
COPY root/ /
RUN chmod 755 /usr/bin/wrapped-chromium /custom-cont-init.d/* /custom-services.d/*

# Only Caddy is exposed. It guards the web desktop (password) and the agent
# endpoint (bearer token). Chromium's debugging port never leaves the machine.
EXPOSE 8080
