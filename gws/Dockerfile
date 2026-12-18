# Google Workspace MCP servers for the browser box: one workspace-mcp
# (github.com/taylorwilsdon/google_workspace_mcp) per Google account, each
# with its own stored sign-in. Optional; ./box gws add turns it on. See
# README.md, "Google Workspace (Drive, Docs, Sheets)".

FROM python:3.13-slim

# workspace-mcp and every package it needs, each checked against a pinned
# hash. To move to a newer version, change requirements.in and run:
#   uv pip compile requirements.in --generate-hashes --python-version 3.13 --universal --no-header -o requirements.txt
COPY requirements.txt /tmp/requirements.txt
RUN \
  pip install --no-cache-dir --require-hashes -r /tmp/requirements.txt && \
  rm -f /tmp/requirements.txt && \
  useradd --uid 1000 --create-home app && \
  mkdir -p /data && chown app:app /data && chmod 700 /data

COPY run /usr/local/bin/gws-run
RUN chmod 755 /usr/local/bin/gws-run

# /data is the <name>-gws volume: the OAuth client, and one folder of
# stored sign-ins (refresh tokens) per account.
USER app
WORKDIR /home/app
ENTRYPOINT ["/usr/local/bin/gws-run"]
