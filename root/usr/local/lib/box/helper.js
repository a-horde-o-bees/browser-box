// The box's own small web service. Caddy is the only way in, over a private
// socket that the browser inside the box cannot reach, and Caddy checks the
// login first:
//   /box/agent  people (desktop login): a page that turns agent access
//               on or off and restarts the browser, made for a phone
//   /box/mcp    agents (MCP login): an MCP server with the rules for using
//               the box and two tools: hand_to_person, and box_status, the
//               box's accounts and the .mcp.json entries it expects
//   /box/files  agents (MCP login): list, download, upload, and delete
//               files in the folder the browser downloads to and uploads from
// Usage: node helper.js <socket path>
'use strict';

const http = require('node:http');
const fs = require('node:fs');
const { execFile } = require('node:child_process');
const { pipeline } = require('node:stream/promises');
const { Transform } = require('node:stream');

const SOCKET = process.argv[2] || '/run/box/helper.sock';
const AGENT = process.env.BOX_AGENT_CMD || '/usr/bin/box-agent';
const ACCESS = process.env.BOX_ACCESS_FILE || '/config/box/agent-access';
const CDP = process.env.BOX_CDP || 'http://127.0.0.1:9222';
const HOST = process.env.BOX_HOSTNAME || 'none';
const PORT = process.env.BOX_LOCAL_PORT || '8080';
const MAX_BODY = 1024 * 1024;
// The account servers: "provider/account/service+service", comma-separated,
// and the accounts container that knows whether each is approved.
const ACCOUNTS = process.env.BOX_ACCOUNTS || '';
const ACCOUNTS_STATUS = `http://${process.env.BOX_ACCOUNTS_UPSTREAM || 'accounts'}:8701/status`;
// Inside Playwright MCP's output folder, the only place its browser_file_upload
// takes files from; Chromium's download folder by policy.
const FILES = process.env.BOX_FILES_DIR || '/config/box/mcp-output/files';
// Cloudflare's free plan refuses larger requests through the tunnel.
const FILES_MAX = (Number(process.env.BOX_FILES_MAX_MB) || 100) * 1024 * 1024;

function boxLink() {
  return HOST && HOST !== 'none' ? `https://${HOST}/` : `http://localhost:${PORT}/`;
}

