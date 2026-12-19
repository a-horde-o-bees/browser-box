# The browser box's accounts container: a pass-through to each signed-in
# account's own MCP servers, such as Google's for Drive, Docs, and Sheets.
# Optional; ./box accounts add turns it on. See README.md, "Account MCP
# servers".
#
# One program using only Python's standard library, so there are no
# packages to pin.

FROM python:3.13-slim

RUN useradd --uid 1000 --create-home app && \
  mkdir -p /data && chown app:app /data && chmod 700 /data

COPY server.py /usr/local/bin/box-accounts
RUN chmod 755 /usr/local/bin/box-accounts

# /data is the <name>-accounts volume: the OAuth clients, and one refresh
# token per account.
USER app
WORKDIR /home/app
ENTRYPOINT ["/usr/local/bin/box-accounts"]
CMD ["serve"]