function agent(arg) {
  return new Promise((resolve, reject) => {
    execFile(AGENT, [arg], { timeout: 15000 }, (err, stdout, stderr) =>
      err ? reject(new Error((stderr || err.message).trim())) : resolve(stdout.trim()));
  });
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) { reject(new Error('too large')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

function send(res, status, type, body, extra = {}) {
  res.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store', ...extra });
  res.end(body);
}

// --- /box/agent: the switch page ------------------------------------------

// The login is a browser-remembered basic login, so another site could try
// to submit this form on the person's behalf. Only accept forms sent from
// this page itself.
function sameOrigin(req) {
  const site = req.headers['sec-fetch-site'];
  if (site) return site === 'same-origin';
  const origin = req.headers.origin;
  if (!origin) return false;
  try { return new URL(origin).host === req.headers.host; } catch { return false; }
}

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

function page(state, note) {
  const on = state === 'on';
  return `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Browser box</title>
<style>
  body { font: 17px/1.5 system-ui, sans-serif; margin: 0 auto; max-width: 28rem; padding: 1.5rem; }
  .state { font-size: 1.4rem; font-weight: 600; }
  button { font: inherit; width: 100%; padding: 0.9rem; margin-top: 1rem; border-radius: 0.5rem;
           border: 1px solid #888; background: #f4f4f4; }
  .note { background: #eef6ee; padding: 0.6rem 0.8rem; border-radius: 0.4rem; }
  p.small { color: #555; font-size: 0.9rem; }
  h2 { font-size: 1.2rem; margin-top: 2rem; }
</style></head><body>
<h1>Agent access</h1>
${note ? `<p class="note">${esc(note)}</p>` : ''}
<p class="state">Agent access is ${on ? 'on' : 'off'}.</p>
<p>${on
    ? 'Agents can use this browser. Turn it off before signing in to Google, which can refuse sign-ins while it is on.'
    : 'Agents cannot use this browser. Turn it back on when you have finished signing in.'}</p>
<form method="post" action="/box/agent">
  <input type="hidden" name="access" value="${on ? 'off' : 'on'}">
  <button type="submit">Turn agent access ${on ? 'off' : 'on'}</button>
</form>
<p class="small">Switching restarts the browser; its tabs reopen within a few seconds.</p>
<h2>Restart the browser</h2>
<p>Closes the browser and starts it again within a few seconds, with its tabs. Use it when the
browser does not fit the screen, such as after switching between a phone and a computer, or
when it stops responding. Unsaved form input is lost.</p>
<form method="post" action="/box/agent">
  <input type="hidden" name="restart" value="1">
  <button type="submit">Restart the browser</button>
</form>
<p class="small"><a href="/">Open the browser</a></p>
</body></html>`;
}

const PAGE_HEADERS = {
  'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'",
  'X-Frame-Options': 'DENY',
};

async function handleAgent(req, res) {
  if (req.method === 'GET') {
    const state = await agent('status');
    const query = new URL(req.url, 'http://x').searchParams;
    const note = query.get('restarted') ? 'The browser is restarting; its tabs reopen within a few seconds.'
      : query.get('switched') ? `Switched ${state}.` : '';
    return send(res, 200, 'text/html; charset=utf-8', page(state, note), PAGE_HEADERS);
  }
  if (req.method === 'POST') {
    if (!sameOrigin(req)) return send(res, 403, 'text/plain', 'Refused: this form only works from its own page.\n');
    const form = new URLSearchParams(await readBody(req));
    if (form.get('restart') === '1') {
      await agent('restart');
      return send(res, 303, 'text/plain', 'Restarting.\n', { Location: '/box/agent?restarted=1' });
    }
    const access = form.get('access');
    if (access !== 'on' && access !== 'off') return send(res, 400, 'text/plain', 'access must be on or off, or restart 1\n');
    await agent(access);
    return send(res, 303, 'text/plain', 'Switched.\n', { Location: '/box/agent?switched=1' });
  }
  return send(res, 405, 'text/plain', 'Method not allowed\n', { Allow: 'GET, POST' });
}

// --- /box/mcp: MCP over streamable HTTP, stateless, JSON responses ---------

const VERSIONS = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05'];

const INSTRUCTIONS = `This browser box is a persistent Chromium signed in to real accounts, which people also use through a web desktop. Drive it with the box's Playwright tools. Rules:
- Act only in tabs you opened, unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of a password manager.
- Fill in forms, but stop before submitting a payment, signature, or attestation: a person does that step.
- When a site shows a CAPTCHA, a sign-in, a "verify it's you" check, or anything else only the account owner should do, do not try to get past it. Call hand_to_person, give the person the link it returns, and wait until they say they are done.
- Never ask anyone for a password in the chat.

Closing the last tab closes the browser; it starts again by itself within a few seconds, and the Playwright tools reach it again.

Setup: at the start of a session that uses this box, call box_status once. It lists the .mcp.json entries the box expects, including one per account and service, and whether each account is approved. Compare them with the repository's .mcp.json by address. If any differ, tell the person what differs and offer to change .mcp.json; make the change only with their go-ahead. MCP servers load only when a session starts, so after a change tell them a new session is needed to use it; in a cloud session, the change must also be on the branch the new session starts from, usually the default branch once merged.

Files: the browser saves downloads to ${FILES}, and browser_file_upload takes files from there. ${boxLink()}box/files moves files between you and that folder, with the same login as this server: GET /box/files lists them (with the path to give browser_file_upload), GET or PUT /box/files/NAME downloads or uploads one (NAME URL-encoded, no slashes, up to ${FILES_MAX / 1024 / 1024} MB), DELETE /box/files/NAME removes it.`;

const TOOLS = [{
  name: 'hand_to_person',
  title: 'Hand the browser to a person',
  description: 'Use when a page needs a person: a CAPTCHA, a sign-in, a "verify it\'s you" or new-device check, or a final submit, payment, or signature. Brings the tab to the front of the box\'s browser and returns a link that opens the box, from a phone or a computer, on that tab. Give the person the link and the reason, then wait for them to say they are done before continuing.',
  inputSchema: {
    type: 'object',
    properties: {
      reason: { type: 'string', description: 'What the person needs to do, in a few words, e.g. "solve the CAPTCHA on the sign-in page".' },
      url: { type: 'string', description: 'The address or title of the tab that needs them, or a distinctive part of either. Without it, no tab is brought forward.' },
    },
    required: ['reason'],
    additionalProperties: false,
  },
  annotations: { readOnlyHint: false, destructiveHint: false, openWorldHint: false },
}, {
  name: 'box_status',
  title: 'The box\'s setup',
  description: 'The box\'s address, whether agent access is on, its accounts and whether each is approved, and the exact .mcp.json entries the box expects. Call it at the start of a session to check .mcp.json, and whenever an account call is refused.',
  inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  annotations: { readOnlyHint: true, destructiveHint: false, openWorldHint: false },
}];

// "google/me@example.com/drive+docs,..." as [{ provider, account, services }];
// "-" for the services means none are chosen yet.
function accountList() {
  return ACCOUNTS.split(',').map((e) => e.replace(/\s/g, '').split('/')).filter((p) => p.length === 3 && p[0] && p[1] && p[2])
    .map(([provider, account, services]) => ({ provider, account: account.toLowerCase(), services: services.split('+').filter((x) => x && x !== '-') }));
}

async function accountStates() {
  const r = await fetch(ACCOUNTS_STATUS, { headers: { 'X-Box-Front': '1' }, signal: AbortSignal.timeout(5000) });
  if (!r.ok) throw new Error(`answered ${r.status}`);
  const states = {};
  for (const a of await r.json()) states[`${a.provider}/${a.account}`] = a.state;
  return states;
}

const STATE_TEXT = {
  approved: 'approved',
  'not-approved': 'not approved yet',
  'approve-again': 'needs approving again for a service added since',
  'no-client': 'has no OAuth client yet',
  'no-services': 'has no services chosen yet',
};

async function boxStatus() {
  const base = boxLink().replace(/\/$/, '');
  const accounts = accountList();
  let states = {};
  let statesNote = '';
  if (accounts.length) {
    try { states = await accountStates(); } catch (e) {
      statesNote = `\n(The accounts container did not answer (${e.message}), so approvals are unknown; the owner checks ./box status.)`;
    }
  }
  const entries = { 'browser-box': `${base}/mcp`, 'browser-box-person': `${base}/box/mcp` };
  const lines = [];
  for (const a of accounts) {
    const state = states[`${a.provider}/${a.account}`];
    const fix = state && state !== 'approved' ? ` The owner runs, on the box's computer: ./box account ${state === 'no-client' ? 'add' : 'auth'} ${a.provider} ${a.account}` : '';
    lines.push(`- ${a.provider} ${a.account}: ${a.services.join(', ') || 'no services'}; ${STATE_TEXT[state] || 'approval unknown'}.${fix}`);
    for (const service of a.services) {
      entries[`${service}-${a.account.replace(/[^a-z0-9]/g, '-')}`] = `${base}/accounts/${a.provider}/${a.account}/${service}`;
    }
  }
  const mcp = { mcpServers: Object.fromEntries(Object.entries(entries).map(([k, url]) => [k, { type: 'http', url }])) };
  const login = HOST === 'none'
    ? 'Each entry also needs "headers": { "Authorization": "Basic ${BROWSER_BOX_AUTH}" }, with the MCP login in that environment variable, set outside the repository.'
    : `In Claude Code on the web the MCP login is the environment's network secret for ${HOST}, so the entries need no headers. Other clients add "headers": { "Authorization": "Basic \${BROWSER_BOX_AUTH}" }, with the login in that environment variable, set outside the repository.`;
  return {
    content: [{
      type: 'text',
      text: `Box: ${base}${HOST === 'none' ? ' (reachable only on its own computer)' : ''}
Agent access: ${accessOn() ? 'on' : 'off: the browser, files, and account servers refuse agents until the owner turns it on at /box/agent'}
Accounts:${accounts.length ? `\n${lines.join('\n')}` : ' none'}${statesNote}

The .mcp.json entries this box expects. Compare by address; the names are suggestions, and existing names can stay. Entries for this box's address that are not listed here are for servers it no longer has.
${JSON.stringify(mcp, null, 2)}

${login} If the repository is public, keep the address out of it: write each URL as \${BROWSER_BOX_URL}/... and set BROWSER_BOX_URL=${base} in the environment's variables.`,
    }],
  };
}

async function bringToFront(want) {
  const list = await (await fetch(`${CDP}/json/list`, { signal: AbortSignal.timeout(5000) })).json();
  const pages = list.filter((t) => t.type === 'page');
  const tab = pages.find((t) => t.url === want) || pages.find((t) => t.url.includes(want))
    || pages.find((t) => (t.title || '').includes(want));
  if (!tab) return { ok: false, why: `no open tab's address or title contains "${want}"` };
  await fetch(`${CDP}/json/activate/${encodeURIComponent(tab.id)}`, { signal: AbortSignal.timeout(5000) });
  return { ok: true, title: tab.title || tab.url };
}

async function handToPerson(args) {
  const reason = typeof args.reason === 'string' ? args.reason.trim() : '';
  if (!reason) return { isError: true, content: [{ type: 'text', text: 'reason is required: say what the person needs to do.' }] };
  let tabLine = 'No tab was named, so ask them to find the right tab.';
  if (typeof args.url === 'string' && args.url.trim()) {
    try {
      const r = await bringToFront(args.url.trim());
      tabLine = r.ok ? `The tab "${r.title}" is now in front.` : `Could not bring the tab forward: ${r.why}. Ask them to find it.`;
    } catch (e) {
      tabLine = `Could not reach the browser to bring the tab forward (${e.message}); agent access may be off. Ask them to find the tab.`;
    }
  }
  const local = HOST === 'none' ? ' This box is reachable only on its own computer.' : '';
  return {
    content: [{
      type: 'text',
      text: `Tell the person: "${reason}" and give them this link to the box: ${boxLink()}${local}\n${tabLine}\nThey sign in with the box's desktop login if asked. Wait until they say they are done, then check the page before continuing.`,
    }],
  };
}

async function rpc(msg) {
  if (!msg || typeof msg !== 'object' || msg.jsonrpc !== '2.0') {
    return { jsonrpc: '2.0', id: null, error: { code: -32600, message: 'Invalid request' } };
  }
  if (msg.id === undefined || msg.method === undefined) return null; // notification or response
  const ok = (result) => ({ jsonrpc: '2.0', id: msg.id, result });
  const params = msg.params || {};
  switch (msg.method) {
    case 'initialize':
      return ok({
        protocolVersion: VERSIONS.includes(params.protocolVersion) ? params.protocolVersion : VERSIONS[1],
        capabilities: { tools: {} },
        serverInfo: { name: 'browser-box-person', version: '2' },
        instructions: INSTRUCTIONS,
      });
    case 'ping':
      return ok({});
    case 'tools/list':
      return ok({ tools: TOOLS });
    case 'tools/call':
      if (params.name === 'hand_to_person') return ok(await handToPerson(params.arguments || {}));
      if (params.name === 'box_status') return ok(await boxStatus());
      return { jsonrpc: '2.0', id: msg.id, error: { code: -32602, message: `Unknown tool: ${params.name}` } };
    default:
      return { jsonrpc: '2.0', id: msg.id, error: { code: -32601, message: `Method not found: ${msg.method}` } };
  }
}

async function handleMcp(req, res) {
  if (req.method !== 'POST') return send(res, 405, 'text/plain', 'Method not allowed\n', { Allow: 'POST' });
  let body;
  try { body = JSON.parse(await readBody(req)); } catch {
    return send(res, 400, 'application/json', JSON.stringify({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } }));
  }
  const replies = (await Promise.all((Array.isArray(body) ? body : [body]).map(rpc))).filter(Boolean);
  if (replies.length === 0) { res.writeHead(202); return res.end(); }
  return send(res, 200, 'application/json', JSON.stringify(Array.isArray(body) ? replies : replies[0]));
}

// --- /box/files: the folder the browser downloads to and uploads from --------

function accessOn() {
  try { return fs.readFileSync(ACCESS, 'utf8').trim() !== 'off'; } catch { return true; }
}

// One file directly in the folder: no slashes, nothing hidden (uploads in
// progress start with a dot), nothing a filesystem would refuse.
function fileName(raw) {
  let name;
  try { name = decodeURIComponent(raw); } catch { return null; }
  if (!name || name.startsWith('.') || Buffer.byteLength(name) > 200) return null;
  if (/[/\\\u0000-\u001f\u007f]/.test(name)) return null;
  return name;
}

async function regularFile(full) {
  try { return (await fs.promises.lstat(full)).isFile(); } catch (e) {
    if (e.code === 'ENOENT') return false;
    throw e;
  }
}

async function listFiles() {
  let entries;
  try { entries = await fs.promises.readdir(FILES, { withFileTypes: true }); } catch (e) {
    if (e.code === 'ENOENT') return [];
    throw e;
  }
  const files = [];
  for (const e of entries) {
    // Skip hidden files and Chromium's downloads still in progress.
    if (!e.isFile() || e.name.startsWith('.') || e.name.endsWith('.crdownload')) continue;
    const path = `${FILES}/${e.name}`;
    try {
      const s = await fs.promises.stat(path);
      files.push({ name: e.name, bytes: s.size, modified: s.mtime.toISOString(), path });
    } catch { /* removed meanwhile */ }
  }
  return files.sort((a, b) => b.modified.localeCompare(a.modified));
}

async function getFile(req, res, full, name) {
  if (!(await regularFile(full))) return send(res, 404, 'text/plain', 'No such file\n');
  const { size } = await fs.promises.stat(full);
  res.writeHead(200, {
    'Content-Type': 'application/octet-stream',
    'Content-Length': size,
    'Content-Disposition': `attachment; filename*=UTF-8''${encodeURIComponent(name)}`,
    'Cache-Control': 'no-store',
  });
  if (req.method === 'HEAD') return res.end();
  try {
    await pipeline(fs.createReadStream(full), res);
  } catch (e) {
    // The client hanging up early is theirs to retry, not an error here.
    if (e.code !== 'ERR_STREAM_PREMATURE_CLOSE') throw e;
  }
}

async function putFile(req, res, full, name) {
  const declared = Number(req.headers['content-length']);
  if (declared > FILES_MAX) {
    return send(res, 413, 'text/plain', `Too large: at most ${FILES_MAX / 1024 / 1024} MB\n`, { Connection: 'close' });
  }
  await fs.promises.mkdir(FILES, { recursive: true });
  // Written to a hidden name first, so a half-written file never shows up.
  const tmp = `${FILES}/.upload-${process.pid}-${Date.now()}-${Math.random().toString(36).slice(2)}`;
  let bytes = 0;
  const limit = new Transform({
    transform(chunk, _enc, done) {
      bytes += chunk.length;
      done(bytes > FILES_MAX ? new Error(`upload over ${FILES_MAX} bytes`) : null, chunk);
    },
  });
  try {
    await pipeline(req, limit, fs.createWriteStream(tmp, { flags: 'wx', mode: 0o644 }));
    await fs.promises.rename(tmp, full);
  } catch (e) {
    await fs.promises.rm(tmp, { force: true });
    if (bytes > FILES_MAX) {
      return send(res, 413, 'text/plain', `Too large: at most ${FILES_MAX / 1024 / 1024} MB\n`, { Connection: 'close' });
    }
    throw e;
  }
  return send(res, 201, 'application/json', `${JSON.stringify({ name, bytes, path: full }, null, 2)}\n`);
}

async function deleteFile(res, full, name) {
  if (!(await regularFile(full))) return send(res, 404, 'text/plain', 'No such file\n');
  await fs.promises.unlink(full);
  return send(res, 200, 'application/json', `${JSON.stringify({ deleted: name })}\n`);
}

async function handleFiles(req, res, path) {
  // The switch turns off everything agents can reach, this included.
  if (!accessOn()) return send(res, 503, 'text/plain', 'Agent access is off; the owner turns it on at /box/agent.\n');
  if (path === '/box/files' || path === '/box/files/') {
    if (req.method !== 'GET') return send(res, 405, 'text/plain', 'Method not allowed\n', { Allow: 'GET' });
    return send(res, 200, 'application/json', `${JSON.stringify(await listFiles(), null, 2)}\n`);
  }
  const name = fileName(path.slice('/box/files/'.length));
  if (!name) return send(res, 400, 'text/plain', 'Bad file name: one name, URL-encoded, with no slashes, not starting with a dot, at most 200 bytes.\n');
  const full = `${FILES}/${name}`;
  switch (req.method) {
    case 'GET':
    case 'HEAD': return getFile(req, res, full, name);
    case 'PUT': return putFile(req, res, full, name);
    case 'DELETE': return deleteFile(res, full, name);
    default: return send(res, 405, 'text/plain', 'Method not allowed\n', { Allow: 'GET, HEAD, PUT, DELETE' });
  }
}

// --- server ------------------------------------------------------------------

const server = http.createServer(async (req, res) => {
  const path = new URL(req.url, 'http://x').pathname;
  try {
    if (path === '/box/agent') return await handleAgent(req, res);
    if (path === '/box/mcp') return await handleMcp(req, res);
    if (path === '/box/files' || path.startsWith('/box/files/')) return await handleFiles(req, res, path);
    return send(res, 404, 'text/plain', 'Not found\n');
  } catch (e) {
    console.error(`[box-helper] ${req.method} ${path}: ${e.message}`);
    if (!res.headersSent) send(res, 500, 'text/plain', 'Something went wrong; see ./box logs\n');
  }
});

try { fs.unlinkSync(SOCKET); } catch { /* not there */ }
server.listen(SOCKET, () => console.log(`[box-helper] listening on ${SOCKET}`));
for (const sig of ['SIGTERM', 'SIGINT']) process.on(sig, () => server.close(() => process.exit(0)));
